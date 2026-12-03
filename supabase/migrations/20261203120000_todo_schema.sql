-- =====================================================================
--  ToDo List - El ToDo pasa a su propio schema "todo" (Bloque 9)
--
--  Por qué: la base de este proyecto pasa a ser compartida con otras
--  apps personales (por ejemplo, el Gestor de gastos en "finanzas").
--  Cada app vive en su propio schema y nadie usa "public".
--  Ver docs/Plan-DB-compartida.md.
--
--  Cómo usarla: Supabase -> SQL Editor -> New query -> pegar TODO este
--  archivo -> Run. REQUIERE las cuatro migraciones anteriores. Se ejecuta
--  una sola vez y dentro de una transacción: si algo falla, no cambia nada.
--  Al final se verifica sola (si algo no quedó bien, se deshace todo).
--
--  Qué hace:
--    1. Controles previos (que la base esté como se espera).
--    2. Crea el schema "todo" y renombra "private" a "todo_private".
--    3. Mueve las 8 tablas a "todo". Con cada tabla se mueven sus
--       índices, restricciones, políticas RLS, triggers, permisos y su
--       lugar en la publicación "powersync".
--    4. Mueve las funciones a "todo" y reescribe las que nombran tablas
--       (misma lógica, apuntando a todo.* y todo_private.*).
--    5. Permisos del schema nuevo.
--    6. Renombra el trigger sobre auth.users a todo_on_auth_user_created
--       (solo si Supabase lo permite; si no, queda como está).
--    7. Verificación final.
--
--  Después de correrla: agregar "todo" en Exposed schemas (Data API) y
--  desplegar powersync/sync-config.yaml. Ver docs/SETUP.md.
-- =====================================================================

begin;

-- =====================================================================
-- 1. CONTROLES PREVIOS
-- =====================================================================
do $$
declare
  t text;
  extra text;
begin
  if to_regnamespace('todo') is not null then
    raise exception 'El schema "todo" ya existe: esta migración ya se corrió. No se aplicó ningún cambio.';
  end if;

  foreach t in array array[
    'folders', 'tasks', 'tags', 'task_tags', 'attachments',
    'reminders', 'reminder_times', 'user_settings'
  ]
  loop
    if to_regclass('public.' || t) is null then
      raise exception 'Falta la tabla public.%. No se aplicó ningún cambio.', t;
    end if;
  end loop;

  if to_regprocedure('private.cleanup_plan(timestamptz)') is null
     or to_regprocedure('private.queue_storage_delete()') is null
     or to_regclass('private.storage_trash') is null then
    raise exception 'Faltan las migraciones de limpieza y de adjuntos (20261002120000 y 20261003120000). No se aplicó ningún cambio.';
  end if;

  -- "private" se renombra: no puede tener nada que no sea del ToDo.
  select string_agg(name, ', ') into extra
  from (
    select c.relname::text as name
    from pg_class c
    where c.relnamespace = 'private'::regnamespace
      and c.relkind in ('r', 'v', 'm', 'p', 'f')
      and c.relname <> 'storage_trash'
    union all
    select p.proname::text
    from pg_proc p
    where p.pronamespace = 'private'::regnamespace
      and p.proname not in ('cleanup_plan', 'queue_storage_delete')
  ) others;
  if extra is not null then
    raise exception 'El schema "private" tiene objetos que no son del ToDo (%). No se aplicó ningún cambio.', extra;
  end if;
end;
$$;

-- =====================================================================
-- 2. SCHEMAS
-- =====================================================================
create schema todo;
alter schema private rename to todo_private;

-- =====================================================================
-- 3. TABLAS
-- =====================================================================
alter table public.folders        set schema todo;
alter table public.tasks          set schema todo;
alter table public.tags           set schema todo;
alter table public.task_tags      set schema todo;
alter table public.attachments    set schema todo;
alter table public.reminders      set schema todo;
alter table public.reminder_times set schema todo;
alter table public.user_settings  set schema todo;

-- =====================================================================
-- 4. FUNCIONES
-- Los triggers apuntan a las funciones por su identificador interno, así
-- que siguen funcionando después de moverlas y reescribirlas.
-- "create or replace" conserva los permisos de cada función.
-- =====================================================================
alter function public.set_updated_at() set schema todo;
alter function public.folders_prevent_cycle() set schema todo;
alter function public.handle_new_user() set schema todo;
alter function public.cleanup_storage_paths(timestamptz) set schema todo;
alter function public.cleanup_purge(timestamptz) set schema todo;

-- Evita ciclos: una carpeta no puede ser hija de sí misma ni de sus descendientes
create or replace function todo.folders_prevent_cycle()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.parent_id is null then
    return new;
  end if;
  if new.parent_id = new.id then
    raise exception 'Una carpeta no puede ser su propia carpeta padre'
      using errcode = '23514';
  end if;
  if exists (
    with recursive descendants as (
      select f.id from todo.folders f where f.parent_id = new.id
      union
      select f.id from todo.folders f join descendants d on f.parent_id = d.id
    )
    select 1 from descendants where id = new.parent_id
  ) then
    raise exception 'No se puede mover una carpeta dentro de sus propias subcarpetas'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

-- Crea la fila de configuración por defecto cuando se crea un usuario
create or replace function todo.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into todo.user_settings (owner_id)
  values (new.id)
  on conflict (owner_id) do nothing;
  return new;
end;
$$;

-- Papelera de Storage: anota la ruta de cada archivo cuya fila se borra de verdad
create or replace function todo_private.queue_storage_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- La limpieza diaria ya borró estos archivos antes de borrar las filas.
  if coalesce(current_setting('app.cleanup_running', true), '') = 'on' then
    return null;
  end if;
  insert into todo_private.storage_trash (path)
  values (old.storage_path)
  on conflict (path) do nothing;
  return null;
end;
$$;

-- Plan de limpieza: qué filas se borran directamente en el instante p_now
create or replace function todo_private.cleanup_plan(p_now timestamptz)
returns table (kind text, id uuid)
language sql
stable
set search_path = ''
as $$
  with recursive
    folder_candidates as (
      select f.id
      from todo.folders f
      where f.deleted_at is not null
        and f.deleted_at <= p_now - interval '30 days'
    ),
    folder_subtree (root_id, folder_id) as (
      select c.id, c.id from folder_candidates c
      union
      select s.root_id, f.id
      from todo.folders f
      join folder_subtree s on f.parent_id = s.folder_id
    )
  -- Completadas que superaron la retención (igual que en la app).
  select 'task'::text, t.id
  from todo.tasks t
  join todo.user_settings s on s.owner_id = t.owner_id
  where t.is_done
    and t.done_at is not null
    and t.done_at <= p_now - make_interval(days => s.completed_retention_days)
  union
  -- Eliminadas lógicamente hace 30 días o más.
  select 'task', t.id
  from todo.tasks t
  where t.deleted_at is not null
    and t.deleted_at <= p_now - interval '30 days'
  union all
  select 'attachment', a.id
  from todo.attachments a
  where a.deleted_at is not null
    and a.deleted_at <= p_now - interval '30 days'
  union all
  select 'tag', g.id
  from todo.tags g
  where g.deleted_at is not null
    and g.deleted_at <= p_now - interval '30 days'
  union all
  -- Carpetas sin nada vivo en su subárbol.
  select 'folder', c.id
  from folder_candidates c
  where not exists (
      select 1
      from folder_subtree s
      join todo.folders f on f.id = s.folder_id
      where s.root_id = c.id and f.deleted_at is null
    )
    and not exists (
      select 1
      from folder_subtree s
      join todo.tasks t on t.folder_id = s.folder_id
      where s.root_id = c.id and t.deleted_at is null
    )
  union all
  select 'reminder_time', rt.id
  from todo.reminder_times rt
  where rt.fire_at < p_now - interval '1 day'
  union all
  select 'reminder', r.id
  from todo.reminders r
  where r.created_at < p_now - interval '1 day'
    and not exists (
      select 1
      from todo.reminder_times rt
      where rt.reminder_id = r.id
        and rt.fire_at >= p_now - interval '1 day'
    );
$$;

-- Paso 1 de la limpieza: rutas en Storage de los archivos que se van a purgar
create or replace function todo.cleanup_storage_paths(p_now timestamptz default now())
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  with recursive
    plan as (
      select p.kind, p.id from todo_private.cleanup_plan(least(p_now, now())) p
    ),
    purged_folders (id) as (
      select p.id from plan p where p.kind = 'folder'
      union
      select f.id
      from todo.folders f
      join purged_folders pf on f.parent_id = pf.id
    ),
    purged_tasks (id) as (
      select p.id from plan p where p.kind = 'task'
      union
      select t.id
      from todo.tasks t
      join purged_folders pf on t.folder_id = pf.id
    ),
    paths (path) as (
      select a.storage_path
      from todo.attachments a
      where a.storage_path is not null
        and (
          a.id in (select p.id from plan p where p.kind = 'attachment')
          or a.task_id in (select pt.id from purged_tasks pt)
        )
      union
      -- Archivos de filas ya borradas, salvo que otro adjunto vivo use la misma ruta.
      select st.path
      from todo_private.storage_trash st
      where st.queued_at <= least(p_now, now()) - interval '5 minutes'
        and not exists (
          select 1
          from todo.attachments a
          where a.storage_path = st.path and a.deleted_at is null
        )
    )
  select coalesce(array_agg(distinct p.path order by p.path), '{}'::text[])
  from paths p;
$$;

-- Paso 2 de la limpieza: borra las filas del plan y devuelve las cantidades
create or replace function todo.cleanup_purge(p_now timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := least(p_now, now());
  v_task_ids uuid[];
  v_folder_ids uuid[];
  v_tag_ids uuid[];
  v_attachment_ids uuid[];
  v_reminder_ids uuid[];
  v_reminder_time_ids uuid[];
  v_tasks integer;
  v_folders integer;
  v_tags integer;
  v_attachments integer;
  v_reminders integer;
  v_reminder_times integer;
begin
  -- Los archivos de lo que se borra acá ya se borraron de Storage en el paso 1:
  -- no hace falta anotarlos en la papelera (vale solo para esta transacción).
  perform set_config('app.cleanup_running', 'on', true);

  select
    array_agg(p.id) filter (where p.kind = 'task'),
    array_agg(p.id) filter (where p.kind = 'folder'),
    array_agg(p.id) filter (where p.kind = 'tag'),
    array_agg(p.id) filter (where p.kind = 'attachment'),
    array_agg(p.id) filter (where p.kind = 'reminder'),
    array_agg(p.id) filter (where p.kind = 'reminder_time')
  into v_task_ids, v_folder_ids, v_tag_ids, v_attachment_ids, v_reminder_ids, v_reminder_time_ids
  from todo_private.cleanup_plan(v_now) p;

  delete from todo.reminder_times where id = any (v_reminder_time_ids);
  get diagnostics v_reminder_times = row_count;

  delete from todo.reminders where id = any (v_reminder_ids);
  get diagnostics v_reminders = row_count;

  delete from todo.attachments where id = any (v_attachment_ids);
  get diagnostics v_attachments = row_count;

  delete from todo.tasks where id = any (v_task_ids);
  get diagnostics v_tasks = row_count;

  delete from todo.tags where id = any (v_tag_ids);
  get diagnostics v_tags = row_count;

  delete from todo.folders where id = any (v_folder_ids);
  get diagnostics v_folders = row_count;

  -- Las mismas entradas que devolvió cleanup_storage_paths (mismo corte).
  delete from todo_private.storage_trash where queued_at <= v_now - interval '5 minutes';

  return jsonb_build_object(
    'tasks', v_tasks,
    'folders', v_folders,
    'tags', v_tags,
    'attachments', v_attachments,
    'reminders', v_reminders,
    'reminderTimes', v_reminder_times
  );
end;
$$;

-- Los permisos de las funciones se conservan; se repiten por claridad.
revoke execute on function todo.set_updated_at() from public, anon, authenticated;
revoke execute on function todo.folders_prevent_cycle() from public, anon, authenticated;
revoke execute on function todo.handle_new_user() from public, anon, authenticated;
revoke execute on function todo.cleanup_storage_paths(timestamptz) from public, anon, authenticated;
revoke execute on function todo.cleanup_purge(timestamptz) from public, anon, authenticated;
grant execute on function todo.cleanup_storage_paths(timestamptz) to service_role;
grant execute on function todo.cleanup_purge(timestamptz) to service_role;
revoke execute on function todo_private.cleanup_plan(timestamptz) from public, anon, authenticated;
revoke execute on function todo_private.queue_storage_delete() from public, anon, authenticated;

-- =====================================================================
-- 5. PERMISOS DE LOS SCHEMAS
-- La API de datos llega a "todo" solo con sesión (authenticated) o con
-- la secret key (service_role). El rol anon no tiene ningún acceso.
-- "todo_private" no se expone y nadie de la API puede usarlo.
-- =====================================================================
revoke all on schema todo from public, anon;
grant usage on schema todo to authenticated, service_role, powersync_role;

revoke all on schema todo_private from public, anon, authenticated;

-- PowerSync ya no necesita nada de public.
revoke usage on schema public from powersync_role;

-- Para las tablas que se creen en "todo" de ahora en adelante (como el rol
-- postgres, que es quien corre el SQL Editor): PowerSync puede leerlas.
-- Los permisos de authenticated se siguen dando tabla por tabla, junto con RLS.
-- Las funciones nuevas NO se pueden cerrar acá (Postgres no permite quitar
-- por schema lo que da por defecto a todos): cada función nueva lleva su
-- "revoke execute ... from public, anon, authenticated", como hasta ahora.
alter default privileges for role postgres in schema todo
  grant select on tables to powersync_role;

-- =====================================================================
-- 6. TRIGGER SOBRE auth.users
-- auth.users es compartido por todas las apps: el trigger del ToDo lleva
-- su prefijo para que otra app no lo pise. Renombrarlo requiere ser dueño
-- de auth.users; si Supabase no lo permite, queda con su nombre anterior
-- (sigue funcionando igual) y se avisa.
-- =====================================================================
do $$
begin
  if exists (
    select 1 from pg_trigger
    where tgrelid = 'auth.users'::regclass and tgname = 'on_auth_user_created'
  ) then
    begin
      alter trigger on_auth_user_created on auth.users rename to todo_on_auth_user_created;
    exception when insufficient_privilege then
      raise notice 'El trigger on_auth_user_created no se pudo renombrar (permisos de Supabase). Sigue funcionando con ese nombre.';
    end;
  end if;
end;
$$;

-- =====================================================================
-- 7. VERIFICACIÓN FINAL
-- =====================================================================
do $$
declare
  v_count integer;
  v_names text;
begin
  -- Ninguna tabla ni función del ToDo quedó en public.
  select string_agg(c.relname::text, ', ') into v_names
  from pg_class c
  where c.relnamespace = 'public'::regnamespace
    and c.relname in ('folders', 'tasks', 'tags', 'task_tags', 'attachments',
                      'reminders', 'reminder_times', 'user_settings');
  if v_names is not null then
    raise exception 'Quedaron tablas en public: %', v_names;
  end if;

  select string_agg(p.proname::text, ', ') into v_names
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('set_updated_at', 'folders_prevent_cycle', 'handle_new_user',
                      'cleanup_storage_paths', 'cleanup_purge');
  if v_names is not null then
    raise exception 'Quedaron funciones en public: %', v_names;
  end if;

  -- Las 8 tablas siguen en la publicación de PowerSync, ahora en "todo".
  select count(*) into v_count
  from pg_publication_tables
  where pubname = 'powersync' and schemaname = 'todo';
  if v_count <> 8 then
    raise exception 'La publicación powersync tiene % tablas de todo (se esperaban 8)', v_count;
  end if;

  -- Ninguna función del ToDo nombra todavía public.* o private.*
  select string_agg(n.nspname || '.' || p.proname, ', ') into v_names
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('todo', 'todo_private')
    and p.prosrc ~ '(^|[^a-z_])(public|private)\.';
  if v_names is not null then
    raise exception 'Hay funciones que todavía nombran public.* o private.*: %', v_names;
  end if;

  -- El alta de usuarios sigue creando la configuración del ToDo.
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'auth.users'::regclass
      and tgfoid = 'todo.handle_new_user()'::regprocedure
  ) then
    raise exception 'Falta el trigger de auth.users que llama a todo.handle_new_user()';
  end if;

  -- RLS sigue activo en todas las tablas.
  select string_agg(c.relname::text, ', ') into v_names
  from pg_class c
  where c.relnamespace = 'todo'::regnamespace
    and c.relkind = 'r'
    and not c.relrowsecurity;
  if v_names is not null then
    raise exception 'Hay tablas de todo sin RLS: %', v_names;
  end if;
end;
$$;

commit;
