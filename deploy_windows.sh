#!/usr/bin/env bash

# Configuración inicial

if [ -z "$1" ]; then
  echo "Especificar cantidad de alumnos como argumento. Ejemplo: ./deploy_windows.sh 3"
  exit 1
fi

CANTIDAD=$1
NGROK_TOKEN="3LQaoxRmS2LXv94B780RCqVteAX_7gxjeECBptFrQeJwQeRHB"
VSIX_FILE="learning-activity-tracker-student-0.0.1.vsix"

# Validaciones

if [ -z "$NGROK_TOKEN" ]; then
  echo "Es necesario definir la variable NGROK_TOKEN con tu token de ngrok."
  exit 1
fi

if [ ! -f "$VSIX_FILE" ]; then
  echo "Error: No se encuentra '$VSIX_FILE' en el directorio actual."
  exit 1
fi

echo "=== 1. Preparando entorno para $CANTIDAD alumnos ==="

# 1. Crear carpetas de trabajo
for i in $(seq 1 "$CANTIDAD"); do
  mkdir -p "workspaces/student_$i"
done

# 2. Generar nginx.conf dinámicamente
echo "=== 2. Generando Nginx Proxy ==="
cat <<EOF > nginx.conf
events {}
http {
    server {
        listen 80;
        location = / { return 302 /alumno1/; }
EOF

for i in $(seq 1 "$CANTIDAD"); do
cat <<EOF >> nginx.conf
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

cat <<EOF >> nginx.conf
    }
}
EOF

# 3. Generar docker-compose.yml dinámicamente
echo "=== 3. Generando Docker Compose ==="
cat <<EOF > docker-compose.yml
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

# Agregar cada contenedor de alumno
for i in $(seq 1 "$CANTIDAD"); do
cat <<EOF >> docker-compose.yml
  code-server-$i:
    <<: *base-service
    container_name: student_editor_$i
    environment:
      - VSCODE_PROXY_URI=/alumno$i/
    volumes:
      - ./workspaces/student_$i:/home/coder/project

EOF
done

# Agregar Nginx
cat <<EOF >> docker-compose.yml
  nginx:
    image: nginx:alpine
    container_name: reverse_proxy
    restart: unless-stopped
    volumes:
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
    depends_on:
EOF
for i in $(seq 1 "$CANTIDAD"); do echo "      - code-server-$i" >> docker-compose.yml; done

# Agregar Ngrok (1 solo túnel a Nginx)
cat <<EOF >> docker-compose.yml

  ngrok:
    image: ngrok/ngrok:latest
    container_name: ngrok_tunnel_agent
    restart: unless-stopped
    command: http nginx:80
    environment:
      - NGROK_AUTHTOKEN=$NGROK_TOKEN
    ports:
      - "4040:4040"
    depends_on:
      - nginx
EOF

echo "=== 4. Levantando contenedores ==="
docker compose down --remove-orphans > /dev/null 2>&1 || true
docker compose up -d

echo "Esperando que ngrok genere la URL..."
sleep 8

# 5. Obtener URL y mostrar links
BASE_URL=$(curl -s http://127.0.0.1:4040/api/tunnels | grep -o '"public_url":"https://[^"]*"' | cut -d'"' -f4 | head -n 1)

echo ""
echo "=================================================="
echo " LINKS PARA LOS ALUMNOS:"

echo "=================================================="

if [ -n "$BASE_URL" ]; then
  for i in $(seq 1 "$CANTIDAD"); do
    echo "Alumno $i -> $BASE_URL/alumno$i/"
  done
else
  echo "Error obteniendo la URL. Revisa los logs: docker logs ngrok_tunnel_agent"
fi
echo "=================================================="
