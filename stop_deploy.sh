#!/usr/bin/env bash

echo "=== Apagando contenedores y túneles ==="
docker compose down

echo "=== Limpiando archivos de configuración temporales ==="
rm -f docker-compose.yml nginx.conf

echo "¡Entorno detenido! (Los proyectos en la carpeta 'workspaces' no fueron borrados)"
