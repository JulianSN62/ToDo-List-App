# Kit para sumar una app a la base compartida

Para el repo de una app **nueva** (por ejemplo, el Gestor de gastos con el schema `finanzas`). **Nada de esto se ejecuta desde el repo del ToDo.** Las reglas completas están en `docs/Plan-DB-compartida.md`.

## Qué trae

| Archivo | Para qué |
|---|---|
| `0001_app_schema.sql` | Primera migración: schema, permisos, `set_updated_at` y el rol de lectura de Claude. |
| `table-template.sql` | Plantilla de cada tabla nueva: `owner_id`, RLS, permisos y `updated_at`. |
| `CLAUDE-db-section.md` | Bloque para pegar en el `CLAUDE.md` del repo nuevo. |
| `scripts/db-read.mjs` (del repo del ToDo) | `npm run db:read`: consultas de solo lectura de Claude. |
| `scripts/db-reader-password.mjs` (del repo del ToDo) | `npm run db:reader-password`: contraseña del rol lector, sin que pase por el chat. |

El kit se probó contra una copia en memoria de la base del ToDo: la app nueva y el ToDo no pueden leer ni tocar sus datos entre sí (ver `supabase/tests/sharedDbKit.test.ts` en el repo del ToDo).

En cada paso: **Claude** prepara los archivos y el SQL; **vos** corrés el SQL en el SQL Editor del proyecto compartido y hacés lo de los paneles. Claude nunca escribe en la base.

## Pasos (en el repo nuevo)

1. **Copiar al repo nuevo:**
   - `docs/Plan-DB-compartida.md` y esta carpeta (`docs/shared-db/kit-nueva-app/`);
   - `scripts/db-read.mjs` y `scripts/db-reader-password.mjs`.
   - Comprobar que `.gitignore` tenga `.env` (los repos pueden ser públicos).
2. **Nombre del schema:** minúsculas, sin espacios, por ejemplo `finanzas`. Ya está anotado en el registro de dueños de `Plan-DB-compartida.md`. Si cambia, anotarlo en las dos copias de la guía (la de este repo y la del ToDo).
3. **Primera migración (Claude):** copiar `0001_app_schema.sql` a `supabase/migrations/<AAAAMMDDhhmmss>_<app>_schema.sql` y reemplazar **todas** las apariciones de `<app>`.
   - **Vos:** correrla en el SQL Editor (*New query* → pegar todo → *Run*). Tiene que terminar en **Success**. Si da error, no cambió nada.
4. **Data API (vos):** *Project Settings → Data API → Exposed schemas* → tildar el schema nuevo (sin destildar `public`, `graphql_public` ni `todo`) → **Save**. Esperar a que *Save* y *Cancel* queden grises.
   - **Comprobar (Claude):** `curl "<SUPABASE_URL>/rest/v1/<cualquier_tabla>" -H "apikey: <publishable key>" -H "Accept-Profile: <app>"` tiene que responder `42501 permission denied for schema <app>`. Si responde `PGRST106`, todavía no se aplicó: correr `notify pgrst, 'reload config'; notify pgrst, 'reload schema';` en el SQL Editor y volver a probar (en el ToDo hizo falta).
5. **Lectura para Claude:**
   1. En `scripts/db-read.mjs` **y** en `scripts/db-reader-password.mjs`, cambiar las dos constantes: `READER_ROLE = '<app>_claude_reader'` y `URL_VARIABLE = '<APP>_DB_READONLY_URL'` (por ejemplo, `FINANZAS_DB_READONLY_URL`). Actualizar también los comentarios de arriba de cada archivo.
   2. `package.json`: agregar `"db:read": "node scripts/db-read.mjs"`, `"db:reader-password": "node scripts/db-reader-password.mjs"` y la devDependency `postgres` (`npm install -D postgres`).
   3. `.env.example`: agregar `<APP>_DB_READONLY_URL=` con el formato `postgresql://<app>_claude_reader.<project_ref>:<contraseña>@<host del session pooler>:5432/postgres` (vacío, nunca con valores).
   4. **Vos:** pasale a Claude el **project ref** (las 20 letras de `https://<ref>.supabase.co`) y el **host del session pooler** (*Connect* → pestaña *Direct* → *Session pooler*: lo que va entre `@` y `:5432`). Ninguno es secreto.
   5. **Claude:** `npm run db:reader-password -- <project_ref> <host>`. Guarda la URL en el `.env` y muestra un `alter role <app>_claude_reader with password 'SCRAM-SHA-256$...';`. Es un hash, no la contraseña.
   6. **Vos:** correr ese `alter role` en el SQL Editor (**Success**).
   7. **Claude:** probar `npm run db:read -- "select current_user"` y que la base le niegue lo demás: `select * from todo.tasks`, `select * from auth.users` y `select * from storage.objects` tienen que dar `permission denied`; un `create table <app>.x (id int)` tiene que dar `read-only transaction`.
   - Si `db:read` responde `unsupported or invalid secret format`, falta el `alter role` del punto 6.
   - Puede leer las 2 tablas de `net` (`pg_net`), que Supabase deja leer a todos. Es esperable; ver la nota de `pg_net` en el registro de dueños.
6. **`CLAUDE.md` (Claude):** pegar `CLAUDE-db-section.md` con `<app>` reemplazado.
7. **Cliente (Claude):** `createClient(URL, PUBLISHABLE_KEY, { db: { schema: '<app>' } })`.
   - La URL y la publishable key son las del proyecto compartido (las mismas que usa el ToDo; las pasás vos, son públicas).
   - Login: el mismo usuario y el mismo flujo de código por email que el ToDo (sección 6 de la guía).
8. **Tablas:** cada una en una migración nueva, a partir de `table-template.sql` (Claude la escribe, vos la corrés). Varias tablas pueden ir en la misma migración, cada una con su bloque completo.
9. **Si hace falta algo global**, siempre con el prefijo `<app>`, y anotarlo en el registro de dueños (en las dos copias de la guía):
   - una Edge Function o una tarea de pg_cron (`<app>-...`);
   - un bucket, por ejemplo `<app>-comprobantes`, con políticas de `storage.objects` que filtren por su `bucket_id`;
   - un trigger sobre `auth.users`, por ejemplo `<app>_on_auth_user_created`, con el nombre definitivo desde el principio (Supabase no deja renombrarlo después);
   - PowerSync: instancia propia y rol de replicación propio (sección 10 de la guía).
