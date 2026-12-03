import { createClient } from '@supabase/supabase-js';
import { requireEnv } from '@/config/env';
import { storage } from '@/platform';

// Clave fija del almacenamiento de sesión (permite limpiarla manualmente si hace falta).
export const AUTH_STORAGE_KEY = 'todo.auth';

// Schema de la base donde viven las tablas del ToDo. La base es compartida con otras
// apps y cada una usa su propio schema (ver docs/Plan-DB-compartida.md).
export const DB_SCHEMA = 'todo';

// Solo usa la publishable key (pública por diseño): la seguridad la dan las políticas
// RLS de la base.
function createTodoClient() {
  const env = requireEnv();
  return createClient(env.supabaseUrl, env.supabasePublishableKey, {
    // Las consultas a tablas (from) van al schema del ToDo. Auth y Storage no cambian.
    db: { schema: DB_SCHEMA },
    auth: {
      // Sesión persistente sin expiración forzada: el token se renueva solo en segundo plano.
      persistSession: true,
      autoRefreshToken: true,
      detectSessionInUrl: false,
      storageKey: AUTH_STORAGE_KEY,
      // Web: localStorage. Android: Preferences nativas (ver src/platform).
      storage,
    },
  });
}

let client: ReturnType<typeof createTodoClient> | null = null;

// Cliente único de Supabase.
export function getSupabase(): ReturnType<typeof createTodoClient> {
  client ??= createTodoClient();
  return client;
}

// Borra la sesión guardada sin pasar por la red (cierre de sesión sin conexión).
export async function clearStoredSession(): Promise<void> {
  await storage.removeItem(AUTH_STORAGE_KEY);
  await storage.removeItem(`${AUTH_STORAGE_KEY}-user`);
  await storage.removeItem(`${AUTH_STORAGE_KEY}-code-verifier`);
}
