-- =====================================================================
--  ToDo List - La limpieza diaria pasa a "todo-cleanup-daily" (Bloque 9)
--
--  Cómo usarla: Supabase -> SQL Editor -> New query -> pegar TODO este
--  archivo -> Run, DESPUÉS de desplegar la Edge Function "todo-cleanup"
--  (supabase/functions/todo-cleanup). Ver docs/SETUP.md.
--
--  Por qué: las tareas de pg_cron y las Edge Functions tienen nombres
--  únicos en todo el proyecto, que ahora es compartido con otras apps. Un
--  cron.schedule o un deploy con el mismo nombre REEMPLAZA al existente,
--  así que todo lo del ToDo lleva el prefijo "todo".
--
--  Qué hace: borra la tarea "cleanup-daily" (si existe) y programa
--  "todo-cleanup-daily" igual que antes (06:30 UTC = 03:30 en Argentina),
--  llamando a la función nueva. Los secretos de Vault no cambian
--  (project_url y cleanup_secret_key).
-- =====================================================================

select cron.unschedule(jobid)
from cron.job
where jobname = 'cleanup-daily';

-- Si ya existía una tarea con este nombre, cron.schedule la reemplaza.
select cron.schedule(
  'todo-cleanup-daily',
  '30 6 * * *',
  $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
      || '/functions/v1/todo-cleanup',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'cleanup_secret_key')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000
  )
  where exists (select 1 from vault.decrypted_secrets where name = 'project_url')
    and exists (select 1 from vault.decrypted_secrets where name = 'cleanup_secret_key');
  $job$
);

-- Resultado esperado: una sola fila, todo-cleanup-daily.
select jobname, schedule, active from cron.job order by jobname;
