# Build: solo construye la imagen. Las variables de entorno llegan recién al levantar el
# contenedor (release) y entrypoint.sh migra la base y arranca el proceso (run).
#
# Etapas:
#   deps  -> todas las dependencias (package-lock.json, versiones fijas)
#   build -> compila la interfaz (vite build -> app/dist)
#   dev   -> entorno local (docker-compose.yml, target: dev): Vite con recarga en vivo
#   prod  -> imagen final de Portainer (docker-compose-prod.yml): solo servidor + dist
#
# Las dependencias quedan en /opt/lesa/node_modules, fuera de /opt/lesa/app, para que el
# volumen de desarrollo (./app) no las tape: Node las encuentra subiendo un directorio.

FROM node:24-bookworm-slim AS deps
ENV NPM_CONFIG_UPDATE_NOTIFIER=false NPM_CONFIG_FUND=false NPM_CONFIG_AUDIT=false
WORKDIR /opt/lesa
COPY app/package.json app/package-lock.json ./
RUN npm ci && npm cache clean --force

FROM deps AS build
ENV PATH=/opt/lesa/node_modules/.bin:$PATH
WORKDIR /opt/lesa/app
# Cambiar CACHE_BUST (build.args) invalida la caché desde acá y fuerza a copiar el código nuevo.
ARG CACHE_BUST=1
COPY app ./
RUN vite build

FROM deps AS dev
ENV PATH=/opt/lesa/node_modules/.bin:$PATH NODE_ENV=development PORT=8797
# Fuera de /opt/lesa/app para que el volumen de desarrollo no lo tape.
# El sed quita fines de línea CRLF por si el archivo pasó por un editor de Windows.
COPY entrypoint.sh /opt/lesa/entrypoint.sh
RUN sed -i 's/\r$//' /opt/lesa/entrypoint.sh && chmod 755 /opt/lesa/entrypoint.sh
WORKDIR /opt/lesa/app
COPY --chown=node:node app ./
# Punto de montaje del volumen anónimo que tapa un node_modules de Windows en ./app (si existiera).
RUN mkdir -p /opt/lesa/app/node_modules && chown node:node /opt/lesa/app/node_modules
USER node
EXPOSE 8797
HEALTHCHECK --interval=30s --timeout=8s --start-period=90s --retries=3 \
    CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8797)+'/healthz').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"
ENTRYPOINT ["/opt/lesa/entrypoint.sh"]

# Última etapa = la que usa Portainer por defecto.
FROM node:24-bookworm-slim AS prod
ENV NODE_ENV=production PORT=8797 NPM_CONFIG_UPDATE_NOTIFIER=false NPM_CONFIG_FUND=false NPM_CONFIG_AUDIT=false
WORKDIR /opt/lesa
COPY app/package.json app/package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY entrypoint.sh /opt/lesa/entrypoint.sh
RUN sed -i 's/\r$//' /opt/lesa/entrypoint.sh && chmod 755 /opt/lesa/entrypoint.sh
WORKDIR /opt/lesa/app
ARG CACHE_BUST=1
COPY --chown=node:node app/package.json ./package.json
COPY --chown=node:node app/server ./server
COPY --chown=node:node app/shared ./shared
COPY --from=build --chown=node:node /opt/lesa/app/dist ./dist
USER node
EXPOSE 8797
HEALTHCHECK --interval=30s --timeout=8s --start-period=30s --retries=3 \
    CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8797)+'/healthz').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"
ENTRYPOINT ["/opt/lesa/entrypoint.sh"]
