-- =====================================================================
--  ToDo List - Rol de solo lectura para Claude Code (Bloque 9)
--
--  Cómo usarla: Supabase -> SQL Editor -> New query -> pegar TODO este
--  archivo -> Run, DESPUÉS de 20261203120000_todo_schema.sql.
--
--  Crea el rol todo_claude_reader: Claude Code (desde este repositorio)
--  lo usa para LEER el schema "todo" y nada más. Lo hace cumplir la base:
--    - solo tiene permiso de lectura sobre las tablas de "todo";
--    - no puede leer todo_private, auth, storage, vault, public ni el
--      schema de ninguna otra app;
--    - cada transacción es de solo lectura y corta a los 15 segundos.
--  Lee todas las filas de "todo" sin pasar por RLS (bypassrls), igual que
--  powersync_role: las políticas son para los usuarios de la app.
--
--  El rol se crea SIN contraseña (no puede entrar hasta tenerla). La
--  contraseña se asigna aparte, en el SQL Editor, con un hash SCRAM
--  generado en la PC: la contraseña en sí solo queda en el .env local
--  (TODO_DB_READONLY_URL) y nunca en el repositorio. Ver docs/SETUP.md.
--
--  Al final muestra en qué schemas puede leer el rol: solo "todo".
-- =====================================================================

begin;

do $$
begin
  if to_regnamespace('todo') is null then
    raise exception 'Falta correr antes supabase/migrations/20261203120000_todo_schema.sql. No se aplicó ningún cambio.';
  end if;
  if not exists (select 1 from pg_roles where rolname = 'todo_claude_reader') then
    create role todo_claude_reader with login bypassrls noinherit nocreatedb nocreaterole connection limit 2;
  end if;
end;
$$;

alter role todo_claude_reader set default_transaction_read_only = on;
alter role todo_claude_reader set statement_timeout = '15s';

grant usage on schema todo to todo_claude_reader;
grant select on all tables in schema todo to todo_claude_reader;
alter default privileges for role postgres in schema todo
  grant select on tables to todo_claude_reader;

-- Verificación: puede leer "todo" y no puede leer lo demás.
do $$
declare
  v_names text;
begin
  if not has_table_privilege('todo_claude_reader', 'todo.tasks', 'select') then
    raise exception 'todo_claude_reader no puede leer todo.tasks';
  end if;
  if has_table_privilege('todo_claude_reader', 'todo.tasks', 'insert, update, delete, truncate') then
    raise exception 'todo_claude_reader puede escribir en todo.tasks';
  end if;
  if has_schema_privilege('todo_claude_reader', 'todo', 'create') then
    raise exception 'todo_claude_reader puede crear objetos en todo';
  end if;
  if has_schema_privilege('todo_claude_reader', 'todo_private', 'usage') then
    raise exception 'todo_claude_reader puede usar todo_private';
  end if;
  if has_table_privilege('todo_claude_reader', 'auth.users', 'select') then
    raise exception 'todo_claude_reader puede leer auth.users';
  end if;
  if has_table_privilege('todo_claude_reader', 'storage.objects', 'select') then
    raise exception 'todo_claude_reader puede leer storage.objects';
  end if;
  if to_regclass('vault.decrypted_secrets') is not null
     and has_table_privilege('todo_claude_reader', 'vault.decrypted_secrets', 'select') then
    raise exception 'todo_claude_reader puede leer vault.decrypted_secrets';
  end if;

  -- Ninguna tabla de otro schema con datos (public, otras apps...). Se
  -- excluyen los schemas de sistema de Postgres y de Supabase.
  select string_agg(n.nspname || '.' || c.relname, ', ') into v_names
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where c.relkind in ('r', 'v', 'm', 'p', 'f')
    and n.nspname not in ('todo', 'pg_catalog', 'information_schema', 'extensions',
                          'graphql', 'graphql_public', 'realtime', 'net', 'cron',
                          'pgbouncer', 'supabase_functions', 'supabase_migrations',
                          'pgsodium', 'pgsodium_masks')
    and n.nspname not like 'pg\_%'
    and has_schema_privilege('todo_claude_reader', n.oid, 'usage')
    and has_table_privilege('todo_claude_reader', c.oid, 'select');
  if v_names is not null then
    raise exception 'todo_claude_reader puede leer tablas fuera de todo: %', v_names;
  end if;
end;
$$;

commit;

-- Resumen: schemas donde todo_claude_reader puede leer alguna tabla.
-- Esperado: solo "todo" (y, si aparece, algún schema interno de
-- Supabase con vistas públicas de sistema, sin datos de las apps).
select n.nspname as schema, count(*) as tablas_legibles
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where c.relkind in ('r', 'v', 'm', 'p', 'f')
  and n.nspname not in ('pg_catalog', 'information_schema')
  and has_schema_privilege('todo_claude_reader', n.oid, 'usage')
  and has_table_privilege('todo_claude_reader', c.oid, 'select')
group by n.nspname
order by n.nspname;
