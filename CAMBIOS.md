# Cambios

## 2026.11.30-r2 — mapa sobre el plano real de la Playa D

Lo que pidió Nico: el mapa con el plano real de la playa, como el plano de planta de Control de Llaves y de A-SUPPLY 3D.
Fuente: `PLAYA D-Propuesta Hibrida 5A-5B.pdf` (Logística), guardado en `docs/plano/`.

- **Posiciones reales en lugar de la grilla inventada** (4 calles × 15 filas, que no existía): las 153 posiciones
  salen de los rectángulos de contenedores del PDF (99 verdes, 48 rojas, 6 de preparación, igual que la leyenda).
  Ids por zona, fila de norte a sur y columna de oeste a este: `A1-01` … `D3-06`, `BV-01..03` (las verticales de
  la punta oeste de la banda B) y `P-01..06` (preparación / "Cnt descarga"). Tres de los contenedores estaban
  dibujados con líneas sueltas en el PDF (B4-01, B5-01, B6-01); la herramienta los reconstruye y valida los totales.
- **Mapa**: el dibujo del plano (zona de ampliación, recorridos de camión, cotas, balanza, hangar, nave) con cada
  posición encima coloreada según la ocupación (libre / 1 a 4 / llena) y su id. Vista "Playa" y "Plano completo".
  Tocar una posición abre el corte de la pila. Ocupación por zona arriba. Modo nocturno invierte el dibujo.
- **Cabina**: la posición se toca en el plano (o se elige de una lista agrupada por zona); en modo retiro se ve en
  el plano dónde está el contenedor. **Buscador**: filtro por zona y "Localizar en mapa" resalta la posición.
- **Disposición 5A / 5B** (Configuración, solo admin) en lugar de calles y filas: 5A = solo verdes (99 + 6),
  5B = verdes + rojas (147 + 6). Viene en 5A. No deja pasar a 5A si hay contenedores en posiciones rojas.
- Base: `posicion` (id del plano) en lugar de `calle` + `fila` en contenedores y movimientos; `disposicion` en
  lugar de `calles` / `filas_por_calle` en la configuración. Como la app todavía no se desplegó, se corrigió la
  migración 1 (el entorno local se recrea con `resetear_base.cmd`).
- Importador desde la Sheet: la grilla vieja no existe en el plano; los contenedores en la playa se importan solo si
  su posición es un id del plano, o con `--solo-historial` se traen retirados y movimientos.
- `herramientas/extraer_plano.py` regenera posiciones y dibujo si Logística cambia el PDF.
- El servidor rechaza textos que no llegan en UTF-8 (antes los guardaba con caracteres rotos).

**A confirmar con Logística / Nico**: qué disposición se usa (5A o 5B), si los nombres de posición (A1-01…) les
sirven o usan otros, y si los contenedores negros junto a la nave (fuera de la playa) también se tienen que registrar.

## 2026.11.30-r1 — adaptación al SPEC de TI (primera versión LESA)

Parte del repo de Nico, `Playa-D-descarga--main.zip` (30/11/2026; app de AI Studio publicada en GitHub Pages,
con los datos en una Google Sheet a través de un Apps Script). No había ZIP adaptado por TI de esta app: esta es
la primera adaptación. Se mantiene la interfaz de Nico (pestañas, mapa, corte de pila, buscador, teclado de
cabina, modo día/noche) y las reglas de la playa (nivel automático sin huecos, tope de altura, sin duplicados,
retiro desde cualquier nivel con descenso por gravedad).

### Revisión de la versión original: qué había que corregir

**Seguridad y datos**
- **El Apps Script estaba publicado con acceso "Cualquier usuario"** y su URL estaba fija en el código (y en un
  sitio de GitHub Pages). Cualquiera con la URL podía leer la playa completa, registrar ingresos/retiros o
  **borrar todo** (`resetDemo`, `clearHistory`) sin identificarse. → Se reemplaza por PostgreSQL + API propia
  detrás de nginx. Después de migrar los datos hay que archivar esa implementación del Apps Script.
- **"Restablecer demo" borraba la playa real**: el botón del encabezado reemplazaba la hoja CONTENEDORES por 60
  contenedores inventados y vaciaba MOVIMIENTOS. → Eliminado. En desarrollo, los datos de prueba los carga el
  seed y se resetean con `resetear_base.cmd`.
- **El historial de auditoría se podía borrar** desde la pestaña Historial ("LIMPIAR"). → Eliminado: la
  auditoría no se borra desde la app.
- **No quedaba quién hizo cada maniobra**: el operador era siempre el texto fijo `TEREX-01 / Cabina`. → Ahora es
  el mail del usuario autenticado (header `X-Email`), en cada movimiento, y se ve en la columna OPERADOR.
- **Estado divergente entre equipos**: cada navegador guardaba la playa en su `localStorage` y la escribía
  primero ahí; si el Apps Script fallaba, la maniobra quedaba solo en ese equipo (con un aviso de 4 segundos) y
  nunca se reintentaba. Si el Apps Script no respondía, un navegador nuevo mostraba una **flota aleatoria de
  muestra** como si fuera la playa real. → El servidor es la única fuente de verdad: la interfaz muestra lo que confirma la
  base y se actualiza sola cada 15 s; si no hay conexión lo dice en rojo y no simula maniobras.
- **Config de Firebase con API key** (`firebase-applet-config.json`, reglas de Firestore) y dependencias
  `firebase` y `@google/genai` incluidas pero sin uso. → No se copiaron al repo nuevo.

**Validaciones**
- **Códigos ISO 6346 inválidos entraban igual**: el dígito verificador se mostraba como advertencia
  ("PERMITIDO CONTINUAR") y nada lo frenaba. Además **10 de los 12 códigos "realistas" del simulador de OCR
  tenían el dígito verificador mal**, así que el simulador cargaba códigos inválidos. → El servidor rechaza
  códigos con formato o dígito inválido; si el código real es así, el operador marca "ingresar igual" y queda
  registrado (`codigo_verificado = false` y nota en el movimiento). Muestras del simulador corregidas.
- Sin validar tara, calle/fila, sectores ni materiales (ej. tara 38000 kg pasaba). → Validación en el servidor:
  tara 1000–10000 kg, calle y fila dentro de la grilla configurada, sectores del catálogo, materiales con cantidad
  y unidad válidas, largos máximos.
- La altura máxima de la hoja CONFIG_PLAYA no se respetaba en el Apps Script (tenía 5 fijo), y la pantalla tenía
  "4 calles · 15 filas · 5 niveles" y las calles C-01..C-04 escritas a mano en el buscador y el corte de pila.
  → Todo sale de la configuración de la playa.

**Operación**
- El formulario de cabina se **borraba antes** de que el servidor confirmara: si la maniobra fallaba (fila llena,
  duplicado) el operador perdía lo cargado. → Se limpia recién cuando el servidor confirma.
- **Retiro de un solo click** desde el buscador y desde el corte de la pila, sin confirmación. → Pide
  confirmación y avisa cuántos contenedores bajan por gravedad.
- El simulador de OCR ("ESCANEAR OCR") inventaba lecturas con 99,4% de confianza. → Renombrado "SIMULAR OCR" y
  disponible solo en el entorno de desarrollo.
- El indicador de ocupación decía "TEU" pero contaba posiciones (un 40' son 2 TEU). → "POSICIONES".

**Formato / SPEC**
- `vite.config.ts` con `base: '/Playa-D-descarga-/'` (ruta de GitHub Pages), logo con ruta absoluta
  `/assets/...` y fuentes desde Google Fonts. → `base: './'`, `<base href>` inyectado por el servidor, rutas
  relativas y fuentes empaquetadas (`@fontsource`).
- Dependencias con `^` y `bun.lock`. → Versiones fijas y `package-lock.json`.
- Workflow de deploy a GitHub Pages (`.github/workflows/deploy.yml`). → No se copió: el deploy es por Portainer.

### Qué se agregó (SPEC de TI)

- **Servidor Node + Express** en un solo puerto (8797): API JSON, `/healthz`, sirve la interfaz compilada; en
  desarrollo levanta Vite adentro (recarga en vivo, *polling* para Windows). Logs a stdout. Apagado seguro con
  SIGTERM. ~30 MB de RAM en producción.
- **PostgreSQL** con `DB_HOST/DB_PORT/DB_USER/DB_PASSWORD/DB_NAME`. Migraciones idempotentes en `entrypoint.sh`.
  Tablas `pd_contenedores`, `pd_movimientos`, `pd_config`, `pd_usuarios`, `pd_migraciones`.
- **Maniobras en transacción** con bloqueo por pila (equivale al `LockService` del Apps Script) e índices únicos
  (un código no puede estar dos veces en la playa; dos contenedores no pueden ocupar la misma posición). Probado
  con 6 ingresos simultáneos a una pila de 5: entran 5 y el sexto recibe "fila llena".
- **Identidad por `X-Email`** y **roles** (consulta / operador / admin) en `pd_usuarios`; `ADMIN_EMAILS` como
  admins fijos; quien entra por primera vez queda con `ROL_POR_DEFECTO` y aparece en la lista del admin.
  Mock de usuario y barra "Ver como" solo en `ENVIRONMENT=development`.
- **Configuración** (solo admin): grilla de la playa (calles, filas, altura máxima, máquina, nombre) y usuarios.
  No deja achicar la grilla si quedan contenedores afuera.
- **Exportaciones CSV para Excel** (reemplazan mirar la Sheet): contenedores en playa, todos con retirados, y
  movimientos por rango de fechas.
- **Importación desde la versión anterior**: `node server/admin.js importar-gas <url|json>`.
- Empaquetado igual a los ZIPs de TI: `docker-compose.yml` (dev, Postgres propio, seed) y
  `docker-compose-prod.yml` (redes externas, `pull_policy: build`, `CACHE_BUST`), `.env.template`, `.env` vacío,
  `levantar_entorno.cmd`, `bajar_entorno.cmd`, `resetear_base.cmd`, `generar_paquete_dev.cmd`,
  `NOTAS_ENTORNO_LOCAL.md`.

### Pendiente / a confirmar con Logística

- ~~La grilla por defecto (4 calles × 15 filas × 5 niveles) es la que traía la app de Nico~~ → resuelto en r2 con
  el plano real.
- Los sectores (incluido "Miguel Lette") son los de la versión original.
- El OCR real (cámara de la cabina) no existe todavía: el botón es un simulador de desarrollo.
