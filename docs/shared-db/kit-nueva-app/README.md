# Kit para sumar una app a la base compartida

Para el repo de una app **nueva** (por ejemplo, el Gestor de gastos con el schema `finanzas`). **Nada de esto se ejecuta desde el repo del ToDo.** Las reglas completas están en `docs/Plan-DB-compartida.md`.

## Qué trae

| Archivo | Para qué |
|---|---|
| `0001_app_schema.sql` | Primera migración: schema, permisos, `set_updated_at` y el rol de lectura de Claude. |
| `table-template.sql` | Plantilla de cada tabla nueva: `owner_id`, RLS, permisos y `updated_at`. |
| `CLAUDE-db-section.md` | Bloque para pegar en el `CLAUDE.md` del repo nuevo. |

El kit se probó contra una copia en memoria de la base del ToDo: la app nueva y el ToDo no pueden leer ni tocar sus datos entre sí (ver `supabase/tests/sharedDbKit.test.ts` en el repo del ToDo).

## Pasos (en el repo nuevo)

1. **Copiar al repo nuevo:**
   - `docs/Plan-DB-compartida.md` y esta carpeta;
   - `scripts/db-read.mjs` del repo del ToDo.
2. **Elegir el nombre del schema:** minúsculas, sin espacios, por ejemplo `finanzas`. Anotarlo en el registro de dueños de `Plan-DB-compartida.md` (en las dos copias).
3. **Primera migración:** copiar `0001_app_schema.sql` a `supabase/migrations/<fecha>_<app>_schema.sql` y reemplazar todas las apariciones de `<app>`. Correrla en el SQL Editor del proyecto compartido.
4. **Data API:** en *Project Settings → Data API → Exposed schemas*, **agregar** el schema nuevo, sin quitar `todo`, y tocar **Save**. Si la API sigue diciendo que el schema no está expuesto (`PGRST106`), correr `notify pgrst, 'reload config';` en el SQL Editor (en el ToDo hizo falta).
5. **Cliente:** `createClient(URL, PUBLISHABLE_KEY, { db: { schema: '<app>' } })`.
   - La URL y la publishable key son las del proyecto compartido (las mismas que usa el ToDo).
   - El login es el mismo usuario.
6. **Tablas:** cada una en una migración nueva, a partir de `table-template.sql`.
7. **Lectura para Claude:**
   - En `scripts/db-read.mjs`, cambiar `READER_ROLE` a `<app>_claude_reader` y `URL_VARIABLE` a, por ejemplo, `FINANZAS_DB_READONLY_URL`.
   - Agregar `"db:read": "node scripts/db-read.mjs"` y `postgres` (devDependency) al `package.json`.
   - Contraseña: igual que en el ToDo (`docs/SETUP.md`, paso 17), con un hash SCRAM generado en la PC y la URL del session pooler con el usuario `<app>_claude_reader.<ref>`. El host del pooler es el mismo que usa el ToDo (*Connect → Direct → Session pooler*).
   - Si se revisa en qué tablas puede leer el rol, además de `<app>` aparece `net` (2 tablas de `pg_net`, que Supabase deja leer a todos). Es esperable; ver la nota de `pg_net` en el registro de dueños.
8. **`CLAUDE.md`:** pegar `CLAUDE-db-section.md`, con `<app>` reemplazado.
9. **Si hace falta algo global**, siempre con el prefijo `<app>`, y anotarlo en el registro:
   - una Edge Function o una tarea de pg_cron;
   - un bucket, por ejemplo `<app>-comprobantes`, con políticas de `storage.objects` que filtren por su `bucket_id`;
   - un trigger sobre `auth.users`, por ejemplo `<app>_on_auth_user_created`.
