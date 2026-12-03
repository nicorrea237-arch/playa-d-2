# SPEC: adaptar una app al entorno Docker de La Emilia (Portainer + nginx)

> **Este es un SPEC genérico**, no específico de ningún proyecto puntual. Define cómo debe adaptarse **cualquier app/repo** de La Emilia al esquema de despliegue estándar de la organización: Portainer + nginx con auth por header, corriendo en el mismo servidor Docker. Las instrucciones de abajo no asumen nada propio de un dominio de negocio particular — al aplicarlas a una app, reemplazar nombres de tablas, variables y ejemplos por los de esa app.

## 0. Primero: ¿la app necesita backend con datos y usuarios, o es solo frontend?

Antes de adaptar, clasificar la app. **No agregar base de datos, tabla de usuarios ni roles a una app que no los necesita** solo para cumplir este SPEC.

**App solo frontend**: todo el cálculo/lógica corre en el navegador, no comparte datos entre usuarios y no tiene permisos distintos por usuario (típico de apps generadas con AI Studio u otros generadores: calculadoras, simuladores, visualizadores). En ese caso:

- **Acceso**: lo controla **nginx**, no la app. Se publica con `APPn=/path|contenedor:puerto|auth|mail1,mail2,...` (cuarto campo = lista de emails habilitados; oauth2-proxy responde 403 al resto). La app **no** lee `X-Email`, no tiene login, roles, tabla de usuarios, mock de usuario ni selector de impersonación (no aplica §1).
- **Datos**: lo que el usuario necesite conservar (escenarios, preferencias) va en el `localStorage` de su navegador, envuelto en `try/catch`. Sin base de datos, sin migraciones, sin seed, sin red `postgres` (no aplican §5 ni la parte de base de §8 y §12).
- **API keys de servicios de terceros que se llaman desde el navegador** (ej. Gemini): las carga **cada usuario** desde la propia UI (un botón/diálogo de configuración) y quedan en su `localStorage`. Nunca se inyectan en el build (ej. `define: { 'process.env.GEMINI_API_KEY': ... }` de Vite o variables `VITE_*`): cualquier valor puesto en el bundle lo puede leer cualquiera que abra la app. Si una key tiene que ser de la organización y no del usuario, la app deja de ser "solo frontend" y la llamada pasa a hacerse desde un backend.
- **Servidor**: un contenedor mínimo que solo sirve los estáticos (ej. Node/Express o equivalente) en un único puerto, con `/healthz`, logs a stdout y apagado seguro. Sigue aplicando todo lo demás: `BASE_PATH` (§2), configuración por entorno (§4), Docker con dos compose, `CACHE_BUST`, ramas `test`/`main` (§8), logs (§9) y paquete de desarrollo (§12, sin Postgres).
- Variables mínimas: `ENVIRONMENT`, `BASE_PATH`, `CACHE_BUST`. No hacen falta `DB_*`, `DEV_USER_EMAIL` ni `BASE_URL` (salvo que la app arme URLs absolutas).

**App con backend**: guarda datos compartidos, tiene usuarios con permisos distintos o usa secretos de la organización (DB, SendGrid, Drive, API keys propias). Aplica el SPEC completo, empezando por §1.

## 1. Autenticación vía header `X-Email` (apps con backend)

> En apps solo frontend no aplica: el acceso se restringe con la lista de emails del `APPn` de nginx (ver §0).

nginx (fuera del repo) hace el login y reenvía el mail del usuario autenticado en un header. La app **no debe implementar login propio en producción**.

- Leer el email desde `X-Email` (o `X-Forwarded-Email` como alternativa) en cada request.
- Si el header no está presente → responder `401`.
- Resolver rol/permisos buscando ese correo en la tabla de usuarios propia de la app (no confiar en nada que no sea el header).
- **Mock en dev**: permitir simular el usuario sin nginx delante. Patrón usado acá:
  - Variable `ENVIRONMENT=development|production`.
  - En `development`, aceptar una cookie (`dev_user_email`) para poder "impersonar" distintos usuarios desde el navegador, y/o una variable `DEV_USER_EMAIL` como fallback.
  - En `production`, ignorar la cookie/fallback y exigir el header real (evita que alguien se cuele con la cookie en el server).
  - El agente debe dejarle al desarrollador una forma concreta de elegir qué mail impersonar en local (no alcanza con que la cookie exista a nivel código): un selector/input en la propia UI en `development` (ej. un switcher visible con los usuarios de prueba) para setear `dev_user_email` sin tener que editar cookies a mano desde devtools.
  - Este mock (`ENVIRONMENT=development`, `DEV_USER_EMAIL`, selector de usuario) es exclusivo del entorno local del desarrollador: no debe figurar en `docker-compose-prod.yml` ni en las variables cargadas en el stack de Portainer. Va solo en `docker-compose.yml` y/o el `.env` local.

## 2. `BASE_PATH` — la app no vive en la raíz del dominio

nginx expone la app bajo un subpath (ej. `/mi-app`), no en `/`. Si el código genera URLs absolutas (`/api/...`, `href="/..."`) sin este prefijo, el navegador las resuelve contra la raíz del dominio y nginx devuelve su propio 404 en vez de llegar al contenedor.

- Variable `BASE_PATH` (ej. `/mi-app`, vacío si va en la raíz).
- Inyectarla en el template engine / frontend como variable global.
- Prefijar **todos** los `fetch()`, `href`, redirects y links de navegación con `BASE_PATH`.
- No asumir que la app corre en la raíz en ningún lado del código.
- **SPAs con bundler (Vite, etc.)**: buildear con rutas de assets relativas (`base: './'` en Vite) y que el servidor inyecte `<base href="${BASE_PATH}/">` al servir `index.html`. Así los assets resuelven bajo el subpath sin tener que buildear una imagen distinta por cada `BASE_PATH`. Quitar los `<script type="importmap">` a CDNs y los `<link href="/archivo.css">` absolutos que dejan algunos generadores (AI Studio): el bundler ya resuelve las dependencias, y las rutas absolutas apuntan a la raíz del dominio.

**Importante — cómo lo maneja el nginx de La Emilia (repo `nginx-docker`):** el location que arma nginx a partir de las variables `APPn` (`/path|contenedor:puerto|auth|email1,email2,...`, con `auth` y la lista de emails opcionales) **recorta el prefijo antes de reenviar la request al contenedor** (usa un location por regex que captura solo lo que sigue después de `/mi-app/` y hace `proxy_pass` a la raíz del backend). El prefijo original viaja únicamente como headers informativos `X-Forwarded-Prefix` y `X-Script-Name`, no como parte del path real que recibe la app. Consecuencias prácticas:
- La app debe registrar sus rutas internas **en la raíz** (`/`, `/api/...`), no bajo `BASE_PATH`. Si el framework tiene un concepto de "root path" que solo afecta la *generación* de URLs/links sin cambiar el matching de rutas (ej. `root_path` de FastAPI/Starlette), ahí sí corresponde pasarle `BASE_PATH` — sirve para armar links absolutos correctos, no para el ruteo.
- **Ojo con Streamlit**: `--server.baseUrlPath` en Streamlit no es solo informativo — cambia el path real donde el servidor espera y sirve las rutas (`/_stcore/...`, websockets, assets, etc.). Como nginx ya recorta el prefijo, pasarle `BASE_PATH` a `--server.baseUrlPath` hace que Streamlit espere rutas que nunca le llegan → 404. La forma correcta acá es **no usar `--server.baseUrlPath`** y dejar que Streamlit corra en la raíz; sus assets ya usan rutas relativas (`./static/js/...`), así que el navegador las resuelve bien contra el prefijo actual sin que la app tenga que saber nada de `BASE_PATH`.
- Si la app es una SPA con muchos archivos estáticos (como Streamlit, que dispara decenas de requests de `modulepreload` al cargar), puede pisar el rate limit por defecto del location (`limit_req zone=general burst=30 nodelay;` en `nginx-docker`) y devolver `503` para varios assets. Si pasa, hay que subir el `burst` de esa zona en `nginx-docker` (infraestructura compartida, no se toca desde el repo de la app).

## 3. `BASE_URL` — URL pública completa

Necesaria para redirects que requieren la URL absoluta (ej. logout hacia el `sign_out` del proxy de auth, callbacks, emails con links, etc.). Variable simple: `BASE_URL=https://dominio.example.com`.

## 4. Configuración 100% por variables de entorno

(Requisito de la organización — aplica siempre, no solo a este server.)

- Ninguna credencial ni configuración sensible hardcodeada.
- Proveer `.env.template` con todas las variables documentadas (sin valores reales) y `.env` real excluido en `.gitignore`.
- Bases de datos y demás servicios externos ("backing services") se configuran **solo** vía variables de entorno — nunca asumir un host/puerto fijo en el código.
- Importante en Portainer: las variables cargadas en la UI del Stack solo sustituyen `${VAR}` dentro del `docker-compose.yml`. Si el compose usa `env_file` en vez de una sección `environment:` explícita, esas variables **no llegan** al proceso dentro del contenedor. Usar siempre `environment:` con cada variable listada explícitamente.
- Cuando el stack se crea en Portainer como "Repository" (deploy directo desde el repo git), Portainer necesita encontrar un archivo llamado literalmente `.env` en la raíz del repo para poder precargar/editar las variables del stack desde su UI — no alcanza con `.env.template`. Commitear un `.env` **vacío de secretos** (mismas claves que `.env.template`, sin valores reales, o directamente sin contenido) solo para este propósito; los valores reales se cargan y quedan guardados en la UI de Portainer, no en el repo. Como `.env` normalmente está en `.gitignore`, hay que agregarlo una vez de forma forzada (`git add -f .env`) — y tener cuidado de no volver a `git add` ese archivo más adelante si en el local ya tiene valores/secretos reales cargados.

## 5. Conexión a base de datos (solo si la app necesita base)

> Apps solo frontend: no crear base, usuario de Postgres ni conectar el stack a la red `postgres` (ver §0).

- Configurar la conexión con variables sueltas, **no** con una `DATABASE_URL` armada: `DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_PORT`, `DB_NAME`.
- Defaults en este server (Portainer): si no se especifica `DB_HOST`, usar `postgres` (es el nombre del servicio Postgres y también el de la red Docker externa a la que hay que conectarse); si no se especifica `DB_PORT`, usar `5432`.
- La red `postgres` se declara en el `docker-compose.yml` como externa (`external: true`), no se crea desde el stack.
- La base y el usuario dedicados se crean a mano en el Postgres externo antes del primer deploy (no lo gestiona el stack).
- Migraciones de esquema: si el ORM solo crea tablas nuevas pero no altera las existentes, agregar un script de migración idempotente (chequear `information_schema` antes de cada `ALTER TABLE`) y correrlo automáticamente en el arranque del contenedor (ver `entrypoint.sh`), no a mano.

## 6. Envío de mails (si la app lo necesita)

Si la app necesita enviar notificaciones por mail, usar **SendGrid** como proveedor.

- `SENDGRID_API_KEY`: API key de SendGrid, configurable por variable de entorno (nunca hardcodeada).
- `NOTIFY_EMAIL_FROM`: remitente de las notificaciones. Por defecto `notificaciones@laemilia.com.ar`, pero debe poder sobreescribirse por variable de entorno en Portainer (no hardcodear el remitente en el código).
- Si `SENDGRID_API_KEY` no está seteada, la app no debe romper: loguear el motivo y omitir el envío (o, en `development`, loguear el mail que se hubiese enviado en vez de mandarlo).

## 7. Integración con Google Drive (si la app lo necesita)

Si la app necesita guardar/leer archivos en una carpeta de Google Drive, usar una **service account** de Google.

- `GOOGLE_SERVICE_ACCOUNT_JSON`: contenido completo del JSON de credenciales de la service account, pegado directamente como valor de la variable de entorno en Portainer (no un path a archivo — el contenedor no tiene el archivo, ni conviene bakearlo en la imagen).
- La app debe parsear el contenido de esa variable (no leerla como path de archivo) al inicializar el cliente de Google Drive.
- La carpeta de Drive destino debe estar compartida con el `client_email` de la service account (si no, los uploads fallan con permiso denegado).
- Si `GOOGLE_SERVICE_ACCOUNT_JSON` no está seteada, la app no debe romper: loguear el motivo y omitir esa funcionalidad (o, en `development`, guardar localmente/loguear en vez de subir a Drive).

## 8. Docker / Dockerfile / docker-compose

- **Dos compose separados**: `docker-compose.yml` para pruebas locales del desarrollador (puede publicar puertos al host, usar redes propias/bridge, no depender de nginx ni de las redes externas del server), y `docker-compose-prod.yml` para subir como stack en Portainer (sin puertos publicados, conectado a las redes externas `nginx` y `postgres`, `pull_policy: build`). No mezclar ambos usos en un solo archivo.
- **Repositorio único, dos ramas ligadas a ambientes**: un solo repo para todos los ambientes, con dos ramas: `test` → stack en docker-dev (staging, `testapp.lesa.ba`) y `main` → stack en docker-prod (producción, `app.lesa.ba`). Las apps nuevas y los cambios entran primero por `test`; el pase a producción es un merge de `test` a `main` + redeploy del stack en docker-prod. Se recomienda proteger `main` en Gitea para que solo reciba cambios por merge desde `test` (solo TI accede a Gitea).
- **La rama por defecto debe llamarse `main`, no `master`**: al crear el stack en Portainer desde un repositorio git, el campo "Reference" viene precargado como `refs/heads/main` (correcto para el stack de docker-prod; en el stack de docker-dev hay que cambiarlo a `refs/heads/test`). Si el repo solo tiene `master` (típico de un `git init` local), el deploy falla con `Unable to clone git repository: reference not found`. Si el repo ya se creó con `master`, renombrar (`git branch -m master main`, `git push -u origin main`) y poner `main` como rama por defecto en Gitea (Settings → Branches) antes de intentar el deploy.
- **Dependencias explícitas**: `requirements.txt` / `package.json` con versiones fijas, sin depender de herramientas globales instaladas a mano en el server.
- **Build/Release/Run separados**: el `Dockerfile` construye la imagen (build); las variables de entorno se inyectan recién al levantar el stack (release); `entrypoint.sh` prepara el runtime (migraciones) y luego arranca el proceso (run). No mezclar estas etapas.
- La app expone un único puerto (`EXPOSE`) y no publica puertos al host — nginx llega por la red Docker interna.
- Conectar el servicio a las redes externas ya existentes en Portainer: la red de nginx (para que llegue al contenedor) y, solo si la app usa base, la red `postgres` (ver sección 5). Se declaran en el `docker-compose-prod.yml` como `external: true`, no se crean desde el stack.
- Usar `pull_policy: build` en el compose si la imagen no vive en un registry — evita que Portainer intente hacer `docker pull` y falle.
- **Forzar rebuild en Portainer**: con `pull_policy: build`, Portainer puede reusar cache y no reconstruir la imagen aunque cambie el código. Dejar una variable `CACHE_BUST` (ej. seteable en el `.env` del stack en Portainer) pasada como `build.args` en el `docker-compose-prod.yml`, y usarla en el `Dockerfile` en un `ARG CACHE_BUST` justo antes del paso que copia el código (invalida la cache de las capas siguientes). Para forzar un rebuild, basta con cambiar el valor de `CACHE_BUST` y redeployar el stack. Patrón ya usado en el proyecto `calculador-de-cadencia`.
- Contenedor stateless: no guardar estado en memoria ni en disco local que deba sobrevivir un redeploy; todo lo persistente va a la base de datos.

## 9. Logs

Emitir todo por stdout/stderr (no escribir a archivos de log propios). La infraestructura (Docker/Portainer) se encarga de la recolección.

## 10. Variables de entorno mínimas esperadas (nombres sugeridos)

Apps solo frontend (§0): alcanza con `ENVIRONMENT`, `BASE_PATH` y `CACHE_BUST`.

| Variable | Para qué |
|---|---|
| `ENVIRONMENT` | `development` / `production` — habilita o no mocks de auth y otros atajos de dev. |
| `BASE_URL` | URL pública completa (redirects). Solo si la app arma URLs absolutas. |
| `BASE_PATH` | Subpath bajo el que nginx expone la app (o vacío). |
| `DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_PORT`, `DB_NAME` | Solo si la app usa base — conexión a Postgres. Default `DB_HOST=postgres` (nombre de la red externa), default `DB_PORT=5432`. |
| `DEV_USER_EMAIL` | Solo apps con backend, solo dev — email a usar cuando no hay header/cookie. |
| `SENDGRID_API_KEY` | Solo si la app envía mails — API key de SendGrid. |
| `NOTIFY_EMAIL_FROM` | Solo si la app envía mails — remitente de notificaciones (default `notificaciones@laemilia.com.ar`, configurable). |
| `GOOGLE_SERVICE_ACCOUNT_JSON` | Solo si la app usa Google Drive — JSON completo de la service account, pegado como valor de la variable en Portainer. |
| `CACHE_BUST` | Cualquier valor cambiante (ej. fecha/hora) — usado como `build.args` para forzar rebuild de la imagen en Portainer cuando `pull_policy: build` reusa cache. |

## 11. Checklist final antes de desplegar

- [ ] App clasificada según §0 (solo frontend o con backend), sin agregar base/usuarios/roles que la app no necesita.
- [ ] Solo frontend: acceso restringido con la lista de emails del `APPn` en nginx; sin API keys ni secretos en el bundle (las keys de terceros las carga cada usuario en su `localStorage`).
- [ ] Con backend: login propio deshabilitado en `production`; auth 100% por `X-Email`.
- [ ] Con backend: mock de usuario disponible en `development` (cookie o variable), inaccesible en `production`.
- [ ] Todos los links/fetch/redirects prefijados con `BASE_PATH`.
- [ ] `.env.template` actualizado, `.env` real (con secretos) en `.gitignore`.
- [ ] Un `.env` vacío de secretos commiteado en el repo (junto a `.env.template`) para que Portainer pueda precargar variables al crear el stack desde "Repository".
- [ ] Rama por defecto del repo llamada `main` (no `master`), configurada como default branch en Gitea.
- [ ] `docker-compose-prod.yml` usa `environment:` explícito (no `env_file`) para cada variable de Portainer.
- [ ] Si usa base: migraciones de esquema corren automáticamente en `entrypoint.sh` antes de levantar el proceso.
- [ ] Servicio conectado a las redes Docker externas correctas (nginx, y `postgres` solo si usa base), sin puertos publicados al host.
- [ ] App sin estado local persistente entre requests/redeploys.
- [ ] Si la app envía mails: usa SendGrid, con `SENDGRID_API_KEY` y `NOTIFY_EMAIL_FROM` configurables por variable de entorno (no hardcodeadas).
- [ ] Si la app usa Google Drive: `GOOGLE_SERVICE_ACCOUNT_JSON` configurada en Portainer, y la carpeta destino compartida con el `client_email` de la service account.
- [ ] `docker-compose-prod.yml` usa `CACHE_BUST` como `build.args` (con `ARG CACHE_BUST` en el `Dockerfile` antes de copiar el código) para poder forzar rebuild cambiando esa variable en Portainer.
- [ ] Paquete de desarrollo local (app + Postgres propio + seed si la app usa base; solo la app si es solo frontend; levantable con doble click en `levantar_entorno.cmd`) generado con `generar_paquete_dev.cmd` y **probado en la PC de TI con Docker Desktop** según la sección 12.4, con todos los puntos aprobados.

## 12. Paquete de entorno de desarrollo local (obligatorio) y prueba en la PC de TI

Toda app que se adapte a este esquema **debe** entregar un paquete de desarrollo local autocontenido (ZIP), y ese paquete **debe probarse en la PC de TI con Docker Desktop** antes de dar la adaptación por terminada. No es opcional.

**Objetivo:** el desarrollador recibe un ZIP, lo descomprime y hace **doble click en un único `.cmd`**. Con eso queda levantado el entorno completo (app + base de datos con datos de prueba), sin instalar nada más que Docker Desktop, sin editar archivos y sin cargar variables a mano. Desde ahí puede seguir programando la app con su propio agente (Antigravity, OpenCode, etc.) sin pasar por Portainer.

### 12.1 `docker-compose.yml` de desarrollo (con su propio Postgres)

El compose de dev es independiente del de producción (ver sección 8), así que, si la app usa base, **incluye su propio servicio Postgres** en vez de depender de una base externa. En apps solo frontend (§0) el compose de dev tiene solo el servicio de la app, y no aplican los puntos de Postgres, seed ni selector de usuario de esta sección.

- **Nombre de proyecto fijo** (`name: <nombre-app>-dev` al inicio del compose): el ZIP se descomprime en una carpeta `app/`, y sin esto Compose usa `app` como nombre de proyecto en todas las apps, así que los contenedores, redes y volúmenes (`app_pgdata`) de paquetes de apps distintas se pisan entre sí.
- En Windows, los cambios de archivos en el volumen montado no generan eventos dentro del contenedor: el watcher de recarga (nodemon, Vite, uvicorn `--reload`, etc.) tiene que usar **polling**.

- Servicio `postgres` (imagen oficial con versión fija, ej. `postgres:16`) con usuario, contraseña y base de desarrollo definidos en el `.env` del paquete.
- Volumen con nombre para los datos (ej. `pgdata`), así la base sobrevive a un reinicio del entorno.
- `healthcheck` con `pg_isready`, y el servicio de la app con `depends_on: postgres: condition: service_healthy`, para que la app no arranque antes de que la base acepte conexiones.
- Servicio de la app con `DB_HOST=postgres` (nombre del servicio dentro del compose), así el código usa el mismo default que en producción.
- Red propia del compose (no redes externas): el paquete no depende de nada que tenga que existir antes en la máquina.
- Código montado como volumen (`- .:/app`) para que los cambios se reflejen sin rebuildear la imagen.
- Puerto de la app publicado al host (ej. `8000:8000`) para abrirla en `http://localhost:<puerto>`. El puerto de Postgres puede publicarse también (ej. `5432:5432`) si el desarrollador quiere conectarse con un cliente SQL.
- `container_name` fijo para la app y para la base, para poder referenciarlos en las instrucciones.
- `ENVIRONMENT=development`, con el mock de usuario de la sección 1 habilitado.

### 12.2 Datos de prueba (seed) — solo apps con base

- La base de dev debe quedar lista para usar: el `entrypoint.sh` corre las migraciones (sección 5) y, solo en `development`, un script de seed **idempotente** que carga los usuarios de prueba (al menos dos con distinto rol) y los datos mínimos para navegar la app.
- Esos usuarios de prueba son los que aparecen en el selector de impersonación de la sección 1.
- El seed nunca corre en `production`.

### 12.3 Contenido del ZIP

- Script `generar_paquete_dev.cmd` (versionado en el repo) que:
  - Copie el proyecto completo a una carpeta `app/` dentro del ZIP.
  - Excluya: `.git/`, cachés (`__pycache__/`, `venv/`, `node_modules/`), logs, bases de datos locales/legacy y `docker-compose-prod.yml`.
  - Incluya el `.env` de desarrollo **ya completado** (credenciales del Postgres local del compose, `ENVIRONMENT=development`, `DEV_USER_EMAIL`, etc.). Nunca credenciales de producción.
  - Genere el ZIP con `powershell -NoProfile -Command "Compress-Archive ..."` y valide que contenga al menos el archivo principal de la app, el `docker-compose.yml`, el `.env` y `levantar_entorno.cmd` antes de reportar éxito.
- Dentro del ZIP, en la raíz de `app/`:
  - **`levantar_entorno.cmd`**: el único paso que hace el desarrollador. Debe:
    1. Verificar que Docker Desktop esté instalado y corriendo (`docker info`); si no, mostrar un mensaje claro y terminar.
    2. Ejecutar `docker compose up --build -d`.
    3. Esperar a que la app responda en `http://localhost:<puerto>`.
    4. Abrir esa URL en el navegador.
    5. Si algo falla, mostrar `docker compose logs` y dejar la ventana abierta (`pause`) para que se pueda leer el error.
  - Para esperar entre reintentos usar `ping -n 3 127.0.0.1 >nul` en vez de `timeout /t`: `timeout` falla cuando la entrada estándar está redirigida (ej. al lanzar el `.cmd` desde otra herramienta o un agente) y el bucle de espera se vuelve inmediato.
  - `bajar_entorno.cmd`: `docker compose down` (sin `-v`, para no borrar la base). Si la app usa base, opcionalmente un `resetear_base.cmd` con `docker compose down -v` para empezar de cero.
  - `NOTAS_ENTORNO_LOCAL.md`: cómo levantarlo (doble click en `levantar_entorno.cmd`), URL de la app, usuarios de prueba y cómo cambiar de usuario, cómo conectarse a la base, y cómo resetearla.
- El ZIP resultante (ej. `<nombre-app>-dev-*.zip`) no se commitea: agregar el patrón a `.gitignore`.

### 12.4 Prueba obligatoria en la PC de TI (Docker Desktop)

Antes de entregar el paquete, TI lo prueba en su PC con Docker Desktop, partiendo **solo del ZIP** (no del repo clonado ni de una carpeta de trabajo previa), para simular exactamente lo que va a recibir el desarrollador:

1. Generar el ZIP con `generar_paquete_dev.cmd` y descomprimirlo en una carpeta nueva.
2. Asegurarse de que no queden contenedores ni volúmenes de pruebas anteriores de la misma app (`docker compose down -v` o borrarlos desde Docker Desktop), para probar desde cero.
3. Hacer doble click en `levantar_entorno.cmd`, sin editar ningún archivo.
4. Verificar:
   - [ ] El script detecta Docker Desktop, buildea y levanta app y base sin errores en los logs.
   - [ ] (Si usa base) Postgres arranca, pasa el healthcheck y la app conecta (`DB_HOST=postgres`).
   - [ ] (Si usa base) Las migraciones y el seed corren solos en el primer arranque.
   - [ ] El navegador se abre en `http://localhost:<puerto>` y la pantalla principal carga sin errores (incluidos assets estáticos).
   - [ ] (Con backend) El selector de usuario aparece y permite impersonar al menos dos usuarios de prueba con distinto rol, y los permisos cambian según el usuario.
   - [ ] (Solo frontend) Lo que la app guarda en `localStorage` (datos, API keys del usuario) se mantiene al recargar la página.
   - [ ] Un cambio en el código se refleja sin rebuildear la imagen.
   - [ ] (Si usa base) Al bajar y volver a levantar el entorno, los datos de la base se mantienen y el seed no duplica registros.
   - [ ] Con Docker Desktop cerrado, `levantar_entorno.cmd` muestra un mensaje claro en vez de fallar en silencio.
   - [ ] El ZIP no contiene `.git/`, cachés, logs, bases locales, `docker-compose-prod.yml` ni credenciales de producción.
5. Si algún punto falla, se corrige en el repo, se regenera el ZIP y se repite la prueba desde el paso 1. El paquete solo se entrega al desarrollador cuando todos los puntos pasan.
