// Errores que devuelve el servidor al subir un cambio local (PostgREST y Postgres).
//
// Un error "definitivo" no se arregla reintentando: datos inválidos (22xxx), una
// restricción violada (23xxx), falta de permisos por RLS (42501), una columna que no
// existe (42703 o PGRST204). Ese cambio se descarta para no bloquear la cola de subida
// para siempre.
//
// Todo lo demás se reintenta. En particular, una tabla o un schema que no se encuentran
// (42P01, PGRST205, PGRST106) NO descartan el cambio: pasa mientras la base se está
// reorganizando (por ejemplo, al mover las tablas a otro schema) y se resuelve solo
// cuando el servidor termina de actualizarse.
const FATAL_CODES = [/^22...$/, /^23...$/, /^42501$/, /^42703$/, /^PGRST204$/];

export function isFatalSyncError(code: string | undefined): boolean {
  if (!code) return false;
  return FATAL_CODES.some((pattern) => pattern.test(code));
}
