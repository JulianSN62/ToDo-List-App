// Edge Function "todo-cleanup": la llama una vez por día la tarea programada con pg_cron
// todo-cleanup-daily (migración 20261203120200_todo_cleanup_job.sql). Ver docs/SETUP.md.
//
// Lleva el prefijo "todo" porque el proyecto de Supabase es compartido con otras apps y
// un deploy con el mismo nombre reemplazaría a esta función.
//
// Solo acepta la secret key llamada "cleanup" en el header apikey (no la de usuarios
// ni la publishable). Se despliega con --no-verify-jwt porque las claves nuevas no
// son JWT; la validación la hace withSupabase.

import { withSupabase } from 'npm:@supabase/server@1';
import { runCleanup } from './cleanup.ts';

const ATTACHMENTS_BUCKET = 'attachments';
// Las tablas y funciones del ToDo viven en el schema "todo" (no en public).
const DB_SCHEMA = 'todo';

export default {
  fetch: withSupabase({ auth: 'secret:cleanup' }, async (_req, ctx) => {
    const admin = ctx.supabaseAdmin;
    const db = admin.schema(DB_SCHEMA);
    try {
      const result = await runCleanup({
        async storagePaths(now) {
          const { data, error } = await db.rpc('cleanup_storage_paths', { p_now: now });
          if (error) throw new Error(`cleanup_storage_paths falló (${error.code ?? 'sin código'})`);
          return data;
        },
        async removeFiles(paths) {
          const { error } = await admin.storage.from(ATTACHMENTS_BUCKET).remove(paths);
          if (error) throw new Error(`Storage remove falló (${error.name})`);
        },
        async purge(now) {
          const { data, error } = await db.rpc('cleanup_purge', { p_now: now });
          if (error) throw new Error(`cleanup_purge falló (${error.code ?? 'sin código'})`);
          return data;
        },
      });
      // Solo cantidades, nunca datos de las tareas.
      console.log(JSON.stringify({ event: 'todo-cleanup', ...result }));
      return Response.json({ ok: true, ...result });
    } catch (error) {
      console.error(error instanceof Error ? error.message : 'todo-cleanup falló');
      return Response.json({ ok: false }, { status: 500 });
    }
  }),
};
