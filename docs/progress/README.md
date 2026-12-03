# Registro de avance

Estado del desarrollo por fase (según la sección 14 de `docs/specs-and-design.md`), con lo hecho, lo pendiente y por dónde seguir. Se actualiza al terminar cada fase o funcionalidad.

**Última actualización:** 2026-12-03 (Bloque 9 cerrado) · Versión de la app: **1.0.1** en producción · Git: repositorio público en GitHub ([JulianSN62/ToDo-List-App](https://github.com/JulianSN62/ToDo-List-App)) desde el 2026-10-02 (X88). Push solo cuando se pide explícitamente (X89).

**Avance: 100 % de la v1. La app está en producción:**
- la **web** está publicada en Netlify e instalada como app en tu PC;
- el **APK firmado 1.0.1** está instalado en tu celular (moto g71 5G, Android 12);
- la **limpieza diaria** del servidor está desplegada (`todo-cleanup`);
- la base es **compartida**: el ToDo vive en el schema `todo` y el Gestor de gastos puede sumarse con el kit (Bloque 9).

## Estado general

| Fase | Estado | Detalle |
|---|---|---|
| 0 — Fundamentos | ✅ Hecha | [phase-00-foundations.md](./phase-00-foundations.md) |
| 1 — Backend y autenticación | ✅ Hecha · login real en web y celular · sesión persistente tras reiniciar · Spike B confirmado en tu celular | [phase-01-backend-auth.md](./phase-01-backend-auth.md) |
| 2 — Datos local-first y sync | ✅ Hecha · sincronización real PC ↔ celular, también sin conexión | [phase-02-data-sync.md](./phase-02-data-sync.md) |
| 3 — Carpetas | ✅ Hecha | [phase-03-folders.md](./phase-03-folders.md) |
| 4 — Tareas (núcleo) | ✅ Hecha | [phase-04-tasks.md](./phase-04-tasks.md) |
| 5 — Etiquetas, Hoy, búsqueda, links | ✅ Hecha · links probados en el celular | [phase-05-tags-today-search.md](./phase-05-tags-today-search.md) |
| 6 — Configuración, respaldo, limpieza programada | ✅ Hecha · Edge Function desplegada · falta solo la prueba manual 12.5 (opcional) | [phase-06-settings-backup-cleanup.md](./phase-06-settings-backup-cleanup.md) |
| 7 — PWA y desktop | ✅ Hecha · **publicada en Netlify** | [phase-07-pwa.md](./phase-07-pwa.md) |
| 8 — Android y notificaciones | ✅ Hecha · **lista del spec 15.2 completa en tu celular** | [phase-08-android-base.md](./phase-08-android-base.md) |
| 9 — Archivos y fotos | ✅ Hecha · **cámara** y subida sin conexión probadas en el celular | [phase-09-files.md](./phase-09-files.md) |
| 10 — Pulido y entrega | ✅ Hecha · UX revisada en el celular · **APK firmado 1.0.0 instalado** | [phase-10-polish.md](./phase-10-polish.md) |
| Bloque 9 — Base compartida (schema `todo`) | ✅ Hecho · corte en vivo el 2026-12-03, sin pérdida de datos · falta borrar la copia del corte desde el 2026-12-10 | [block-09-shared-db.md](./block-09-shared-db.md) |
| Tests E2E (spec 15.1) | ✅ `npm run e2e`, 96 tests | [e2e-tests.md](./e2e-tests.md) |

## Plan (cerrado el 2026-10-05)

Bloques chicos, cada uno cerrado con lint, typecheck, tests, build y E2E en verde, documentación al día, **un commit** y tu confirmación.

- **Bloques 0 a 7 — ✅ hechos:** app web, PWA, sincronización, archivos, pulido y notificaciones de Android.
- **Bloque 8 — ✅ hecho:** entrega en el celular y versión 1.0.0. Detalle abajo.
- **Bloque 9 — ✅ hecho:** base compartida con otras apps. El ToDo pasó al schema `todo` (X134–X142). Detalle abajo.
- **Después:** las mejoras de la sección 16 del spec, cuando quieras (por ejemplo: importar respaldo, papelera, tareas recurrentes o widget).

## Última tanda: Bloque 9 — Base compartida (2026-12-03)

Plan de la sesión en 3 fases (X141):
- **9A:** código y migraciones, sin tocar la base. ✅
- **9B:** el corte en vivo, con vos y el celular por cable. ✅
- **9C:** cierre y commit. ✅

**Elecciones:**
- **opción B:** nada en `public`, el ToDo en `todo`;
- Claude lee con un **rol propio limitado a `todo`**;
- **nada del gestor se crea desde acá**, se deja un kit;
- Claude publica la web, despliega la función e instala el APK.

Detalle en [block-09-shared-db.md](./block-09-shared-db.md).

- **Migraciones nuevas** (corridas en Supabase el 2026-12-03):
  - mover todo a `todo` / `todo_private`;
  - rol `todo_claude_reader`;
  - tarea diaria `todo-cleanup-daily`.
  - Las dos primeras se verifican solas. La reversa está probada.
- **Nombres con prefijo `todo`:**
  - Edge Function `todo-cleanup`;
  - tarea de cron `todo-cleanup-daily`;
  - el trigger de `auth.users` iba a ser `todo_on_auth_user_created`, pero Supabase no permitió renombrarlo: sigue como `on_auth_user_created` y queda registrado como del ToDo (X142).
  - Otra app no los puede pisar por accidente.
- **App 1.0.1:**
  - el cliente usa el schema `todo`;
  - las Sync Streams pasan a `"todo"."<tabla>"`;
  - el conector ya no pierde cambios si una tabla "no existe" por un rato (X139).
- **`npm run db:read`:** lectura de la base para Claude, solo de `todo`.
- **Guía de la base compartida** (`docs/Plan-DB-compartida.md`), con el registro de dueños y el **kit para el gestor** (`docs/shared-db/kit-nueva-app/`).

**Verificación (9A):**
- `npm run lint` y `npm run typecheck`: sin errores.
- `npm test`: **297 tests** (42 archivos).
- `npm run build`: OK.
- `npm run e2e`: **96 de 96**.
- `npm run android:build`: APK 1.0.1 (código 10001).
- Detalle en [block-09-shared-db.md](./block-09-shared-db.md#verificación-de-9a).

**Corte en vivo (9B), 2026-12-03:**
- Copia del corte: 13 carpetas, 62 tareas, 4 adjuntos y 1 fila de ajustes. Después de mover todo a `todo`, las 8 tablas coinciden.
- Web 1.0.1 publicada con la CLI de Netlify y APK 1.0.1 instalado por cable.
- *Exposed schemas* necesitó `notify pgrst, 'reload config'` para aplicarse (ya está en `SETUP.md`).
- `todo-cleanup` y `todo-cleanup-daily` funcionando. La función vieja está borrada.
- `npm run db:read` lee `todo`. La base le niega `auth`, `storage`, `vault`, `todo_private`, `cron` y cualquier escritura.
- Sincronización celular ↔ PC y adjuntos probados por vos.
- Detalle en [block-09-shared-db.md](./block-09-shared-db.md#cómo-salió-el-corte-2026-12-03).

## Tanda anterior: Bloque 8 — Entrega en el celular y versión 1.0.0 (2026-10-05)

Plan de la sesión en 7 fases (X126):
- 8A: cámara y versión 1.0.0.
- 8B: servidor.
- 8C: celular por cable.
- 8D: cuenta real.
- 8E: correcciones.
- 8F: builds de producción.
- 8G: cierre.

Decisiones X126–X133.

- **Cámara:** "+ Foto" en la ventana de la tarea abre la cámara del celular (también en el navegador de un celular). La foto se comprime y se sube como cualquier adjunto (X127).
- **Probado en tu celular** (moto g71 5G, Android 12), por cable, con tu cuenta real. Detalle en [phase-08-android-base.md](./phase-08-android-base.md):
  - avisos y recordatorios con la app cerrada y sin internet;
  - la anclada que no se puede sacar;
  - reinicio, actualización de la app y reprogramación;
  - permisos quitados y ahorro de batería;
  - gestos, teclado, botón atrás, temas y vista horizontal;
  - trabajo sin conexión y sincronización al volver la red.
- **Corregido gracias al celular:**
  - las barras del sistema se veían grises: ahora la app es de borde a borde (X128);
  - en modo avión la app creía que había internet (X129);
  - un estado "En la nube" que aparecía un momento;
  - un canal de notificaciones en inglés ("Default", ahora "Otras");
  - el texto de las alarmas exactas;
  - el nombre del respaldo, `todo-list-respaldo-…json` (X130).
- **Producción:**
  - Edge Function de limpieza desplegada (X132);
  - web publicada en Netlify y comprobada (X131);
  - APK firmado 1.0.0 con tu keystore, instalado en el celular;
  - `docs/SETUP.md` paso 16: uso diario, respaldo y planes gratuitos (X133).

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**274 tests**, 39 archivos) y `npm run build`: sin errores.
- `npm run e2e`: **96 de 96** en verde.
- `npm run android:build` (debug) y `npm run android:release` (firmado, verificado con `apksigner`: esquema v2, versión 1.0.0, código 10000).
- En el celular: la lista completa del spec 15.2, con evidencia del sistema (`dumpsys alarm` y `dumpsys notification`) y capturas.
- Sitio publicado: rutas, cabeceras de seguridad, caché y service worker comprobados.
- Datos de prueba borrados, alertas otra vez en 09:00 y tema en "Sistema".

## Tanda anterior: Bloque 7 — Notificaciones de Android (2026-10-04)

Plan de la sesión en 6 fases (X116): 7A datos y lógica pura, 7B interfaz, 7C servicio de Android y reconciliación, 7D diagnóstico, 7E pruebas y 7F cierre. Detalle en [phase-08-android-base.md](./phase-08-android-base.md); decisiones X116–X125.

- **Recordatorios:** con mensaje opcional y varias fechas y horas, desde la ventana de la tarea o el menú "⋯". En la fila, una campana con la cantidad.
- **Tareas ancladas:** notificación fija con un plugin propio.
  - Vuelve si la descartás, al reiniciar el celular y al actualizar la app.
  - Tocarla abre la tarea y la notificación queda.
- **Avisos de vencimiento** con la configuración de Ajustes → Alertas.
- **También en la web:** recordatorios y anclado se editan desde la PC y llegan al celular cuando abrís la app (X117).
- **Ajustes → Notificaciones** (solo Android): permiso, alarmas exactas, batería, guía, notificación de prueba y lista de ancladas.
- **Navegador o WebView viejo:** en vez de una pantalla en blanco se ve cómo actualizarlo (X125).

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**268 tests**, 38 archivos) y `npm run build`: sin errores.
- `npm run e2e`: **94 de 94** en verde (8 nuevos de recordatorios y anclado, más axe en la ventana del recordatorio).
- `npm run android:build`: APK 0.10.0 (código 1000).
- **Emulador Android 14 con tu cuenta real:**
  - recordatorios con la app cerrada y sin conexión;
  - aviso de vencimiento;
  - reinicio sin abrir la app;
  - tocar las notificaciones;
  - deslizar, desanclar y completar la anclada;
  - permisos y diagnóstico;
  - cerrar sesión.
  - Los datos de prueba se borraron y tus alertas quedaron como estaban.
- **Sin probar todavía:** tu celular (Android 12) y un recordatorio creado desde la PC.

## Tanda anterior: Bloque 6 — Pulido web (2026-10-03)

Plan de la sesión en 6 fases (X106): 6A carga y rendimiento, 6B errores, 6C accesibilidad, 6D estados vacíos y textos, 6E Android y documentación, 6F cierre. Detalle en [phase-10-polish.md](./phase-10-polish.md).

- **Más rápida al abrir y al actualizar:** pantallas y ventanas que se cargan a demanda, librerías en archivos aparte que quedan en caché y 1,2 MB menos para guardar sin conexión.
- **Listas largas:** con 1000 tareas, completar una tarda unos 190 ms en vez de unos 600 ms medido aparte (entre 265 y 460 ms durante la suite completa, con 4 navegadores a la vez): solo se redibuja la fila que cambia.
- **Errores:** nunca más una pantalla en blanco. Avisa si la base del dispositivo no abre (por ejemplo, en una ventana privada).
- **Accesibilidad:**
  - Contraste AA en los dos temas; los botones de modo oscuro tienen texto oscuro (tu elección).
  - El foco vuelve al cerrar las ventanas y hay enlace "Saltar al contenido".
  - **Ctrl+Z** deshace la última eliminación.
  - Nombres claros para lectores de pantalla y revisión automática con axe.
- **"Mover a…" como árbol plegable**, estados vacíos nuevos y textos repasados.
- **Android:** APK de release firmado listo para cuando crees tu keystore; el menú de compartir ya no puede ver todo el almacenamiento.
- **`SETUP.md`:** APK firmado, restaurar desde cero y publicar una versión nueva.

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**231 tests**, 35 archivos) y `npm run build`: sin errores.
- `npm run e2e`: **86 de 86** en verde (41 en mobile y 45 en desktop; 22 nuevos: accesibilidad con axe, listas largas, árbol de "Mover a…" y Ctrl+Z).
- `npm run android:build` compila. `npm run android:release` con un keystore descartable: firmado y verificado con `apksigner` (versión 0.9.0, código 900). No se instaló en el celular (X84).
- **Sin probar todavía (necesita tu cuenta o el celular):** lo de siempre con la cuenta real, y el APK firmado en el teléfono.

## Tanda anterior: Bloque 5 — Archivos adjuntos en web (2026-10-02)

Plan de la sesión en 5 fases (X96): 5A servidor, 5B datos y plataforma, 5C interfaz, 5D pruebas y 5E cierre. Decisiones del usuario en X97 y técnicas en X98–X104. Detalle en [phase-09-files.md](./phase-09-files.md).

- **Adjuntar:** "+ Archivo" en la ventana de la tarea.
  - Varios a la vez, de cualquier tipo. Se adjuntan al guardar, como los links.
  - Las fotos se comprimen (1600 px, calidad 0,8). Se rechaza lo que pase de 10 MB.
- **Lista con estado:** miniatura o ícono, tamaño y "Pendiente de subir" / "Subiendo…" / "No se pudo subir" con **Reintentar** / "En la nube". Se ve en la ventana y en los detalles de la fila.
- **Sin conexión:** el archivo se guarda en el dispositivo y una **cola** lo sube cuando vuelve la red, con reintentos.
- **Abrir:** fotos en un visor, PDF en pestaña nueva, el resto se descarga.
  - Si no está en el dispositivo, se baja con una URL firmada y queda guardado para verlo sin conexión.
  - Las fotos se bajan solas para la miniatura.
- **Ajustes → Datos:** espacio en la nube (de 1 GB) y en el dispositivo, con **Liberar espacio**.
- **Limpieza:**
  - Cerrar sesión borra los archivos del dispositivo.
  - Una **migración nueva** agrega restricciones y una **papelera de Storage**. Corrige que los archivos de tareas borradas desde la app quedaban huérfanos en Storage.

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**211 tests**, 31 archivos, incluida la migración nueva sobre PGlite) y `npm run build`: sin errores.
- `npm run e2e`: **64 de 64** en verde (10 nuevos de adjuntos, con Storage ficticio).
- Capturas de la ventana con archivos, los detalles de la fila y Ajustes → Datos, revisadas a 390px y 1280px, en claro y oscuro.
- PDF en pestaña nueva comprobado con Edge real y la CSP de producción.
- `npm run android:build`: el APK de debug sigue compilando (sin probar en el celular, X84).
- **Sin probar todavía (necesita tu cuenta):** la subida real a Storage, ver los archivos desde otro navegador y la limpieza de Storage.

## Tanda anterior: Bloque 4 — Tests E2E y alertas de vencimiento (2026-10-02)

Plan de la sesión en 5 fases (X90): 4A infraestructura E2E, 4B pruebas pasadas al repo + modo sin conexión, 4C lógica pura de las alertas, 4D pantalla de Alertas y 4E cierre.

- **Tests E2E en el repo** (X93–X94). Detalle en [e2e-tests.md](./e2e-tests.md).
  - `npm run e2e` corre 54 pruebas con Playwright y el Edge de la PC, en mobile (390px) y desktop (1280px).
  - Usa un build propio con variables ficticias, así que no lee tu `.env` ni toca tu proyecto.
  - Incluye todo lo que antes se probaba con scripts temporales, el **modo sin conexión** (spec 15.1) y una pasada por las pantallas en tema claro y oscuro.
  - Desde ahora forma parte del cierre de cada bloque.
- **Ajustes → Alertas de vencimiento** (SET-3, X85 y X91–X92), en la subpantalla `/settings/alerts`.
  - Se configuran: activar, el mismo día / 1, 2 o 3 días / 1 semana antes (siempre al menos uno) y la hora.
  - En web aparece la nota de que los avisos llegan en la app de Android.
  - En Ajustes, la fila muestra un resumen.
  - El cálculo de los avisos (spec 6.6) quedó listo en `src/lib/dueAlerts.ts` para cuando se hagan las notificaciones de Android.
  - Detalle en [phase-06-settings-backup-cleanup.md](./phase-06-settings-backup-cleanup.md#alertas-de-vencimiento-set-3-bloque-4-x85-y-x91x92).
- **Corrección encontrada por los E2E** (X95): en mobile los avisos tapaban el botón "+" mientras duraban. Ahora van por encima.

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**173 tests**, 28 archivos) y `npm run build`: sin errores.
- `npm run e2e`: 54 de 54 en verde con el código final. Una segunda corrida falló en 4 tests porque la PC se suspendió en el medio (verificado en el registro de Windows: de 19:04 a 19:18). Una tercera se cortó por falta de memoria antes de empezar los tests.
- `npm run android:build`: el APK de debug sigue compilando (no se probó en el celular, X84).
- Capturas de Ajustes y Alertas revisadas a 390px y 1280px, en claro y oscuro.
- **Sin probar todavía (necesita tu cuenta):** cambiar las alertas con datos reales y verlas en otro navegador.

## Tanda anterior: Bloque 3 — Fases 6 y 7 (2026-10-02)

Ajustes reorganizados con **retención** (stepper 1–90), **exportar respaldo JSON** (descarga en web, menú de compartir en Android), **limpieza diaria en el servidor** (funciones SQL + Edge Function + pg_cron, secretos en Vault), **atajos de teclado** (`N`, `/`, `Ctrl+K`), **búsqueda flotante** en desktop, **ayuda de atajos**, **clic derecho** y guía de **deploy en Netlify** (corregido después: ahora también sirve arrastrar `dist`, X83). Además: "Deshacer" se puede tocar con una ventana abierta y se quitó un parpadeo de "Esta tarea no existe" al abrir tareas desde Hoy/Buscar. Detalle en [phase-06-settings-backup-cleanup.md](./phase-06-settings-backup-cleanup.md) y [phase-07-pwa.md](./phase-07-pwa.md); decisiones X72–X82.

**Verificación:**
- `npm run lint`, `npm run typecheck`, `npm test` (**151 tests**, 25 archivos, contando el ajuste de Netlify) y `npm run build`: sin errores.
- Funciones SQL de limpieza probadas sobre Postgres real en WASM (PGlite) con la migración inicial completa; Edge Function verificada con `deno check`.
- `npm run android:build`: APK de debug compilado con los plugins nuevos (`@capacitor/filesystem`, `@capacitor/share`).
- Prueba automatizada en Edge (build de producción, sesión ficticia, red bloqueada) de 15 pasos a 1280px y 390px, tema claro y oscuro: atajos, búsqueda flotante, "Deshacer" con la ventana abierta, ayuda, clic derecho, Ajustes y exportación del JSON (contenido validado). Sin errores de consola salvo los esperables sin red.

## Tanda anterior: Fase 5 completa (2026-10-02)

Etiquetas (con administración en Ajustes), vista Hoy / Próximas, "Solo prioritarias", búsqueda global y links. Detalle en [phase-05-tags-today-search.md](./phase-05-tags-today-search.md); decisiones X58–X70.

**Verificación:** `npm run lint`, `npm run typecheck`, `npm test` (120 tests) y `npm run build` sin errores. APK de debug compilado con el plugin nuevo (`@capacitor/browser`). Prueba automatizada en Edge (build de producción, sesión ficticia, toda la red externa bloqueada) de 18 pasos a 390px y 1280px, tema claro y oscuro: etiquetas, links, filtros, Hoy, búsqueda y Ajustes → Etiquetas. Sin errores de consola salvo los esperables sin red.

## Tanda anterior: ajustes tras las primeras pruebas (2026-10-01)

Pedidos del usuario después de probar el login en el navegador (detalle en [phase-04-tasks.md](./phase-04-tasks.md#ajustes-del-2026-10-01-pedido-del-usuario-decisiones-x51x57) y decisiones X51–X57): ventana modal para crear/editar/ver tareas, flecha para desplegar detalles, mensaje en carpeta sin tareas y botón Volver en Ajustes, Hoy y Buscar. Verificado con lint, typecheck, 67 tests, build y prueba automatizada en Edge.

## Verificación de la primera tanda

- `npm run lint`, `npm run typecheck`, `npm test` (57 tests) y `npm run build`: sin errores.
- APK de debug compilado: `android/app/build/outputs/apk/debug/app-debug.apk`.
- Prueba de humo automatizada en navegador (Edge, build de producción, base local real en WASM) con credenciales ficticias: login redirige, sesión guardada abre la app, crear carpetas y subcarpetas, crear varias tareas seguidas con Enter, prioridad arriba, completar, eliminar con "Deshacer", detalle en bottom sheet / drawer / tercera columna, recarga **sin conexión** desde el service worker, tema oscuro, ajustes, cerrar sesión borra la base local. Sin errores de consola ni violaciones de la CSP.
- **No probado todavía (necesita tus credenciales):** login real con código por email, sincronización con PowerSync entre dos dispositivos y la app instalada en el celular.

## Próximo paso recomendado

1. **Desde el 2026-12-10**, con todo estable: correr `docs/shared-db/bloque-9/99-drop-snapshot.sql` en el SQL Editor para borrar la copia del corte.
2. **Gestor de gastos:** se arma en su propio repo, siguiendo `docs/shared-db/kit-nueva-app/README.md` (copiar esa carpeta y `docs/Plan-DB-compartida.md`).
3. **Después:** las mejoras de la sección 16 del spec, cuando quieras.

Después, **usar la app**. Además, cuando puedas:

1. **Respaldo:** exportá un respaldo JSON cada tanto (Ajustes → Datos) y guardalo en Drive. El plan gratuito de Supabase no hace copias.
2. **Keystore:** guardá una copia de `todo-list.jks` fuera de la PC. Sin él no se puede actualizar la app del celular.
3. **Opcional, la limpieza diaria:** probala una vez a mano con la consulta del paso 12.5 de `docs/SETUP.md`. Tiene que responder `200` con `{"ok":true,...}`.
4. **Opcional, los archivos:** mirá en Supabase → Storage que estén tus archivos ([phase-09-files.md](./phase-09-files.md#lo-que-tenés-que-hacer-vos)).
5. **Versiones nuevas:** seguí `docs/SETUP.md` paso 15. Cada cambio se prueba en web (E2E) y, si toca Android, en el celular.
