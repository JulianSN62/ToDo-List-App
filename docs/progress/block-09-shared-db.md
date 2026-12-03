# Bloque 9 — Base compartida: el ToDo pasa al schema `todo`

**Estado:** ✅ Hecho (2026-12-03). 9A, 9B y 9C completas: el ToDo vive en el schema `todo`, la web y el APK 1.0.1 están en producción y la sincronización funciona. **Pendiente:** borrar la copia del corte desde el **2026-12-10** (paso 11). Decisiones X134–X142.

## Por qué
La base de Supabase del ToDo pasa a ser la base personal de varias apps (primero el Gestor de gastos). Elegiste la **opción B** de `docs/Plan-DB-compartida.md`: cada app en su schema y nada en `public`. Así un cambio en una app no puede afectar los datos ni la estructura de otra. Además, Claude Code de cada repo solo puede **leer su schema**, y eso lo garantiza la base.

## Fases
- **9A — Código y migraciones (✅ hecha).** Todo local, verificado en PGlite y en la app.
- **9B — Corte en vivo (✅ hecho).** Primero se actualizaron las apps y después se movió la base. Pasos y resultado abajo.
- **9C — Cierre (✅ hecho).** Documentación con lo que pasó en el corte y commit.

## Qué se hizo en 9A

### Base de datos (`supabase/migrations/`)
- **`20261203120000_todo_schema.sql`.** Corre en una transacción.
  - Antes de empezar controla que la base esté como se espera.
  - Mueve las 8 tablas y las 5 funciones a `todo`, y renombra `private` a `todo_private`. Con cada tabla se mueven solos sus índices, restricciones, RLS, triggers, permisos y su lugar en la publicación `powersync`.
  - Reescribe con la misma lógica las funciones que nombraban `public.` o `private.`.
  - Permisos de `todo`: nada para `anon`. `powersync_role` deja de tener su permiso en `public`.
  - Renombra el trigger de `auth.users` a `todo_on_auth_user_created`, solo si Supabase lo permite. **En el corte no lo permitió:** sigue como `on_auth_user_created` (X142).
  - Al final se verifica sola, y si algo no quedó bien se deshace todo. Comprueba:
    - que no quedó nada en `public`;
    - que la publicación tiene las 8 tablas de `todo`;
    - que ninguna función nombra `public.`;
    - el trigger y RLS.
- **`20261203120100_todo_claude_reader.sql`.** Crea el rol `todo_claude_reader` (solo lectura de `todo`) y verifica que no pueda leer nada más.
- **`20261203120200_todo_cleanup_job.sql`.** La tarea diaria pasa a `todo-cleanup-daily` y llama a la función `todo-cleanup`.
- **Reversa** en `docs/shared-db/rollback-todo-schema.sql`. Probada: deja la base idéntica a antes.
- **SQL del corte** en `docs/shared-db/bloque-9/`:
  - `01-snapshot.sql`: copia de seguridad dentro de la base;
  - `02-check-counts.sql`: control de filas;
  - `99-drop-snapshot.sql`: borra la copia.

### App y servidor
- **Cliente** (`src/data/supabaseClient.ts`): `db: { schema: 'todo' }`.
- **Conector:** una tabla o un schema "no encontrados" ya no descartan cambios, se reintentan (`src/lib/syncErrors.ts`, X139).
- **Sync Streams** (`powersync/sync-config.yaml`): `"todo"."<tabla>"`. En el dispositivo las tablas no cambian.
- **Edge Function** `supabase/functions/todo-cleanup` (antes `cleanup`), con `admin.schema('todo').rpc(...)`.
- **`npm run db:read`** (`scripts/db-read.mjs`): lectura de la base para Claude con `todo_claude_reader`.
- Versión **1.0.1**.

### Documentación
- `docs/Plan-DB-compartida.md` reescrito como la guía de la base compartida:
  - reglas de aislamiento;
  - **registro de dueños** de los nombres globales;
  - migraciones, auth compartido y PowerSync con varias apps.
- `docs/shared-db/kit-nueva-app/`: el kit para el repo del gestor (migración inicial, plantilla de tabla y bloque del `CLAUDE.md`). **No se ejecuta acá.**
- `CLAUDE.md` tiene una sección "Base de datos" nueva.
- `docs/SETUP.md`:
  - Exposed schemas con `todo`;
  - consultas de RLS sobre `todo`;
  - `todo-cleanup`;
  - lista de migraciones;
  - paso 17, "Lectura de la base para Claude Code".
- La spec (§5) tiene una nota sobre el cambio. Decisiones X134–X141.

### Verificación de 9A
- Tests SQL en PGlite: 6 archivos, 47 tests. Los existentes ahora corren sobre el **estado final** (tablas en `todo`). Archivos nuevos:
  - `todoSchemaSql.test.ts`:
    - estructura, publicación y trigger;
    - RLS de la app;
    - `anon` sin acceso a `todo`;
    - PowerSync y el rol lector (lee `todo`; no escribe ni lee `auth`, `storage` ni `todo_private`);
    - privilegios por defecto;
    - la migración no corre dos veces;
    - la **reversa** deja la base idéntica;
    - los SQL del corte funcionan.
  - `sharedDbKit.test.ts`: con el kit aplicado a una app de prueba, el ToDo queda **sin un solo cambio** y ninguna de las dos apps (ni su lector de Claude, ni PowerSync, ni `anon`) puede leer al otro.
- `npm run lint` y `npm run typecheck`: sin errores.
- `npm test`: 42 archivos, **297 tests** en verde.
- `npm run build`: OK. El bundle usa el schema `todo`.
- `npm run e2e`: **96 de 96** en verde.
- `npm run android:build`: APK de debug 1.0.1 (código 10001) compilado.
- El generador del hash SCRAM-SHA-256 para la contraseña del rol lector (paso 9 del corte) da exactamente el mismo resultado que Postgres. Así la contraseña nunca pasa por el chat.

## 9B — Pasos del corte (una sola sesión)

Hace falta: la PC, el celular conectado por cable y unos 30 minutos. Vos corrés el SQL y hacés lo de los paneles; Claude publica, despliega e instala.

1. **Respaldo (vos):**
   - **Ajustes → Datos → Exportar respaldo (JSON)** en la PC;
   - correr `docs/shared-db/bloque-9/01-snapshot.sql` en el SQL Editor y guardar la captura de la cantidad de filas.
2. **Todo sincronizado (vos):** en el celular y en la PC, que no quede nada "pendiente".
3. **Apps 1.0.1 (Claude):**
   - web a Netlify con la CLI (la primera vez pide iniciar sesión y elegir el sitio);
   - APK firmado instalado por cable.
   - Desde acá, los cambios nuevos quedan **esperando en la cola** hasta el paso 5. No se pierden.
4. **Migración (vos):** `supabase/migrations/20261203120000_todo_schema.sql` en el SQL Editor. Tiene que terminar en "Success". Si da error, no cambió nada: avisale a Claude.
5. **Data API (vos):** *Project Settings → Data API → Exposed schemas*: **agregar `todo`** y guardar.
6. **PowerSync (vos):** dashboard → la instancia → *Sync Streams* → pegar `powersync/sync-config.yaml` → **Validate** → **Deploy**.
7. **Control (vos):** `docs/shared-db/bloque-9/02-check-counts.sql`. La columna `ok` tiene que dar `true` en las 8 filas.
8. **Limpieza diaria:**
   - Claude despliega `todo-cleanup`;
   - vos corrés `supabase/migrations/20261203120200_todo_cleanup_job.sql` y la consulta 12.5 de `SETUP.md`, que tiene que dar `200 {"ok":true}`;
   - Claude borra la función vieja `cleanup`.
9. **Lectura para Claude:**
   - vos corrés `supabase/migrations/20261203120100_todo_claude_reader.sql`;
   - Claude te pasa el `alter role ... password 'SCRAM-SHA-256$...'` (solo el hash) y vos lo corrés;
   - le pasás el host del *session pooler* (*Connect → Session pooler*);
   - Claude prueba `npm run db:read`.
10. **Prueba completa:**
    - crear, editar y completar una tarea en el celular y verla en la PC, y al revés;
    - adjuntar un archivo;
    - Claude lee `todo` y comprueba que se le niega `auth.users` y `storage.objects`.
11. **Una semana después:** `docs/shared-db/bloque-9/99-drop-snapshot.sql`.

## Cómo salió el corte (2026-12-03)

Todo en una sesión, sin pérdida de datos (X142).

1. **Respaldo:** JSON exportado. Snapshot: 13 carpetas, 62 tareas, 0 etiquetas, 4 adjuntos, 0 recordatorios y 1 fila de ajustes. La primera vez el SQL Editor dio "Unable to reach the server" (corte del panel); al repetirlo funcionó.
2. **Sincronizado:** confirmado.
3. **Apps 1.0.1:**
   - web publicada con la CLI de Netlify en el sitio de siempre. El login abierto solo venció; se hizo con `netlify login --request` y un enlace;
   - APK firmado 1.0.1 (código 10001) instalado por cable encima del 1.0.0. Al principio `adb` lo veía "offline" y hubo que volver a autorizar la depuración USB en el celular.
4. **Migración:** Success. El trigger quedó como `on_auth_user_created`.
5. **Exposed schemas:** `todo` quedó guardado en el panel, pero la API siguió con `PGRST106` más de 3 minutos. Se resolvió con `notify pgrst, 'reload config'; notify pgrst, 'reload schema';`. Después, `todo` respondió `42501` a `anon`, como corresponde.
6. **PowerSync:** Sync Streams desplegadas.
7. **Control:** `ok = true` en las 8 tablas, con las mismas cantidades.
8. **Limpieza diaria:** `todo-cleanup` desplegada y `todo-cleanup-daily` programada (`cleanup-daily` ya no existe). La prueba manual dio `200 {"ok":true,...}`. La función vieja `cleanup` está borrada.
9. **Lectura para Claude:** `npm run db:read` lee `todo` (62 tareas, 13 carpetas).
   - Recibe `permission denied` en `auth`, `storage`, `vault`, `todo_private`, `cron` y en la copia.
   - Recibe `read-only transaction` al intentar `update` o `create table`.
   - Puede leer las 2 tablas de `net` (`pg_net`). Se acepta y queda la regla en el registro de dueños (X142).
10. **Prueba completa:** confirmada por el usuario. Tareas creadas, editadas y completadas en el celular y en la PC, en las dos direcciones, y adjuntos.
11. **Pendiente:** `99-drop-snapshot.sql` desde el 2026-12-10.

**Si algo grave falla después del paso 4:** `docs/shared-db/rollback-todo-schema.sql`. Después se vuelve a publicar la 1.0.0, se restaura la sync-config anterior y se quita `todo` de Exposed schemas.

## Después del cierre: paquete para el Gestor de gastos (2026-12-03)

- **`scripts/db-reader-password.mjs`** (`npm run db:reader-password -- <ref> <host>`) genera la contraseña del rol lector.
  - Guarda la URL en el `.env` y muestra solo el `alter role` con el hash SCRAM.
  - Antes controla que git ignore el `.env`.
  - Test: `supabase/tests/readerPassword.test.ts`. El hash coincide con el de Postgres (PGlite).
- **Guía** (`docs/Plan-DB-compartida.md`):
  - el login visto desde una app nueva;
  - el nombre del trigger, que se elige desde el principio;
  - sección 11, "Cosas del panel de Supabase", con lo aprendido en el corte.
- **Kit** (`kit-nueva-app/README.md`): reescrito como paso a paso completo, con qué hace Claude y qué hace el usuario en cada paso.
- **Carpeta en el escritorio del usuario**, "Gestor de gastos - base compartida", fuera del repo:
  - `LEEME-PRIMERO.md`: la explicación y el paso a paso para el usuario;
  - `datos-del-proyecto.txt`: los valores públicos que va a pedir Claude;
  - `copiar-al-proyecto/`: guía, kit y scripts, para pegar en el repo del gestor.
- `npm test`: 300 tests (43 archivos). Lint y typecheck sin errores.
