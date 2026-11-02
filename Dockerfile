FROM codercom/code-server:latest

USER root

# Instalación de dependencias (Node.js y el JDK de Java)
RUN apt-get update && apt-get install -y \
    nodejs \
    npm \
    default-jdk \
    && rm -rf /var/lib/apt/lists/*

USER coder

# Instalar la extensión de estudiantes dentro de la imagen
COPY learning-activity-tracker-student-0.0.1.vsix /tmp/plugin.vsix
RUN code-server --install-extension /tmp/plugin.vsix