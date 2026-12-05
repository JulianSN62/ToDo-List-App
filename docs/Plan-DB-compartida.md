# Base de datos compartida: ToDo, Gestor de gastos y apps futuras

Guía de la base personal compartida. Vale para **todos** los repos que la usan: cada uno guarda una copia del kit de `docs/shared-db/kit-nueva-app/` y sigue estas reglas.

## 1. Qué es

- Un solo proyecto de Supabase (hoy se llama "ToDo List App"; se puede renombrar a "Personal DB" en *Settings → General* sin romper nada: no cambian la URL, las claves ni el ref) es la base de **todas** las apps personales.
- Cada app vive en **su propio schema** y tiene **su propio repositorio**. Los repos siguen siendo independientes.
- Se comparte solo lo que Supabase tiene una vez por proyecto: **auth** (el mismo usuario y el mismo login para todas), Storage, Edge Functions, Vault y pg_cron. Para eso, las reglas de nombres de la sección 4.
- Decisión de origen: **opción B**. Ninguna app usa `public`; el ToDo se movió a `todo` en el Bloque 9 (migración `20261203120000_todo_schema.sql`).
- El proyecto viejo "Gestor de gastos" (us-west-2, vacío) no se usa: ver la sección 9.

### Vocabulario

| Término | Qué es |
|---|---|
| Proyecto | Una base Postgres completa + auth + API + storage. Es **uno** para todas las apps. |
| Schema | "Carpeta" dentro de la base. **Una por app.** |
| Tabla | Vive dentro de un schema. |
| Rol | Usuario de Postgres. Cada app tiene su rol de lectura para Claude. |

## 2. Estructura

```
Proyecto (base personal compartida)
├── auth          usuarios y login: compartido, lo maneja Supabase
├── public        vacío: ninguna app lo usa
├── todo          ToDo List (repo todo-list-app). Expuesto en la Data API.
├── todo_private  ToDo: interno (papelera de Storage, plan de limpieza). NO expuesto.
└── finanzas      Gestor de gastos (su repo). Lo crea ese repo.
```

## 3. Reglas de aislamiento

1. **Cada app solo crea, modifica o lee su schema** (`<app>` y, si necesita algo interno, `<app>_private`). Nunca toca el de otra.
2. **Nada en `public`.** Ni tablas, ni funciones, ni vistas.
3. **`auth` es compartido y de solo lectura.** Las tablas de cada app referencian `auth.users(id)` (con `on delete cascade`) y eso es todo. La única excepción son los triggers sobre `auth.users` (sección 6), que llevan el prefijo de su app.
4. **Sin foreign keys entre apps.** Solo hacia `auth.users`.
5. **RLS activado en todas las tablas**, con políticas `to authenticated` sobre el dueño (`owner_id` o `user_id = (select auth.uid())`). El rol `anon` no tiene acceso a ningún schema de app.
6. **Permisos explícitos, tabla por tabla**, en la misma migración que crea la tabla: `grant ... to authenticated` y `revoke all ... from anon`. Las funciones nuevas llevan `revoke execute ... from public, anon, authenticated` (Postgres no deja cerrarlas por defecto en un solo schema).
7. **Todo lo que es global en el proyecto lleva el prefijo de su app** (sección 4): roles, Edge Functions, tareas de pg_cron, buckets, secretos de Vault, claves de API y triggers sobre `auth.users`. En Supabase, un deploy o un `cron.schedule` con un nombre que ya existe **reemplaza** al anterior sin avisar.
8. **Cada repo solo tiene migraciones de su schema** (sección 7).
9. **Claude Code de cada repo solo puede leer su schema**: lo hace cumplir la base con un rol propio (sección 8). Para escribir, Claude propone el SQL y vos lo corrés en el SQL Editor.
10. Ante la duda sobre a quién pertenece algo: **preguntar antes de actuar**, y anotar la respuesta en el registro (sección 4).

## 4. Registro de dueños de los nombres globales

Al agregar algo global al proyecto, se anota acá (y en la copia de esta guía del otro repo).

| Objeto | Nombre | Dueño | Nota |
|---|---|---|---|
| Schema | `todo`, `todo_private` | ToDo | |
| Schema | `finanzas` (y `finanzas_private` si hace falta) | Gestor de gastos | lo crea su repo |
| Rol | `todo_claude_reader` | ToDo | lectura de `todo` para Claude |
| Rol | `finance_claude_reader` | Gestor de gastos (Fintrack) | lectura de `finance` para Claude (migración `20261204140000_finance_schema.sql`) |
| Rol | `powersync_role` | ToDo | replicación de PowerSync (lee solo `todo`) |
| Publicación | `powersync` | ToDo | ver sección 10 si otra app usa PowerSync |
| Trigger en `auth.users` | `on_auth_user_created` | ToDo | crea `todo.user_settings` (llama a `todo.handle_new_user()`). En el corte del Bloque 9 Supabase **no permitió** renombrarlo a `todo_on_auth_user_created` (el dueño de `auth.users` no es `postgres`), así que sigue con el nombre del tutorial. **Ese nombre y `todo_on_auth_user_created` son del ToDo** |
| Bucket de Storage | `attachments` | ToDo | anterior a esta regla; las apps nuevas usan `<app>-...` |
| Políticas de `storage.objects` | `attachments_owner_*` | ToDo | filtran por `bucket_id = 'attachments'` |
| Edge Function | `todo-cleanup` | ToDo | limpieza diaria |
| Tarea de pg_cron | `todo-cleanup-daily` | ToDo | 06:30 UTC |
| Clave de API (secret) | `cleanup` | ToDo | la usa `todo-cleanup` |
| Secreto de Vault | `cleanup_secret_key` | ToDo | |
| Secreto de Vault | `project_url` | **compartido** | la URL del proyecto: sirve igual para todas las apps. No borrar ni cambiar |
| Extensiones | `pgcrypto`, `pg_cron`, `pg_net` | **compartidas** | no desinstalar. Las tablas de `pg_net` (`net.http_request_queue` y `net._http_response`) las puede leer **cualquier rol** con login, incluidos los lectores de Claude de cada app: las respuestas de los `net.http_post` de todas las apps quedan ahí unas horas. **Ninguna Edge Function llamada con `pg_net` debe devolver datos de usuarios** (la del ToDo devuelve solo cantidades) |
| Schema temporal | `backup_todo_20261203` | ToDo | copia del corte del Bloque 9, cerrada para la API. Se borra con `docs/shared-db/bloque-9/99-drop-snapshot.sql` desde el **2026-12-10** |

## 5. Cómo se suma una app nueva (por ejemplo, el Gestor de gastos)

Todo esto se hace **desde el repo de la app nueva**. Desde el repo del ToDo nunca se crea ni se toca nada de otra app.

1. Copiar al repo nuevo:
   - esta guía (`docs/Plan-DB-compartida.md`);
   - la carpeta `docs/shared-db/kit-nueva-app/`;
   - `scripts/db-read.mjs` y `scripts/db-reader-password.mjs` (lectura de la base para Claude).
2. En el repo nuevo, seguir `kit-nueva-app/README.md`:
   - reemplazar `<app>` por el nombre del schema (por ejemplo, `finanzas`);
   - correr su migración `0001` en el SQL Editor;
   - agregar el schema en **Exposed schemas**;
   - sumar el bloque del `CLAUDE.md`;
   - configurar el rol de lectura.
3. **Auth** (sección 6): agregar las URLs de la app nueva en *Authentication → URL Configuration*, si las necesita.
4. **Cliente:** `createClient(URL, PUBLISHABLE_KEY, { db: { schema: '<app>' } })`. La URL y la publishable key son **las de este proyecto**.
5. Anotar sus objetos globales en el registro (sección 4), en las dos copias de esta guía.

## 6. Auth compartido

- **Un solo usuario** para todas las apps: el mismo email y el mismo login.
- Los **registros públicos están cerrados** (el ToDo los desactivó). Una app nueva no puede crear usuarios desde la interfaz; si alguna vez hiciera falta, se decide para todas.
- **Login:** el ToDo usa un código de 8 números por email (OTP), con la plantilla "Magic Link" y SMTP de Resend. La plantilla y los providers son **del proyecto**: si una app cambia algo, cambia para todas.
  - Una app nueva usa el mismo flujo: `auth.signInWithOtp({ email, options: { shouldCreateUser: false } })` y después `auth.verifyOtp({ email, token, type: 'email' })` con el código de **8** números, que vence a los **10 minutos**.
  - La plantilla del email es genérica ("Ingresá este código en la app"): sirve para todas. **No** ponerle el nombre de una app ni `{{ .ConfirmationURL }}`.
  - Captcha: hoy **apagado** en el proyecto. Si se activa en *Attack Protection*, se activa para **todas** las apps y todas tienen que mandar el token del captcha.
  - Cada app guarda su propia sesión en su dispositivo: iniciar sesión en una no inicia sesión en la otra (es el mismo usuario, con un código cada vez).
- **Site URL y Redirect URLs** (*Authentication → URL Configuration*): solo hacen falta para links (magic link, OAuth, recuperación). El ToDo no los usa. Si una app los necesita, se **agregan** sus URLs y no se borran las de las otras.
- **Triggers sobre `auth.users`**, por ejemplo para crear la configuración inicial de cada usuario:
  - cada app crea el suyo, con el prefijo de la app (`finanzas_on_auth_user_created`), y su función en el schema de la app;
  - el nombre se elige **bien desde el principio**: Supabase deja crear triggers sobre `auth.users`, pero **no** renombrarlos después (le pasó al ToDo en el Bloque 9);
  - **nunca** se reemplaza ni se borra un trigger de otra app;
  - el tutorial de Supabase usa el nombre `on_auth_user_created`: **ese nombre es del ToDo**.
- **Si una app pasa a tener usuarios externos**, conviene separarla en su propio proyecto.

## 7. Migraciones

- **Cada repo tiene sus migraciones en `supabase/migrations/`**, y solo afectan su schema.
- **Se aplican a mano en el SQL Editor**, en orden, y el `.sql` queda en el repo. **No se usa `supabase db push` ni `db pull`**: con dos repos sobre la misma base, el historial remoto de la CLI mezclaría las migraciones de las dos apps.
- **Una migración aplicada no se edita nunca.** Cualquier cambio es una migración nueva.
- Cada migración:
  - corre en una transacción (`begin; ... commit;`);
  - controla al empezar que la base esté como espera;
  - se verifica al final con `raise exception`;
  - usa siempre nombres con schema (`finanzas.movimientos`, nunca `movimientos` solo).
- Las funciones llevan `set search_path = ''` y nombres con schema dentro del cuerpo.

## 8. Claude Code: solo lectura y solo su schema

- Cada repo tiene un rol de Postgres propio, **`<app>_claude_reader`**:
  - lee solo las tablas de su schema;
  - no puede escribir nada;
  - no puede leer `auth`, `storage`, `vault`, `public` ni otras apps;
  - cada transacción es de solo lectura y se corta a los 15 segundos.
  - Lo hace cumplir **Postgres**, no una regla escrita.
- Claude lo usa con `npm run db:read -- "select ..."` (el script `scripts/db-read.mjs`).
  - La conexión está en el `.env` local y nunca en el repo: en el ToDo, `TODO_DB_READONLY_URL`.
  - El script se niega a conectarse con otro rol.
- **No se usa el MCP de Supabase** para estos repos: trabaja a nivel de proyecto y vería todos los schemas.
- **Para cambiar la base**, Claude escribe la migración y vos la corrés en el SQL Editor.
- La contraseña se genera en la PC con `npm run db:reader-password -- <project_ref> <host del pooler>` (`scripts/db-reader-password.mjs`): guarda la URL en el `.env` y muestra solo el `alter role` con el hash SCRAM, que vos corrés en el SQL Editor. Paso a paso en `kit-nueva-app/README.md` (y, en el ToDo, `docs/SETUP.md` paso 17).

## 9. Limpieza del proyecto "Gestor de gastos" viejo

1. Cuando el gestor ya funcione contra este proyecto, pausar o eliminar el proyecto vacío "Gestor de gastos" (us-west-2).
2. Verificar que no quede en Netlify ni en ningún `.env` la URL o la clave de ese proyecto viejo.

## 10. PowerSync con más de una app

- **El ToDo usa:**
  - la instancia de PowerSync del ToDo;
  - la publicación `powersync`, con sus 8 tablas de `todo`;
  - el rol `powersync_role`, que solo lee `todo`.
- **Si otra app también quiere PowerSync:**
  - usa **su propia instancia**;
  - usa su propio rol de replicación (`<app>_powersync_role`), con lectura solo de su schema;
  - en lo posible, su propia publicación.
  - Si su instancia exige el nombre `powersync`, se **agregan** sus tablas a la publicación existente con `alter publication powersync add table <app>.<tabla>`. Nunca se usa `set table` ni `drop`, que sacarían las del ToDo.
  - En ese caso, el registro de la sección 4 pasa a decir "compartida".
- Las consultas de las Sync Streams van con el schema entre comillas: `SELECT * FROM "todo"."tasks" ...`.

## 11. Cosas del panel de Supabase que conviene saber

Aprendidas en el corte del ToDo (Bloque 9, 2026-12-03):

- **Exposed schemas** (*Project Settings → Data API*): es un desplegable. Después de tildar el schema hay que tocar **Save** y esperar a que *Save* y *Cancel* queden grises. Si la API sigue respondiendo `PGRST106` ("Only the following schemas are exposed...") pasados un par de minutos, correr en el SQL Editor:
  ```sql
  notify pgrst, 'reload config';
  notify pgrst, 'reload schema';
  ```
  No cambia nada; solo hace que la API relea su configuración. En el ToDo hizo falta.
- **Comprobar que un schema quedó expuesto y cerrado para `anon`:** un pedido a `/rest/v1/<tabla>` con la publishable key y la cabecera `Accept-Profile: <app>` tiene que responder `42501 permission denied for schema <app>` (expuesto, y `anon` sin acceso). `PGRST106` quiere decir que todavía no está expuesto.
- **"Automatically expose new tables"** (misma pantalla) está **activado**: Supabase da permisos a los roles de la API sobre las tablas nuevas. No abre nada mientras `anon` no tenga `usage` en el schema (el kit se lo quita), pero por eso cada tabla lleva sus permisos explícitos (`revoke all ... from anon` y `grant ... to authenticated`). Se puede desactivar más adelante: las tablas de las apps ya tienen sus permisos explícitos.
- **Triggers sobre `auth.users`:** se pueden crear, pero no renombrar (sección 6).
- **"Unable to reach the server"** en el SQL Editor es un corte del panel. Cada migración corre en una transacción, así que se aplicó entera o no se aplicó nada: se vuelve a correr. Si ya se había aplicado, su control previo lo avisa (por ejemplo, "el schema ya existe") sin cambiar nada.
- **El SQL Editor muestra solo el resultado de la última consulta** que se corre. Por eso las migraciones terminan con un `select` de resumen.
- **Host del session pooler** (para la lectura de Claude): botón **Connect** (arriba) → pestaña **Direct** → **Session pooler**. Es lo que va entre `@` y `:5432`. Es el mismo para todas las apps del proyecto y no es secreto.
