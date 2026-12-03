# ToDo List — instrucciones para Claude Code

Fuente de verdad: `docs/specs-and-design.md` (especificación) y `design/` (diseño, tokens y pantallas).
Leerlos antes de empezar una fase y consultarlos ante dudas.

## Reglas
- Trabajar por **bloques** acordados con el usuario (fases de la sección 14 del spec, agrupadas; el plan vigente está en `docs/progress/README.md`). Al terminar un bloque: lint + typecheck + tests + build + e2e, resumen, y esperar confirmación.
- **Estado actual:** v1.0.1 en producción (web en Netlify; APK firmado en el celular del usuario, Android 12; X126). Desde el Bloque 9 las tablas viven en el schema `todo` de una base compartida (X134–X142). Cada cambio se prueba en web (E2E) y, si toca Android, en el celular por cable o en el emulador (`docs/SETUP.md` paso 9). El proyecto Android debe seguir compilando (`npm run android:build`).
- **Registro de avance obligatorio:** al terminar cada fase o funcionalidad, actualizar `docs/progress/README.md` (estado y próximo paso recomendado) y el archivo de la fase en `docs/progress/`.
- **Git:** remoto público en GitHub (`origin`, rama `main`). Un commit al cerrar cada bloque (con lint, typecheck, tests, build y e2e en verde y la documentación al día). **Push solo cuando el usuario lo pide**, y antes reescanear los archivos en busca de secretos (repositorio público). No agregar remotos. El autor está configurado solo en este repositorio; no tocar la configuración global de git.
- Offline-first: la UI solo lee/escribe en la base local mediante `src/data` (repositorios y hooks). Nunca importar PowerSync ni Supabase desde `src/features` o `src/ui`.
- Lo específico de plataforma (notificaciones, anclado, archivos, compartir, botón atrás) va SOLO en `src/platform/*` detrás de interfaces.
- Solo el título de la tarea es obligatorio. No agregar campos obligatorios.
- Textos de interfaz en `src/i18n/es.ts` (español rioplatense). Sin textos hardcodeados.
- Colores: solo tokens (`src/styles/tokens.css`, copia literal de `design/tokens.css`) a través de las utilidades de Tailwind (`bg-app`, `bg-panel`, `text-fg`, `text-muted`, `bg-brand`, `text-danger`, `user-*`...). Nunca hex en componentes.
- Código y nombres de archivo en inglés; comentarios (simples, sin emojis), textos y documentación en español.
- Seguridad: todo lo sensible va en `.env` (ignorado por git). Las variables `VITE_*` son públicas: nunca secret keys ni contraseñas (el build se cancela si detecta una). No loguear contenido de tareas, tokens, emails ni códigos OTP (usar `src/lib/logger.ts`).
- Los límites de texto de `src/lib/validation.ts` deben coincidir con los CHECK de la migración SQL.
- Cambios en la base: nueva migración en `supabase/migrations/` (nunca editar una ya aplicada; se aplican a mano en el SQL Editor, nunca `supabase db push`). Si hay tablas nuevas: `todo.<tabla>` con RLS, `grant` explícito a `authenticated` y nada para `anon` (plantilla en `docs/shared-db/kit-nueva-app/table-template.sql`), y actualizar `powersync/sync-config.yaml` (`"todo"."<tabla>"`), `src/data/schema.ts` y la publicación `powersync` (`alter publication powersync add table ...`). Funciones nuevas: `set search_path = ''`, nombres con schema y `revoke execute ... from public, anon, authenticated`.
- Verificar documentación vigente de cada librería/servicio antes de usarla. No inventar APIs.
- Ante ambigüedad real, preguntar. Decisiones nuevas → `docs/DECISIONS.md`.
- Lógica pura en `src/lib/` con tests unitarios.

## Base de datos (Supabase, compartida)
- La base es **compartida** con otras apps personales (por ejemplo, el Gestor de gastos en `finanzas`). Reglas y registro de dueños: `docs/Plan-DB-compartida.md`.
- **Esta app usa SOLO los schemas `todo`** (expuesto en la Data API) **y `todo_private`** (interno). Nada en `public`.
- **Los schemas de otras apps no se leen, no se modifican y no se referencian**, ni siquiera con foreign keys. Tampoco se proponen migraciones que los toquen.
- `auth` es compartido: solo se referencia `auth.users(id)`, nunca se modifica.
- Todo lo global del proyecto lleva el prefijo `todo`: Edge Functions (`todo-cleanup`), tareas de pg_cron (`todo-cleanup-daily`), roles, buckets nuevos y triggers sobre `auth.users`. Lo nuevo se anota en el registro de dueños.
- **Lectura de la base para Claude:** `npm run db:read -- "select ..."`. Usa el rol `todo_claude_reader`, que solo puede leer `todo` (lo hace cumplir Postgres). Si falta `TODO_DB_READONLY_URL` en el `.env`, ver `docs/SETUP.md` paso 17. Para cambiar algo: escribir la migración y que el usuario la corra.
- Ante la duda sobre a qué app pertenece algo en la base, preguntar antes de actuar.

## Comandos
- `npm run dev` — servidor de desarrollo (http://localhost:5173)
- `npm run build` — typecheck + build de producción (PWA incluida)
- `npm run preview` — sirve el build (probar PWA y modo offline)
- `npm run lint` · `npm run typecheck` · `npm test` (incluye las pruebas de las funciones SQL con PGlite)
- `npm run e2e` — tests E2E con Playwright y el Edge instalado (build propio en `dist-e2e/` con variables ficticias, sin `.env`)
- `npm run icons` — regenera íconos de PWA y Android desde `assets/`
- `npm run android:build` — build web + `cap sync` + APK debug (usa un JDK 21)
- `npm run android:open` — abre el proyecto en Android Studio
- `npm run db:read -- "select ..."` — consulta de solo lectura al schema `todo` (rol `todo_claude_reader`)
