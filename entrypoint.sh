#!/bin/sh
# Run: prepara el runtime y arranca el proceso web.
#   1. Migraciones de esquema (idempotentes, en cada arranque; esperan a que la base responda).
#   2. Solo en development: seed de usuarios y playa de prueba (idempotente).
#   3. Servidor web. En development, con recarga automática del servidor (nodemon por polling,
#      porque en Windows los cambios en el volumen montado no generan eventos) y Vite en vivo
#      para la interfaz.
set -e
cd /opt/lesa/app

node server/admin.js migrar

if [ "${ENVIRONMENT:-production}" = "development" ]; then
  node server/admin.js seed
  exec nodemon --legacy-watch --polling-interval 1000 --watch server --watch shared --ext js,json --signal SIGTERM server/index.js
fi

exec node server/index.js
