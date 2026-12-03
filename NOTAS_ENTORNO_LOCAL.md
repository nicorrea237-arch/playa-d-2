# Playa D — entorno de desarrollo local

Lo único que hace falta instalar es **Docker Desktop** (abierto, con "Engine running").

## Levantar

Doble click en **`levantar_entorno.cmd`**. Construye la imagen, levanta la app y su base PostgreSQL, espera a que respondan y abre el navegador en:

**http://localhost:8797**

La primera vez tarda unos minutos (descarga imágenes e instala dependencias). Si algo falla, la ventana muestra los logs y queda abierta para leer el error.

| Script | Qué hace |
|---|---|
| `levantar_entorno.cmd` | Levanta (o actualiza) app + base y abre el navegador. |
| `bajar_entorno.cmd` | Baja todo **sin borrar** la base. |
| `resetear_base.cmd` | Baja todo y **borra** la base; al volver a levantar se recrea con los datos de prueba. |

Logs en vivo: `docker compose logs -f` (desde esta carpeta).

## Usuarios de prueba

En producción el usuario lo define nginx (header `X-Email`). Acá se simula: arriba, en la barra amarilla **DESARROLLO · VER COMO**, se elige el usuario y la página se recarga como esa persona (guarda la cookie `dev_user_email`). "Otro mail…" permite simular cualquier mail (entra con el rol por defecto, `consulta`).

| Mail | Rol | Qué puede hacer |
|---|---|---|
| `dev@laemilia.com.ar` | admin | Todo, más **Configuración** (disposición 5A/5B del plano, altura máxima y roles de usuarios). Usuario por defecto. |
| `operador@laemilia.com.ar` | operador | Operación cabina: ingresos y retiros. |
| `consulta@laemilia.com.ar` | consulta | Mapa, buscador, historial y exportaciones. No ve la cabina ni los botones de retiro. |
| `deshabilitado@laemilia.com.ar` | — | Usuario deshabilitado: ve el aviso de "sin acceso" (botón amarillo para volver al usuario por defecto). |

La base arranca con una **playa de muestra** sobre el plano real, en disposición 5A: unos 130 contenedores en 52 posiciones (algunas llenas, 5/5) y 2 retirados. El seed no duplica nada al reiniciar; `resetear_base.cmd` vuelve a dejarla como recién instalada.

Para probar: como `operador@`, ingresar un código (ej. `MSKU8291037`) tocando en el plano una posición con lugar; retirar uno de nivel intermedio de una pila (desde Buscador → Retirar, o tipeando su código en la cabina) y ver en Historial el RETIRO y los REACOMODAMIENTOS de los que estaban arriba. Un código con el dígito verificador mal (ej. `MSKU8291034`) queda bloqueado salvo que se marque "ingresar igual". El botón **SIMULAR OCR** (solo existe en desarrollo) carga códigos de ejemplo.

## Programar

- El código está en `app/` y está montado en el contenedor: **no hace falta rebuildear**.
  - Interfaz (`app/src/`, `app/shared/`): Vite la recarga sola en el navegador al guardar.
  - Servidor (`app/server/`, `app/shared/`): se reinicia solo en 1-2 segundos; después, F5.
  - En Windows los cambios en el volumen no generan eventos dentro del contenedor: Vite y nodemon usan *polling*.
- Cambios en `app/package.json` (dependencias), `Dockerfile` o `entrypoint.sh`: volver a ejecutar `levantar_entorno.cmd` (rebuildea). Las versiones van fijas y con `package-lock.json`; para agregar una dependencia sin instalar Node en la PC:
  `docker compose exec playa-d-descarga sh -c "cd /opt/lesa/app && npm install --package-lock-only <paquete>@<versión>"` y después fijar la versión exacta en `package.json`.
- Chequeo de tipos: `docker compose exec playa-d-descarga tsc --noEmit -p /opt/lesa/app/tsconfig.json`
- Cambios de esquema de base: agregar una migración **al final** de `MIGRACIONES` en `app/server/db.js` (nunca modificar las ya aplicadas). Corren solas al arrancar.
- Toda la configuración va por variables de entorno (ver `.env.template`). No hardcodear hosts, claves ni URLs. En la interfaz, todo `fetch` o link va **relativo** (`api/...`, `img/...`, nunca `/api/...`): en producción la app vive bajo un subpath y el servidor inyecta `<base href="BASE_PATH/">`.
- Las reglas de negocio (niveles, gravedad, validaciones) viven en el servidor (`app/server/playa.js`). La interfaz no guarda estado propio: lee `/api/estado` cada 15 segundos.

## Base de datos

- Desde la máquina: host `localhost`, puerto **5797**, base `playad`, usuario `playad`, clave `playad-local` (credenciales solo locales, del `.env` de este paquete).
- Desde la línea de comandos: `docker exec -it playa-d-descarga-dev-db psql -U playad -d playad`
- Tablas: `pd_contenedores` (uno por estadía en la playa; `estado` DEPOSITADO / RETIRADO), `pd_movimientos` (auditoría: INGRESO, RETIRO, REACOMODAMIENTO, con operador), `pd_config` (grilla: calles, filas, altura máxima), `pd_usuarios` (roles), `pd_migraciones`.

## Contenedores

- App: `playa-d-descarga-dev` · Base: `playa-d-descarga-dev-db` · Volumen de datos: `playa-d-descarga-dev_pgdata`.
