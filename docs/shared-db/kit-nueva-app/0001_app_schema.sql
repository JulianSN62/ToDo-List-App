-- =====================================================================
--  PLANTILLA - Primera migración de una app nueva en la base compartida
--
--  NO se corre desde el repo del ToDo. Se copia al repo de la app nueva
--  como supabase/migrations/<fecha>_<app>_schema.sql, se reemplazan
--  TODAS las apariciones de <app> por el nombre del schema (minúsculas,
--  sin espacios; por ejemplo finanzas) y se corre en el SQL Editor.
--  Ver docs/Plan-DB-compartida.md y kit-nueva-app/README.md.
--
--  Crea:
--    1. El schema <app>, cerrado para anon y para las demás apps.
--    2. La función <app>.set_updated_at() para los triggers de updated_at.
--    3. El rol <app>_claude_reader: Claude Code de ese repo puede LEER
--       solo el schema <app> (sin contraseña; se asigna aparte).
--  No toca nada de otras apps (todo, todo_private, public...).
-- =====================================================================

begin;

do $$
begin
  if to_regnamespace('<app>') is not null then
    raise exception 'El schema "<app>" ya existe: esta migración ya se corrió. No se aplicó ningún cambio.';
  end if;
  if '<app>' !~ '^[a-z][a-z0-9_]*$'
     or '<app>' in ('public', 'auth', 'storage', 'vault', 'extensions', 'realtime',
                    'graphql', 'graphql_public', 'cron', 'net', 'todo', 'todo_private')
     or '<app>' like 'pg\_%' then
    raise exception 'Nombre de schema inválido o reservado: "<app>". No se aplicó ningún cambio.';
  end if;
end;
$$;

-- =====================================================================
-- 1. SCHEMA
-- La API de datos llega solo con sesión (authenticated) o con la secret
-- key (service_role). anon no tiene ningún acceso.
-- Los permisos de authenticated se dan tabla por tabla, junto con RLS
-- (ver table-template.sql).
-- =====================================================================
create schema <app>;
revoke all on schema <app> from public, anon;
grant usage on schema <app> to authenticated, service_role;

alter default privileges for role postgres in schema <app>
  grant all on tables to service_role;
alter default privileges for role postgres in schema <app>
  grant usage, select on sequences to service_role;

-- =====================================================================
-- 2. updated_at automático
-- =====================================================================
create function <app>.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;
revoke execute on function <app>.set_updated_at() from public, anon, authenticated;

-- =====================================================================
-- 3. ROL DE SOLO LECTURA PARA CLAUDE CODE
-- =====================================================================
create role <app>_claude_reader with login bypassrls noinherit nocreatedb nocreaterole connection limit 2;
alter role <app>_claude_reader set default_transaction_read_only = on;
alter role <app>_claude_reader set statement_timeout = '15s';

grant usage on schema <app> to <app>_claude_reader;
alter default privileges for role postgres in schema <app>
  grant select on tables to <app>_claude_reader;

-- Verificación: el rol no puede leer ni usar nada de otros schemas con datos.
do $$
declare
  v_names text;
begin
  select string_agg(n.nspname, ', ') into v_names
  from pg_namespace n
  where n.nspname not in ('<app>', 'pg_catalog', 'information_schema', 'extensions',
                          'graphql', 'graphql_public', 'realtime', 'net', 'cron',
                          'pgbouncer', 'supabase_functions', 'supabase_migrations',
                          'pgsodium', 'pgsodium_masks', 'public')
    and n.nspname not like 'pg\_%'
    and has_schema_privilege('<app>_claude_reader', n.oid, 'usage');
  if v_names is not null then
    raise exception '<app>_claude_reader puede usar otros schemas: %', v_names;
  end if;
end;
$$;

commit;
