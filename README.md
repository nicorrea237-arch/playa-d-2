# Playa D — Gestión de contenedores (La Emilia)

App de la Playa D para la operación con la reach stacker Terex: ingreso de contenedores (el nivel de la pila
se asigna solo), retiro desde cualquier nivel con **reacomodamiento por gravedad**, mapa de estibas **sobre el
plano real de la playa**, buscador por código / sector / material e historial de auditoría.

## Plano de la playa

Las posiciones salen del plano de Logística `docs/plano/PLAYA D-Propuesta Hibrida 5A-5B.pdf` (como el plano de
planta de Control de Llaves y de A-SUPPLY 3D): cada rectángulo de contenedor del PDF es una posición de estiba.

| Zona | Posiciones | Ids |
|---|---|---|
| Banda A (norte) | 3 filas × 10 | `A1-01` … `A3-10` |
| Banda B | 6 filas × 8 + 3 verticales en la punta oeste | `B1-01` … `B6-08`, `BV-01` … `BV-03` |
| Banda C | 6 filas × 8 | `C1-01` … `C6-08` |
| Banda D (sur) | 3 filas × 6 | `D1-01` … `D3-06` |
| Preparación / descarga ("Cnt descarga") | 6 | `P-01` … `P-06` |

Filas numeradas de norte a sur, columnas de oeste a este. El plano tiene dos disposiciones y el admin elige la que
está en uso: **5A** = posiciones verdes (99 + 6) y **5B** = verdes + rojas (147 + 6). Con estiba de 5 dan 495 y
740 contenedores, como dice la leyenda del plano.

Si Logística cambia el plano: reemplazar el PDF en `docs/plano/` y correr
`python herramientas/extraer_plano.py "docs/plano/<archivo>.pdf"` (requiere `pymupdf==1.28.2`). Regenera
`app/shared/plano-playa-d.js` (posiciones) y `app/public/img/plano-playa-d.svg` (dibujo de fondo, sin los
contenedores) y falla si los totales no coinciden con la leyenda (99 / 48 / 6).

Versión original: repo de Nico (`Playa-D-descarga--main.zip`, generado con AI Studio, datos en una Google
Sheet vía Apps Script). Esta versión la adapta al **SPEC de TI** (`SPEC-adaptar-app-docker-La-Emilia.md`):
ver [CAMBIOS.md](CAMBIOS.md) para el detalle y la revisión de la versión original.

## Clasificación (SPEC §0)

**App con backend.** La playa es un estado compartido entre operadores (cabina de la Terex, Logística, etc.),
cada maniobra queda auditada con quién la hizo, y hay permisos distintos por usuario. Por eso:

- PostgreSQL (`DB_HOST`, `DB_PORT`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`), migraciones automáticas al arrancar.
- Identidad por header `X-Email` (nginx). Sin login propio. Mock de usuario solo en desarrollo.
- Roles en la tabla `pd_usuarios`: **consulta** (ve mapa, buscador, historial y exporta), **operador**
  (además registra ingresos y retiros) y **admin** (además elige la disposición del plano, la altura máxima y los roles).

## Estructura

```
Dockerfile                 build en etapas: deps -> build (vite) -> dev (local) / prod (Portainer)
docker-compose.yml         desarrollo local: app + PostgreSQL propio + datos de prueba
docker-compose-prod.yml    stack de Portainer: redes externas nginx y postgres, sin puertos publicados
entrypoint.sh              migraciones -> (seed solo en development) -> servidor
.env.template / .env       variables documentadas / .env vacío para que Portainer precargue las claves
levantar_entorno.cmd       doble click: levanta el entorno local y abre el navegador
app/
  server/                  Node + Express (un solo puerto, 8797): API, /healthz, sirve la interfaz
    index.js               rutas, BASE_PATH, Vite en vivo (dev), archivos compilados (prod), apagado seguro
    playa.js               reglas de negocio: ingreso, retiro con gravedad, configuración, usuarios
    auth.js                X-Email / mock de desarrollo / roles
    db.js                  pool de Postgres y migraciones (agregar siempre al final de MIGRACIONES)
    admin.js               tareas de administración (migrar, seed, usuario, importar-gas)
    seed.js                usuarios y playa de prueba (solo development)
  shared/                  validación ISO 6346, catálogos y posiciones del plano (servidor e interfaz)
    plano-playa-d.js       GENERADO desde el PDF: posiciones, zonas, disposiciones y vistas
  public/img/plano-playa-d.svg  GENERADO: dibujo del plano sin los contenedores (fondo del mapa)
  src/                     interfaz React + Tailwind (la de Nico, contra la API)
    components/PlanoPlaya.tsx  el plano con cada posición coloreada según la ocupación
docs/plano/                PDF del plano de Logística (fuente)
herramientas/extraer_plano.py  regenera el plano a partir del PDF
```

## Deploy en el servidor (TI)

1. **Base de datos** (a mano, una sola vez, en el PostgreSQL del servidor):
   ```sql
   CREATE USER playad WITH PASSWORD '<clave>';
   CREATE DATABASE playad OWNER playad;
   ```
2. **Stack en Portainer** desde el repo (rama `test` en docker-dev, `main` en docker-prod), archivo
   `docker-compose-prod.yml`. Variables:

   | Variable | Valor |
   |---|---|
   | `DB_USER`, `DB_PASSWORD`, `DB_NAME` | las del paso 1 (obligatorias) |
   | `ADMIN_EMAILS` | mails de los administradores, separados por coma (obligatoria) |
   | `BASE_PATH` | `/playa-d-descarga` (o el subpath que se publique) |
   | `CACHE_BUST` | cualquier valor; cambiarlo y redeployar fuerza el rebuild |
   | `ROL_POR_DEFECTO` | opcional: `consulta` (default) u `operador` para quien entra sin estar en la tabla |
   | `DB_HOST`, `DB_PORT`, `LOG_LEVEL` | opcionales (`postgres`, `5432`, `INFO`) |

3. **nginx** (`nginx-docker`): `APPn=/playa-d-descarga|playa-d-descarga:8797|auth` (o con la lista de mails al
   final si se quiere limitar quién entra). Las migraciones corren solas al arrancar el contenedor.
4. Entrar con un mail de `ADMIN_EMAILS` → **Configuración** → elegir la disposición en uso (5A o 5B, viene en 5A)
   y la altura máxima y, en
   **Usuarios y roles**, dar rol `operador` a quienes registran maniobras. Quien entra por primera vez queda
   con `ROL_POR_DEFECTO` y aparece en esa lista.

### Traer los datos de la versión anterior (Google Sheets)

Una sola vez, con la base vacía. Mismo contenedor y mismas variables que la app:

```sh
docker exec -it playa-d-descarga node server/admin.js importar-gas "https://script.google.com/macros/s/<id>/exec"
```

Si el servidor no sale a internet: abrir esa URL con `?action=estado` en el navegador, guardar el JSON, copiarlo
al contenedor (`docker cp estado.json playa-d-descarga:/tmp/`) e importar `/tmp/estado.json`. Trae todos los
contenedores y los **últimos 200 movimientos** (es lo que entrega el Apps Script); el historial anterior
queda en la hoja MOVIMIENTOS. `--reemplazar` pisa lo que haya en la base.

La versión anterior usaba una grilla inventada (calles `C-01`… y filas `F-01`…) que no existe en el plano real:
los contenedores que están en la playa solo se importan si su posición en la Sheet es un id del plano (ej. `B4-01`).
Si no, el import se cancela y lista cuáles; con `--solo-historial` se traen los retirados y los movimientos (con la
posición vieja como texto) y la playa se registra de nuevo desde la cabina.

Después de migrar, **dar de baja el Apps Script** (Implementar → Administrar implementaciones → Archivar) o
restringirlo al dominio: hoy acepta lecturas y escrituras de cualquiera que tenga la URL.

### Otras tareas

```sh
docker exec -it playa-d-descarga node server/admin.js usuario alguien@laemilia.com.ar operador "Nombre"
docker logs -f playa-d-descarga        # logs (todo va a stdout)
```

## Desarrollo local

Ver [NOTAS_ENTORNO_LOCAL.md](NOTAS_ENTORNO_LOCAL.md): doble click en `levantar_entorno.cmd`, app en
http://localhost:8797 con usuarios de prueba y selector "Ver como". El paquete para un desarrollador se arma con
`generar_paquete_dev.cmd`.

## API

Todas las rutas requieren `X-Email` salvo `/healthz`. Errores: `{ "error": "mensaje" }` con 400 / 401 / 403 / 404 / 409.

| Método y ruta | Rol | Qué hace |
|---|---|---|
| `GET /healthz` | — | proceso y base OK |
| `GET /api/yo` | todos | usuario, rol, entorno (y usuarios de prueba en development) |
| `GET /api/estado` | todos | configuración, contenedores en playa + retirados de los últimos 90 días, últimos 300 movimientos |
| `POST /api/ingresos` | operador | `{codigoISO, posicion, tipo, naviera, tara, observaciones, sectores, materiales, forzarCodigo?}` (`posicion` = id del plano, ej. `B4-01`) |
| `POST /api/retiros` | operador | `{codigoISO, motivo}`; devuelve los reacomodados |
| `PUT /api/config` | admin | `{disposicion: '5A'\|'5B', alturaMaxima, maquinaId, depositoNombre}` |
| `GET/PUT /api/usuarios` | admin | lista / alta-cambio `{email, nombre, rol, activo}` |
| `GET /api/exportar/contenedores.csv[?estado=todos]` | todos | CSV para Excel (`;`, UTF-8) |
| `GET /api/exportar/movimientos.csv[?desde=AAAA-MM-DD&hasta=AAAA-MM-DD]` | todos | historial completo o por rango |
