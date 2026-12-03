// Lectura de la base para Claude Code: SOLO lectura y SOLO el schema "todo".
//
// Uso:
//   npm run db:read -- "select count(*) from todo.tasks"
//   npm run db:read -- -f consulta.sql
//
// Se conecta con el rol todo_claude_reader (migración 20261203120100), que la base
// limita a leer las tablas de "todo": no puede escribir ni leer auth, storage, vault,
// public ni el schema de otra app. Además, cada consulta corre dentro de una
// transacción "read only" y el rol corta las consultas a los 15 segundos.
//
// La conexión sale de TODO_DB_READONLY_URL en el .env (nunca en el repositorio):
//   postgresql://todo_claude_reader.<project_ref>:<contraseña>@<host del session pooler>:5432/postgres
// Ver docs/SETUP.md, paso "Lectura de la base para Claude Code".

import { readFileSync } from 'node:fs';
import postgres from 'postgres';

// Para usar este script en otra app de la base compartida, cambiar solo estas dos
// constantes (ver docs/shared-db/kit-nueva-app/README.md).
const READER_ROLE = 'todo_claude_reader';
const URL_VARIABLE = 'TODO_DB_READONLY_URL';

function fail(message) {
  console.error(message);
  process.exit(1);
}

function readQuery(args) {
  if (args[0] === '-f') {
    if (!args[1]) fail('Falta el archivo: npm run db:read -- -f consulta.sql');
    return readFileSync(args[1], 'utf8');
  }
  return args.join(' ');
}

const query = readQuery(process.argv.slice(2)).trim();
if (!query) fail('Uso: npm run db:read -- "select ..."  (o -f archivo.sql)');

try {
  process.loadEnvFile('.env');
} catch {
  // Sin .env: puede venir de una variable de entorno.
}

const url = process.env[URL_VARIABLE];
if (!url) fail(`Falta ${URL_VARIABLE} en el .env (ver docs/SETUP.md).`);

// Protección extra: nunca conectarse con otro usuario (por ejemplo, postgres).
let user = '';
try {
  user = decodeURIComponent(new URL(url).username);
} catch {
  fail(`${URL_VARIABLE} no es una URL de Postgres válida.`);
}
if (user !== READER_ROLE && !user.startsWith(`${READER_ROLE}.`)) {
  fail(`${URL_VARIABLE} tiene que usar el rol ${READER_ROLE}.`);
}

const sql = postgres(url, {
  ssl: 'require',
  max: 1,
  connect_timeout: 15,
  idle_timeout: 1,
  prepare: false,
  onnotice: () => {},
});

try {
  const rows = await sql.begin('read only', (tx) => tx.unsafe(query));
  console.log(JSON.stringify(rows, null, 2));
  console.error(`(${rows.length} filas)`);
} catch (error) {
  const code = error && typeof error === 'object' && 'code' in error ? ` [${error.code}]` : '';
  console.error(`Error${code}: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
} finally {
  await sql.end({ timeout: 2 });
}
