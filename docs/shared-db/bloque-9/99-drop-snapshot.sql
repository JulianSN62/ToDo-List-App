-- =====================================================================
--  Bloque 9 - Limpieza: borra la copia de seguridad del paso 1
--
--  Cómo usarla: Supabase -> SQL Editor -> pegar TODO -> Run, una semana
--  después del corte y con todo funcionando. Borra SOLO el schema
--  "backup_todo_20261203" (y sus copias). No toca nada de "todo".
-- =====================================================================

drop schema if exists backup_todo_20261203 cascade;
