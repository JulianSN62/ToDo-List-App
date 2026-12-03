// @vitest-environment node
// El kit para sumar una app a la base compartida (docs/shared-db/kit-nueva-app) sobre una
// copia en memoria (PGlite) de la base del ToDo: la app nueva y el ToDo no pueden leer
// ni modificar los datos del otro, y el kit no cambia nada del ToDo.
// La base real nunca se toca desde acá.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import type { PGlite } from '@electric-sql/pglite';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { APP_MIGRATIONS, createDatabase } from './pglite.ts';

const APP = 'otra_app';
const U1 = '11111111-1111-4111-8111-111111111111';
const U2 = '22222222-2222-4222-8222-222222222222';

function kit(name: string, table = 'items'): string {
  const path = fileURLToPath(
    new URL(`../../docs/shared-db/kit-nueva-app/${name}`, import.meta.url),
  );
  return readFileSync(path, 'utf8').replaceAll('<app>', APP).replaceAll('<tabla>', table);
}

let db: PGlite;

async function asRole<T>(role: string, run: () => Promise<T>, userId = ''): Promise<T> {
  await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [userId]);
  await db.exec(`set role ${role}`);
  try {
    return await run();
  } finally {
    await db.exec('reset role');
    await db.query(`select set_config('request.jwt.claim.sub', '', false)`);
  }
}

async function errorOf(run: () => Promise<unknown>): Promise<string> {
  try {
    await run();
    return '';
  } catch (error) {
    return String(error);
  }
}

// Todo lo del ToDo que no debería cambiar: tablas, funciones, permisos y políticas.
async function todoFootprint() {
  const { rows } = await db.query<{ footprint: unknown }>(`
    select jsonb_build_object(
      'objects', (select jsonb_agg(c.relname || ':' || coalesce(c.relacl::text, '') order by c.relname)
                  from pg_class c where c.relnamespace in ('todo'::regnamespace, 'todo_private'::regnamespace)),
      'functions', (select jsonb_agg(p.proname || ':' || md5(p.prosrc) || ':' || coalesce(p.proacl::text, '') order by p.proname)
                    from pg_proc p where p.pronamespace in ('todo'::regnamespace, 'todo_private'::regnamespace)),
      'policies', (select jsonb_agg(policyname order by policyname) from pg_policies where schemaname = 'todo'),
      'schemas', (select jsonb_agg(nspname || ':' || coalesce(nspacl::text, '') order by nspname)
                  from pg_namespace where nspname in ('todo', 'todo_private')),
      'publication', (select jsonb_agg(schemaname || '.' || tablename order by tablename)
                      from pg_publication_tables where pubname = 'powersync')
    ) as footprint
  `);
  return rows[0]?.footprint;
}

let before: unknown;

beforeAll(async () => {
  db = await createDatabase(APP_MIGRATIONS);
  await db.exec('grant usage on schema auth to authenticated');
  await db.query('insert into auth.users (id) values ($1), ($2)', [U1, U2]);
  await db.query(`insert into todo.folders (owner_id, name, position) values ($1, 'A', 'a0')`, [
    U1,
  ]);
  before = await todoFootprint();
  await db.exec(kit('0001_app_schema.sql'));
  await db.exec(kit('table-template.sql'));
  await db.query(`insert into ${APP}.items (owner_id) values ($1), ($2)`, [U1, U2]);
}, 60_000);

afterAll(async () => {
  await db?.close();
});

describe('kit de una app nueva en la base compartida', () => {
  it('no cambia nada del ToDo', async () => {
    expect(await todoFootprint()).toEqual(before);
  });

  it('la app nueva funciona con RLS: cada usuario ve solo lo suyo', async () => {
    const { rows } = await asRole(
      'authenticated',
      () => db.query<{ total: number }>(`select count(*)::int as total from ${APP}.items`),
      U1,
    );
    expect(rows[0]?.total).toBe(1);
  });

  it('el lector de Claude de cada app lee solo su schema', async () => {
    const own = await asRole(`${APP}_claude_reader`, () =>
      db.query<{ total: number }>(`select count(*)::int as total from ${APP}.items`),
    );
    expect(own.rows[0]?.total).toBe(2);

    const crossings: [string, string][] = [
      [`${APP}_claude_reader`, 'select * from todo.folders'],
      [`${APP}_claude_reader`, 'select * from todo_private.storage_trash'],
      [`${APP}_claude_reader`, 'select * from auth.users'],
      ['todo_claude_reader', `select * from ${APP}.items`],
    ];
    for (const [role, sql] of crossings) {
      const error = await asRole(role, () => errorOf(() => db.query(sql)));
      expect(error, `${role}: ${sql}`).toMatch(/permission denied/);
    }
  });

  it('PowerSync del ToDo no ve la app nueva y anon no ve ninguna', async () => {
    const { rows } = await db.query<Record<string, boolean>>(`
      select
        has_schema_privilege('powersync_role', '${APP}', 'usage') as powersync_app,
        has_schema_privilege('anon', '${APP}', 'usage') as anon_app,
        has_schema_privilege('anon', 'todo', 'usage') as anon_todo,
        exists (select 1 from pg_publication_tables
                where pubname = 'powersync' and schemaname = '${APP}') as in_publication
    `);
    expect(rows[0]).toEqual({
      powersync_app: false,
      anon_app: false,
      anon_todo: false,
      in_publication: false,
    });
  });

  it('el usuario de la app nueva no puede tocar el ToDo de otro usuario', async () => {
    const seen = await asRole(
      'authenticated',
      () => db.query<{ total: number }>('select count(*)::int as total from todo.folders'),
      U2,
    );
    expect(seen.rows[0]?.total).toBe(0);
  });

  it('la plantilla rechaza nombres reservados', async () => {
    const sql = readFileSync(
      fileURLToPath(
        new URL('../../docs/shared-db/kit-nueva-app/0001_app_schema.sql', import.meta.url),
      ),
      'utf8',
    ).replaceAll('<app>', 'todo_private');
    const error = await errorOf(() => db.exec(sql));
    await db.exec('rollback');
    expect(error).toMatch(/ya existe|reservado/);
  });
});
