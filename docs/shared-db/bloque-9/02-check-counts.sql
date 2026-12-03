-- =====================================================================
--  Bloque 9 - Verificación: las filas del ToDo están todas en "todo"
--
--  Cómo usarla: Supabase -> SQL Editor -> pegar TODO -> Run, DESPUÉS de
--  20261203120000_todo_schema.sql. Compara cada tabla de "todo" con la
--  copia del paso 1. La columna "ok" tiene que dar true en todas las
--  filas (si ya hubo cambios nuevos desde la app, "todo" puede tener más).
-- =====================================================================

select 'folders' as tabla,
       (select count(*) from todo.folders) as en_todo,
       (select count(*) from backup_todo_20261203.folders) as en_copia,
       not exists (select id from backup_todo_20261203.folders except select id from todo.folders) as ok
union all
select 'tasks' as tabla,
       (select count(*) from todo.tasks) as en_todo,
       (select count(*) from backup_todo_20261203.tasks) as en_copia,
       not exists (select id from backup_todo_20261203.tasks except select id from todo.tasks) as ok
union all
select 'tags' as tabla,
       (select count(*) from todo.tags) as en_todo,
       (select count(*) from backup_todo_20261203.tags) as en_copia,
       not exists (select id from backup_todo_20261203.tags except select id from todo.tags) as ok
union all
select 'task_tags' as tabla,
       (select count(*) from todo.task_tags) as en_todo,
       (select count(*) from backup_todo_20261203.task_tags) as en_copia,
       not exists (select id from backup_todo_20261203.task_tags except select id from todo.task_tags) as ok
union all
select 'attachments' as tabla,
       (select count(*) from todo.attachments) as en_todo,
       (select count(*) from backup_todo_20261203.attachments) as en_copia,
       not exists (select id from backup_todo_20261203.attachments except select id from todo.attachments) as ok
union all
select 'reminders' as tabla,
       (select count(*) from todo.reminders) as en_todo,
       (select count(*) from backup_todo_20261203.reminders) as en_copia,
       not exists (select id from backup_todo_20261203.reminders except select id from todo.reminders) as ok
union all
select 'reminder_times' as tabla,
       (select count(*) from todo.reminder_times) as en_todo,
       (select count(*) from backup_todo_20261203.reminder_times) as en_copia,
       not exists (select id from backup_todo_20261203.reminder_times except select id from todo.reminder_times) as ok
union all
select 'user_settings' as tabla,
       (select count(*) from todo.user_settings) as en_todo,
       (select count(*) from backup_todo_20261203.user_settings) as en_copia,
       not exists (select id from backup_todo_20261203.user_settings except select id from todo.user_settings) as ok;
