# VSC4Education a la Web

Entorno para utilizar la extensión de estudiantes de VSC4Education desde el
navegador. Crea un contenedor de code-server por alumno, Nginx como proxy y un
túnel de ngrok para compartir los enlaces de acceso.

> **Alcance actual:** `deploy_windows.sh` está preparado para pruebas locales en
> Windows con Git Bash, Docker Desktop y ngrok. Su instalación en un servidor
> propio requiere adaptar el acceso público, HTTPS y la autenticación.
> code-server se inicia con `--auth none`: conocer el enlace permite acceder al
> entorno correspondiente. Las rutas `/alumnoN/` no autentican al alumno.

## Requisitos

- Windows con Git Bash para ejecutar los scripts `.sh`.
- Docker Desktop iniciado y configurado para contenedores Linux.
- Docker Compose v2, disponible mediante `docker compose`.
- `curl` y `powershell.exe` disponibles en la terminal. PowerShell se utiliza
  para interpretar la respuesta JSON de la API de ngrok.
- Una cuenta de ngrok y su token de autenticación.
- `learning-activity-tracker-student-0.2.vsix` en la raíz de este proyecto.
- Conectividad para descargar las imágenes y dependencias al preparar el entorno.
  La máquina debe tener capacidad para ejecutar los editores simultáneamente;

## Importante
  El script no establece límites de CPU o memoria por alumno.

## Preparación

Ejecutar los siguientes comandos desde Git Bash, en la carpeta del proyecto.

### Configurar el token

En una instalación nueva:

```bash
cp .env.example .env
```

Si `.env` ya existe, editarlo en lugar de reemplazarlo. Completar:

```dotenv
NGROK_TOKEN=tu_token_de_ngrok
```

`.env` está excluido de Git y no debe compartirse con credenciales reales.
Una variable `NGROK_TOKEN` exportada en la terminal tiene prioridad sobre el
archivo. El script lee únicamente ese campo como texto: no ejecuta `.env` ni
carga parámetros adicionales desde él.

### Construir la imagen

```bash
docker build -t code-server-aula:latest .
```

El Dockerfile parte de `codercom/code-server:latest`, instala Node.js, npm y el
JDK predeterminado, configura Git para confiar en `/home/coder/project` e instala
el VSIX como usuario `coder`.

**El script de despliegue no construye la imagen:** comprueba que exista
`code-server-aula:latest` y utiliza esa imagen local. Después de reemplazar el
VSIX o modificar el Dockerfile, reconstruirla antes de desplegar.

Las etiquetas Docker se comparten entre carpetas: construir otro proyecto con
la misma etiqueta reemplaza la imagen a la que apunta esa etiqueta.

## Despliegue

```bash
./deploy_windows.sh 6
```

El argumento es la cantidad de alumnos y debe ser un entero positivo. El script
resuelve las rutas desde su propia carpeta y realiza estos pasos:

1. Valida el argumento, el token, las herramientas, Docker, Compose y la imagen.
2. Crea `workspaces/student_1` hasta `workspaces/student_6`, conservando el
   contenido de las carpetas que ya existen.
3. Genera Nginx con una ruta `/alumnoN/` por editor y las cabeceras del proxy para
   las conexiones WebSocket.
4. Genera Compose en un archivo temporal y lo valida mediante
   `docker compose config --quiet` antes de reemplazar `docker-compose.yml`.
5. Actualiza `nginx.conf` y ejecuta `docker compose up -d --remove-orphans`.
6. Comprueba Nginx con `nginx -t` y solicita su recarga.
7. Consulta la API de ngrok y comprueba `/alumnoN/healthz` a través de Nginx.
   Reintenta durante aproximadamente 90 segundos antes de informar un error.
8. Muestra los enlaces cuando encuentra un túnel HTTPS y los editores responden
   a la comprobación interna.

Ejemplo:

```text
Alumno 1 -> https://DOMINIO-DEL-TUNEL/alumno1/
Alumno 2 -> https://DOMINIO-DEL-TUNEL/alumno2/
```

## Servicios y archivos generados

| Elemento | Función |
| --- | --- |
| `student_editor_N` | Editor del alumno N, abierto inicialmente en `/home/coder/project`. |
| `reverse_proxy` | Nginx: distribuye las rutas `/alumnoN/` a los editores. |
| `ngrok_tunnel_agent` | Publica Nginx mediante el túnel. |
| `workspaces/student_N/` | Carpeta del host montada en `/home/coder/project` del alumno N. |
| `docker-compose.yml` | Definición generada de servicios y montajes. |
| `nginx.conf` | Configuración generada del proxy. |

La API de inspección de ngrok está en `http://127.0.0.1:4040`; no es la dirección
del editor. El Compose generado no publica directamente los puertos de Nginx ni
los de code-server en el host.

`docker-compose.yml`, `nginx.conf`, `workspaces/` y `.env` están excluidos de Git.
Los dos archivos de configuración se regeneran al desplegar: los ajustes manuales
en ellos se pierden. Para conservar un cambio, modificar su generación en el script.

Los nombres de los contenedores y el puerto 4040 son fijos. Para ejecutar dos
copias simultáneamente hay que separar esos nombres y el puerto.

## Persistencia

- Los archivos guardados en `/home/coder/project` permanecen en
  `workspaces/student_N/` del host. Incluyen el repositorio Git y los archivos
  `.vsc4education` de las actividades guardadas dentro de esa carpeta.
- Los archivos guardados fuera de `/home/coder/project` no tienen persistencia
  configurada en este despliegue.

## Apagado

Desde la carpeta del proyecto, en Git Bash:

```bash
./stop_deploy.sh
```

Ejecuta `docker compose down` para detener y eliminar los contenedores del
despliegue y su red. Después elimina `docker-compose.yml` y `nginx.conf`.
Conserva las imágenes, `.env` y `workspaces/`. El próximo despliegue vuelve a
generar las configuraciones y los contenedores.

Ejecutar el apagado desde la carpeta del proyecto y mantener el token configurado. Si aparece un error, comprobar el estado de los contenedores: el script actual puede mostrar el mensaje final aunque el apagado haya fallado.

## Diagnóstico

Desde la carpeta del proyecto, con el token configurado:

```bash
docker compose ps
docker compose logs --tail=80
docker compose logs --tail=80 code-server-1
docker compose exec -T nginx nginx -t
```

Los mensajes de Nginx `syntax is ok`, `test is successful` y `signal process started`
son compatibles con una validación y una solicitud de recarga normales; no
garantizan por sí solos que todos los editores estén disponibles.

Ante un error, el despliegue se interrumpe, pero **no realiza una reversión
automática**: puede dejar archivos actualizados o contenedores iniciados.
Revisar el estado y los registros antes de reintentarlo. Nginx se valida después
de actualizar su configuración y levantar los servicios; si falla, no se restaura
automáticamente el archivo anterior.

## Adaptación a un servidor propio

El despliegue actual fue preparado para probarlo en una computadora con Windows
y compartir el acceso mediante ngrok. Para utilizarlo en un servidor propio,
habrá que ajustar algunos puntos:

- **Dirección de acceso:** reemplazar el enlace de ngrok por el dominio que usarán
  los alumnos y adaptar el script para mostrar los nuevos enlaces.
- **Acceso de los alumnos:** decidir cómo ingresará cada alumno a su entorno.
  Actualmente basta con conocer el enlace; registrar el nombre en la extensión
  no protege el acceso al editor.
- **Conservación del trabajo:** definir dónde se guardarán los proyectos y la
  configuración de cada alumno, y cómo se harán las copias de seguridad.
- **Cantidad de alumnos:** comprobar cuántos entornos puede ejecutar el servidor
  al mismo tiempo.
- **Sistema del servidor:** adaptar las partes del script que hoy dependen de
  Windows si el servidor utiliza Linux.

Estos ajustes corresponden a la instalación en el servidor. La estructura actual
con Docker y el script puede seguir utilizándose como base.

## Extensión incluida

El Dockerfile instala `learning-activity-tracker-student-0.2.vsix`. Al importar
desde ZIP o URL, abre la carpeta destino en la misma ventana y continúa el flujo
del Student Panel. También permite abrir actividades existentes. Al entrar en
`/home/coder/project`, la pestaña de actividades disponibles busca actividades
importadas recursivamente dentro de ese directorio.

`.vsc4education` y `.vscode` se ocultan del Explorador mediante la configuración
del editor; siguen existiendo y son accesibles desde la terminal. El código de
la extensión se mantiene en el proyecto fuente `VSC4EducationStudents`. Para
distribuir una nueva versión, generar su VSIX, actualizar el archivo indicado por
el Dockerfile y reconstruir la imagen.

## Prueba

Para realizar una prueba dejé en la carpeta /actividad_prueba un ZIP, una vez
desplegado el entorno mover el zip a /workspace/student_n según se requiera.
Desde la extensión, en la barra lateral se pueden acceder a los diferentes shortcuts.
Recomiendo crear una carpeta nueva en donde se descomprima el ZIP (dentro del entorno).