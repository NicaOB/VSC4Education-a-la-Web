FROM codercom/code-server:latest

USER root

# Instalación de dependencias (Node.js y el JDK de Java)
RUN apt-get update && apt-get install -y \
    nodejs \
    npm \
    default-jdk \
    && rm -rf /var/lib/apt/lists/*

USER coder

# Confiar en el workspace montado desde Windows para las operaciones de Git.
RUN git config --global --add safe.directory /home/coder/project

# Instalar la extensión de estudiantes dentro de la imagen
COPY learning-activity-tracker-student-0.2.vsix /tmp/plugin.vsix
RUN code-server --install-extension /tmp/plugin.vsix
