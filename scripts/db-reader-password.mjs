// Contraseña del rol de lectura de Claude Code (base compartida).
//
// Uso:
//   npm run db:reader-password -- <project_ref> <host del session pooler>
//   (por ejemplo: npm run db:reader-password -- abcdefghijklmnop aws-0-xx-xxxx-1.pooler.supabase.com)
//
// Qué hace:
//   1. Genera una contraseña aleatoria.
//   2. Guarda la URL de conexión completa en el .env (variable URL_VARIABLE), sin mostrarla.
//   3. Muestra SOLO el "alter role ... password 'SCRAM-SHA-256$...'" para correr en el
//      SQL Editor de Supabase. Es el hash que guarda Postgres: la contraseña en sí nunca
//      se imprime, no pasa por el chat ni por el SQL Editor.
// Correrlo de nuevo cambia la contraseña (hay que volver a correr el "alter role").
// Antes de escribir, controla que git ignore el .env (los repos pueden ser públicos).

import { execFileSync } from 'node:child_process';
import { createHash, createHmac, pbkdf2Sync, randomBytes } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

// Las mismas dos constantes que scripts/db-read.mjs: en otra app se cambian las dos.
const READER_ROLE = 'todo_claude_reader';
const URL_VARIABLE = 'TODO_DB_READONLY_URL';

// Verificador SCRAM-SHA-256 en el formato de pg_authid.rolpassword (RFC 5802 / 7677).
export function scramVerifier(password, salt = randomBytes(16), iterations = 4096) {
  const salted = pbkdf2Sync(Buffer.from(password, 'utf8'), salt, iterations, 32, 'sha256');
  const clientKey = createHmac('sha256', salted).update('Client Key').digest();
  const storedKey = createHash('sha256').update(clientKey).digest();
  const serverKey = createHmac('sha256', salted).update('Server Key').digest();
  return `SCRAM-SHA-256$${iterations}:${salt.toString('base64')}$${storedKey.toString('base64')}:${serverKey.toString('base64')}`;
}

// Reemplaza (o agrega) la variable en el texto del .env.
export function setEnvVariable(envText, name, value) {
  const line = `${name}=${value}`;
  const pattern = new RegExp(`^${name}=.*$`, 'm');
  if (pattern.test(envText)) return envText.replace(pattern, () => line);
  const base = envText === '' || envText.endsWith('\n') ? envText : `${envText}\n`;
  return `${base}${line}\n`;
}

function fail(message) {
  console.error(message);
  process.exit(1);
}

function main() {
  const [ref, host] = process.argv.slice(2);
  if (!ref || !/^[a-z0-9]{20}$/.test(ref)) {
    fail(
      'Uso: npm run db:reader-password -- <project_ref> <host del session pooler>\nEl project_ref son las 20 letras de la URL del proyecto (https://<ref>.supabase.co).',
    );
  }
  if (!host || !/^[a-z0-9.-]+\.pooler\.supabase\.com$/.test(host)) {
    fail(
      'Falta el host del session pooler (Connect -> Direct -> Session pooler: lo que va entre "@" y ":5432").',
    );
  }

  try {
    execFileSync('git', ['check-ignore', '-q', '.env'], { stdio: 'ignore' });
  } catch {
    fail(
      'El .env no está ignorado por git (o esto no es un repositorio): agregá ".env" al .gitignore antes de seguir.',
    );
  }

  const password = randomBytes(30).toString('base64url');
  const url = `postgresql://${READER_ROLE}.${ref}:${password}@${host}:5432/postgres`;
  const current = existsSync('.env') ? readFileSync('.env', 'utf8') : '';
  writeFileSync('.env', setEnvVariable(current, URL_VARIABLE, url));

  console.error(
    `Listo: ${URL_VARIABLE} quedó en el .env. Corré esto en el SQL Editor de Supabase:\n`,
  );
  console.log(`alter role ${READER_ROLE} with password '${scramVerifier(password)}';`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main();
}
