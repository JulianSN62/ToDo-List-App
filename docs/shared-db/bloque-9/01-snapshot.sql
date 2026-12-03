-- =====================================================================
--  Bloque 9 - Paso 1: copia de seguridad dentro de la base (snapshot)
--
--  Cómo usarla: Supabase -> SQL Editor -> pegar TODO -> Run, ANTES de
--  20261203120000_todo_schema.sql. Copia las 8 tablas del ToDo (tal como
--  están en public) a un schema aparte, "backup_todo_20261203", que no está
--  expuesto en la API y que nadie de la app puede leer. Al final muestra
--  cuántas filas tiene cada tabla: guardá ese resultado (captura).
--
--  Se borra una semana después, con 99-drop-snapshot.sql.
-- =====================================================================

begin;

create schema backup_todo_20261203;
revoke all on schema backup_todo_20261203 from public, anon, authenticated;

create table backup_todo_20261203.folders as table public.folders;
create table backup_todo_20261203.tasks as table public.tasks;
create table backup_todo_20261203.tags as table public.tags;
create table backup_todo_20261203.task_tags as table public.task_tags;
create table backup_todo_20261203.attachments as table public.attachments;
create table backup_todo_20261203.reminders as table public.reminders;
create table backup_todo_20261203.reminder_times as table public.reminder_times;
create table backup_todo_20261203.user_settings as table public.user_settings;

revoke all on all tables in schema backup_todo_20261203 from public, anon, authenticated;

commit;

select 'folders' as tabla, (select count(*) from public.folders) as original, (select count(*) from backup_todo_20261203.folders) as copia
union all
select 'tasks' as tabla, (select count(*) from public.tasks) as original, (select count(*) from backup_todo_20261203.tasks) as copia
union all
select 'tags' as tabla, (select count(*) from public.tags) as original, (select count(*) from backup_todo_20261203.tags) as copia
union all
select 'task_tags' as tabla, (select count(*) from public.task_tags) as original, (select count(*) from backup_todo_20261203.task_tags) as copia
union all
select 'attachments' as tabla, (select count(*) from public.attachments) as original, (select count(*) from backup_todo_20261203.attachments) as copia
union all
select 'reminders' as tabla, (select count(*) from public.reminders) as original, (select count(*) from backup_todo_20261203.reminders) as copia
union all
select 'reminder_times' as tabla, (select count(*) from public.reminder_times) as original, (select count(*) from backup_todo_20261203.reminder_times) as copia
union all
select 'user_settings' as tabla, (select count(*) from public.user_settings) as original, (select count(*) from backup_todo_20261203.user_settings) as copia;
