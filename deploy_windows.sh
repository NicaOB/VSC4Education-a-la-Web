#!/usr/bin/env bash
set -Eeuo pipefail

trap 'echo "Error en la línea $LINENO. El despliegue no se completó." >&2' ERR

fail() {
  echo "Error: $*" >&2
  exit 1
}

# Resolver las rutas desde la carpeta del script.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if [[ $# -ne 1 || ! $1 =~ ^[1-9][0-9]*$ ]]; then
  fail "Indicá una cantidad entera positiva de alumnos. Ejemplo: ./deploy_windows.sh 3"
fi
CANTIDAD=$1

# Una variable exportada tiene prioridad sobre el archivo local.
# Leer solo NGROK_TOKEN como texto, sin ejecutar el contenido de .env.
if [[ -z ${NGROK_TOKEN:-} && -f .env ]]; then
  token_pattern='^[[:space:]]*(export[[:space:]]+)?NGROK_TOKEN[[:space:]]*=[[:space:]]*(.*)$'
  while IFS= read -r line || [[ -n $line ]]; do
    line=${line%$'\r'}
    if [[ $line =~ $token_pattern ]]; then
      value=${BASH_REMATCH[2]}
      value="${value%"${value##*[![:space:]]}"}"
      case "$value" in
        \"*\"|\'*\') value=${value:1:${#value}-2} ;;
        *) value=${value%%[[:space:]#]*} ;;
      esac
      NGROK_TOKEN=$value
    fi
  done < .env
fi
[[ -n ${NGROK_TOKEN:-} ]] || fail "Configurá NGROK_TOKEN en .env o en el entorno. Consultá .env.example."
export NGROK_TOKEN

for tool in docker curl powershell.exe; do
  command -v "$tool" >/dev/null 2>&1 || fail "No se encontró la dependencia: $tool"
done
docker info >/dev/null 2>&1 || fail "Docker no está disponible. Iniciá Docker Desktop."
docker compose version >/dev/null 2>&1 || fail "Se necesita Docker Compose v2."
docker image inspect code-server-aula:latest >/dev/null 2>&1 ||
  fail "Falta la imagen local. Ejecutá: docker build -t code-server-aula:latest ."

# Validar la configuración antes de reemplazar los archivos anteriores.
COMPOSE_TMP=""
NGINX_TMP=""
cleanup() {
  [[ -z $COMPOSE_TMP ]] || rm -f -- "$COMPOSE_TMP"
  [[ -z $NGINX_TMP ]] || rm -f -- "$NGINX_TMP"
}
trap cleanup EXIT
COMPOSE_TMP=$(mktemp ./docker-compose.XXXXXX.yml)
NGINX_TMP=$(mktemp ./nginx.XXXXXX.conf)

echo "=== 1. Preparando entorno para $CANTIDAD alumnos ==="
for ((i=1; i<=CANTIDAD; i++)); do
  mkdir -p "workspaces/student_$i"
done

echo "=== 2. Generando Nginx Proxy ==="
cat > "$NGINX_TMP" <<'EOF'
events {}
http {
    server {
        listen 80;
        location = / { return 302 /alumno1/; }
EOF
for ((i=1; i<=CANTIDAD; i++)); do
  cat >> "$NGINX_TMP" <<EOF
        location /alumno$i/ {
            proxy_pass http://code-server-$i:8080/;
            proxy_set_header Host \$host;
            proxy_set_header Upgrade \$http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
        }
EOF
done
cat >> "$NGINX_TMP" <<'EOF'
    }
}
EOF

echo "=== 3. Generando Docker Compose ==="
cat > "$COMPOSE_TMP" <<'EOF'
x-code-server-base: &base-service
  image: code-server-aula:latest
  restart: unless-stopped
  command:
    - --auth
    - none
    - --disable-telemetry
    - --bind-addr
    - 0.0.0.0:8080
    - /home/coder/project

services:
EOF
for ((i=1; i<=CANTIDAD; i++)); do
  cat >> "$COMPOSE_TMP" <<EOF
  code-server-$i:
    <<: *base-service
    container_name: student_editor_$i
    environment:
      - VSCODE_PROXY_URI=/alumno$i/
    volumes:
      - ./workspaces/student_$i:/home/coder/project

EOF
done
cat >> "$COMPOSE_TMP" <<'EOF'
  nginx:
    image: nginx:alpine
    container_name: reverse_proxy
    restart: unless-stopped
    volumes:
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
    depends_on:
EOF
for ((i=1; i<=CANTIDAD; i++)); do
  echo "      - code-server-$i" >> "$COMPOSE_TMP"
done
cat >> "$COMPOSE_TMP" <<'EOF'

  ngrok:
    image: ngrok/ngrok:latest
    container_name: ngrok_tunnel_agent
    restart: unless-stopped
    command: http nginx:80
    environment:
      NGROK_AUTHTOKEN: ${NGROK_TOKEN:?Definí NGROK_TOKEN en el entorno}
    ports:
      - "127.0.0.1:4040:4040"
    depends_on:
      - nginx
EOF

docker compose -f "$COMPOSE_TMP" config --quiet
mv -f -- "$COMPOSE_TMP" docker-compose.yml
# Mantener el archivo montado si Nginx ya estaba ejecutándose.
cat "$NGINX_TMP" > nginx.conf

echo "=== 4. Levantando contenedores ==="
docker compose up -d --remove-orphans
if ! nginx_output=$(docker compose exec -T nginx nginx -t 2>&1); then
  fail "La validación de Nginx falló: $nginx_output"
fi
if ! nginx_output=$(docker compose exec -T nginx nginx -s reload 2>&1); then
  fail "La recarga de Nginx falló: $nginx_output"
fi

echo "Esperando que los editores y ngrok estén disponibles (hasta 90 segundos)..."
deadline=$((SECONDS + 90))
BASE_URL=""
ready=false
while (( SECONDS < deadline )); do
  # Leer JSON sin depender de espacios ni del orden de sus claves.
  if BASE_URL=$(curl --fail --silent --show-error --connect-timeout 2 --max-time 3 \
      http://127.0.0.1:4040/api/tunnels 2>/dev/null |
      powershell.exe -NoProfile -NonInteractive -Command '
        $ErrorActionPreference = "Stop"
        try {
          $response = ($input | Out-String) | ConvertFrom-Json
          $url = $response.tunnels | Where-Object { $_.public_url -like "https://*" } | Select-Object -First 1 -ExpandProperty public_url
          if (-not $url) { exit 1 }
          Write-Output $url
        } catch { exit 1 }
      ' 2>/dev/null); then
    BASE_URL=${BASE_URL//$'\r'/}
    ready=true
    for ((i=1; i<=CANTIDAD; i++)); do
      if (( SECONDS >= deadline )) || ! MSYS_NO_PATHCONV=1 docker compose exec -T nginx \
          wget -q -T 3 -O /dev/null "http://127.0.0.1/alumno$i/healthz" >/dev/null 2>&1; then
        ready=false
        break
      fi
    done
    if [[ $ready == true ]]; then
      break
    fi
  fi
  sleep 2
done

if [[ $ready != true ]]; then
  docker compose ps >&2 || true
  fail "Los servicios no estuvieron listos a tiempo. Revisá: docker compose logs --tail=80"
fi

echo ""
echo "=================================================="
echo " LINKS PARA LOS ALUMNOS:"
echo "=================================================="
for ((i=1; i<=CANTIDAD; i++)); do
  echo "Alumno $i -> $BASE_URL/alumno$i/"
done
echo "=================================================="
