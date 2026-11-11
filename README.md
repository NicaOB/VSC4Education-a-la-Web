# VSC4Education-a-la-Web
## ¡IMPORTANTE!
* Asegurarse de abrir docker antes de ejecutar deploy_windows.sh o linux_deploy.sh
* Agregar el token de NGROK antes de lanzar deploy_x.sh.
* deploy_x.sh espera recibir la cantidad de alumnos que probaran el sistema. Ejemplo deploy_windows.sh 6
* Verifique que learning-activity-tracker-student-0.0.1.vsix se encuentre en esta carpeta siempre.

--------
# Dockerfile
Luego de modificar las dependencias ejecute: 

docker build -t code-server-aula:latest .

Esto genera una nueva imagen con lo modificado en las dependencias.

