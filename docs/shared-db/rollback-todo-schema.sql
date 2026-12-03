-- =====================================================================
--  REVERSA de 20261203120000_todo_schema.sql (+ rol lector y cron)
--
--  NO es una migración: es la red de seguridad del Bloque 9. Solo se usa
--  si, después de mover el ToDo al schema "todo", algo grave falla y hay
--  que volver al estado anterior (todo en public). Después de correrla:
--    - volver a publicar la web 1.0.0 y reinstalar el APK 1.0.0;
--    - volver a desplegar en PowerSync la sync-config anterior (sin "todo".);
--    - quitar "todo" de Exposed schemas;
--    - volver a desplegar la Edge Function "cleanup" (versión 1.0.0).
--
--  Cómo usarla: Supabase -> SQL Editor -> pegar TODO -> Run. Corre en una
--  transacción: si algo falla, no cambia nada. La parte de pg_cron va
--  aparte, al final (solo si ya se había corrido 20261203120200).
-- =====================================================================

begin;

do $$
begin
  if to_regnamespace('todo') is null then
    raise exception 'No existe el schema "todo": no hay nada que revertir.';
  end if;
  if exists (select 1 from pg_class where relnamespace = 'todo'::regnamespace and relkind = 'r'
             and relname not in ('folders', 'tasks', 'tags', 'task_tags', 'attachments',
                                 'reminders', 'reminder_times', 'user_settings')) then
    raise exception 'El schema "todo" tiene tablas nuevas: revisar a mano antes de revertir.';
  end if;
end;
$$;

-- Rol de lectura de Claude (si se creó).
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'todo_claude_reader') then
    alter default privileges for role postgres in schema todo
      revoke select on tables from todo_claude_reader;
    revoke all on all tables in schema todo from todo_claude_reader;
    revoke all on schema todo from todo_claude_reader;
    drop role todo_claude_reader;
  end if;
end;
$$;

alter default privileges for role postgres in schema todo
  revoke select on tables from powersync_role;

-- Tablas y funciones de vuelta a public; todo_private vuelve a llamarse private.
alter table todo.folders        set schema public;
alter table todo.tasks          set schema public;
alter table todo.tags           set schema public;
alter table todo.task_tags      set schema public;
alter table todo.attachments    set schema public;
alter table todo.reminders      set schema public;
alter table todo.reminder_times set schema public;
alter table todo.user_settings  set schema public;

alter function todo.set_updated_at() set schema public;
alter function todo.folders_prevent_cycle() set schema public;
alter function todo.handle_new_user() set schema public;
alter function todo.cleanup_storage_paths(timestamptz) set schema public;
alter function todo.cleanup_purge(timestamptz) set schema public;

alter schema todo_private rename to private;

-- Cuerpos originales (apuntan otra vez a public.* y private.*).
-- Evita ciclos: una carpeta no puede ser hija de sí misma ni de sus descendientes
create or replace function public.folders_prevent_cycle()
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
      select f.id from public.folders f where f.parent_id = new.id
      union
      select f.id from public.folders f join descendants d on f.parent_id = d.id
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
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_settings (owner_id)
  values (new.id)
  on conflict (owner_id) do nothing;
  return new;
end;
$$;

-- Papelera de Storage: anota la ruta de cada archivo cuya fila se borra de verdad
create or replace function private.queue_storage_delete()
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
  insert into private.storage_trash (path)
  values (old.storage_path)
  on conflict (path) do nothing;
  return null;
end;
$$;

-- Plan de limpieza: qué filas se borran directamente en el instante p_now
create or replace function private.cleanup_plan(p_now timestamptz)
returns table (kind text, id uuid)
language sql
stable
set search_path = ''
as $$
  with recursive
    folder_candidates as (
      select f.id
      from public.folders f
      where f.deleted_at is not null
        and f.deleted_at <= p_now - interval '30 days'
    ),
    folder_subtree (root_id, folder_id) as (
      select c.id, c.id from folder_candidates c
      union
      select s.root_id, f.id
      from public.folders f
      join folder_subtree s on f.parent_id = s.folder_id
    )
  -- Completadas que superaron la retención (igual que en la app).
  select 'task'::text, t.id
  from public.tasks t
  join public.user_settings s on s.owner_id = t.owner_id
  where t.is_done
    and t.done_at is not null
    and t.done_at <= p_now - make_interval(days => s.completed_retention_days)
  union
  -- Eliminadas lógicamente hace 30 días o más.
  select 'task', t.id
  from public.tasks t
  where t.deleted_at is not null
    and t.deleted_at <= p_now - interval '30 days'
  union all
  select 'attachment', a.id
  from public.attachments a
  where a.deleted_at is not null
    and a.deleted_at <= p_now - interval '30 days'
  union all
  select 'tag', g.id
  from public.tags g
  where g.deleted_at is not null
    and g.deleted_at <= p_now - interval '30 days'
  union all
  -- Carpetas sin nada vivo en su subárbol.
  select 'folder', c.id
  from folder_candidates c
  where not exists (
      select 1
      from folder_subtree s
      join public.folders f on f.id = s.folder_id
      where s.root_id = c.id and f.deleted_at is null
    )
    and not exists (
      select 1
      from folder_subtree s
      join public.tasks t on t.folder_id = s.folder_id
      where s.root_id = c.id and t.deleted_at is null
    )
  union all
  select 'reminder_time', rt.id
  from public.reminder_times rt
  where rt.fire_at < p_now - interval '1 day'
  union all
  select 'reminder', r.id
  from public.reminders r
  where r.created_at < p_now - interval '1 day'
    and not exists (
      select 1
      from public.reminder_times rt
      where rt.reminder_id = r.id
        and rt.fire_at >= p_now - interval '1 day'
    );
$$;

-- Paso 1 de la limpieza: rutas en Storage de los archivos que se van a purgar
create or replace function public.cleanup_storage_paths(p_now timestamptz default now())
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  with recursive
    plan as (
      select p.kind, p.id from private.cleanup_plan(least(p_now, now())) p
    ),
    purged_folders (id) as (
      select p.id from plan p where p.kind = 'folder'
      union
      select f.id
      from public.folders f
      join purged_folders pf on f.parent_id = pf.id
    ),
    purged_tasks (id) as (
      select p.id from plan p where p.kind = 'task'
      union
      select t.id
      from public.tasks t
      join purged_folders pf on t.folder_id = pf.id
    ),
    paths (path) as (
      select a.storage_path
      from public.attachments a
      where a.storage_path is not null
        and (
          a.id in (select p.id from plan p where p.kind = 'attachment')
          or a.task_id in (select pt.id from purged_tasks pt)
        )
      union
      -- Archivos de filas ya borradas, salvo que otro adjunto vivo use la misma ruta.
      select st.path
      from private.storage_trash st
      where st.queued_at <= least(p_now, now()) - interval '5 minutes'
        and not exists (
          select 1
          from public.attachments a
          where a.storage_path = st.path and a.deleted_at is null
        )
    )
  select coalesce(array_agg(distinct p.path order by p.path), '{}'::text[])
  from paths p;
$$;

-- Paso 2 de la limpieza: borra las filas del plan y devuelve las cantidades
create or replace function public.cleanup_purge(p_now timestamptz default now())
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
  from private.cleanup_plan(v_now) p;

  delete from public.reminder_times where id = any (v_reminder_time_ids);
  get diagnostics v_reminder_times = row_count;

  delete from public.reminders where id = any (v_reminder_ids);
  get diagnostics v_reminders = row_count;

  delete from public.attachments where id = any (v_attachment_ids);
  get diagnostics v_attachments = row_count;

  delete from public.tasks where id = any (v_task_ids);
  get diagnostics v_tasks = row_count;

  delete from public.tags where id = any (v_tag_ids);
  get diagnostics v_tags = row_count;

  delete from public.folders where id = any (v_folder_ids);
  get diagnostics v_folders = row_count;

  -- Las mismas entradas que devolvió cleanup_storage_paths (mismo corte).
  delete from private.storage_trash where queued_at <= v_now - interval '5 minutes';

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

grant usage on schema public to powersync_role;

-- Trigger de auth.users con su nombre original (si se había renombrado).
do $$
begin
  if exists (select 1 from pg_trigger
             where tgrelid = 'auth.users'::regclass and tgname = 'todo_on_auth_user_created') then
    alter trigger todo_on_auth_user_created on auth.users rename to on_auth_user_created;
  end if;
end;
$$;

drop schema todo;

-- Verificación.
do $$
begin
  if (select count(*) from pg_publication_tables
      where pubname = 'powersync' and schemaname = 'public') <> 8 then
    raise exception 'La publicación powersync no quedó con las 8 tablas de public';
  end if;
end;
$$;

commit;

-- ---------------------------------------------------------------------
-- SOLO si ya se había corrido 20261203120200_todo_cleanup_job.sql:
-- descomentar y correr aparte para volver a la tarea "cleanup-daily".
-- ---------------------------------------------------------------------
-- select cron.unschedule(jobid) from cron.job where jobname = 'todo-cleanup-daily';
-- select cron.schedule(
--   'cleanup-daily',
--   '30 6 * * *',
--   $job$
--   select net.http_post(
--     url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
--       || '/functions/v1/cleanup',
--     headers := jsonb_build_object(
--       'Content-Type', 'application/json',
--       'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'cleanup_secret_key')
--     ),
--     body := '{}'::jsonb,
--     timeout_milliseconds := 60000
--   )
--   where exists (select 1 from vault.decrypted_secrets where name = 'project_url')
--     and exists (select 1 from vault.decrypted_secrets where name = 'cleanup_secret_key');
--   $job$
-- );
