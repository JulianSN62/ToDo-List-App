// @vitest-environment node
// El ToDo en su propio schema "todo" (migraciones 20261203120000 y 20261203120100), sobre
// un Postgres real en WASM (PGlite): nada queda en public, los permisos quedan cerrados
// para otras apps y el rol de lectura de Claude solo puede leer "todo".

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import type { PGlite } from '@electric-sql/pglite';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { APP_MIGRATIONS, createDatabase, migration } from './pglite.ts';

const U1 = '11111111-1111-4111-8111-111111111111';
const U2 = '22222222-2222-4222-8222-222222222222';
const TABLES = [
  'attachments',
  'folders',
  'reminder_times',
  'reminders',
  'tags',
  'task_tags',
  'tasks',
  'user_settings',
];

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

beforeAll(async () => {
  db = await createDatabase(APP_MIGRATIONS);
  // En Supabase, authenticated ya puede usar el esquema auth (auth.uid() en las políticas).
  await db.exec('grant usage on schema auth to authenticated');
  await db.query('insert into auth.users (id) values ($1), ($2)', [U1, U2]);
}, 60_000);

afterAll(async () => {
  await db?.close();
});

describe('estructura', () => {
  it('las 8 tablas están en todo y ninguna quedó en public', async () => {
    const { rows } = await db.query<{ schema: string; name: string }>(
      `select n.nspname as schema, c.relname as name
       from pg_class c join pg_namespace n on n.oid = c.relnamespace
       where c.relkind = 'r' and n.nspname in ('public', 'todo')
       order by c.relname`,
    );
    expect(rows).toEqual(TABLES.map((name) => ({ schema: 'todo', name })));
  });

  it('public no tiene funciones del ToDo y private ya no existe', async () => {
    const { rows } = await db.query<{ public_functions: number; private_schema: string | null }>(
      `select
         (select count(*)::int from pg_proc where pronamespace = 'public'::regnamespace) as public_functions,
         to_regnamespace('private')::text as private_schema`,
    );
    expect(rows[0]).toEqual({ public_functions: 0, private_schema: null });
  });

  it('la publicación de PowerSync tiene las 8 tablas de todo', async () => {
    const { rows } = await db.query<{ schemaname: string; tablename: string }>(
      `select schemaname, tablename from pg_publication_tables
       where pubname = 'powersync' order by tablename`,
    );
    expect(rows).toEqual(TABLES.map((tablename) => ({ schemaname: 'todo', tablename })));
  });

  it('el alta de un usuario crea su configuración en todo (trigger con prefijo)', async () => {
    const { rows } = await db.query<{ settings: number; trigger: string }>(
      `select
         (select count(*)::int from todo.user_settings where owner_id in ($1, $2)) as settings,
         (select tgname from pg_trigger
           where tgrelid = 'auth.users'::regclass
             and tgfoid = 'todo.handle_new_user()'::regprocedure) as trigger`,
      [U1, U2],
    );
    expect(rows[0]).toEqual({ settings: 2, trigger: 'todo_on_auth_user_created' });
  });

  it('no se puede correr dos veces', async () => {
    const error = await errorOf(() => db.exec(migration('20261203120000_todo_schema.sql')));
    await db.exec('rollback');
    expect(error).toMatch(/ya existe/);
  });
});

describe('la app (authenticated) sigue funcionando igual', () => {
  it('crea, edita y lee solo lo suyo; updated_at y la prevención de ciclos andan', async () => {
    const parent = crypto.randomUUID();
    const child = crypto.randomUUID();
    await asRole(
      'authenticated',
      async () => {
        await db.query(
          `insert into todo.folders (id, name, position) values ($1, 'A', 'a0'), ($2, 'B', 'a1')`,
          [parent, child],
        );
        await db.query(`update todo.folders set parent_id = $1 where id = $2`, [parent, child]);
        const cycle = await errorOf(() =>
          db.query(`update todo.folders set parent_id = $1 where id = $2`, [child, parent]),
        );
        expect(cycle).toMatch(/propias subcarpetas/);
      },
      U1,
    );

    const seenByU2 = await asRole(
      'authenticated',
      () => db.query<{ total: number }>('select count(*)::int as total from todo.folders'),
      U2,
    );
    expect(seenByU2.rows[0]?.total).toBe(0);

    const { rows } = await db.query<{ owner_id: string; updated: boolean }>(
      `select owner_id, updated_at >= created_at as updated from todo.folders where id = $1`,
      [child],
    );
    expect(rows[0]).toEqual({ owner_id: U1, updated: true });
  });

  it('anon no puede usar el schema todo', async () => {
    const { rows } = await db.query<Record<string, boolean>>(`
      select
        has_schema_privilege('anon', 'todo', 'usage') as anon_todo,
        has_schema_privilege('authenticated', 'todo', 'usage') as auth_todo,
        has_schema_privilege('authenticated', 'todo', 'create') as auth_create,
        has_schema_privilege('service_role', 'todo', 'usage') as service_todo
    `);
    expect(rows[0]).toEqual({
      anon_todo: false,
      auth_todo: true,
      auth_create: false,
      service_todo: true,
    });
  });
});

describe('PowerSync', () => {
  it('puede leer las tablas de todo y ya no tiene permisos propios en public', async () => {
    const { rows } = await db.query<{ readable: number; public_grant: boolean }>(`
      select
        (select count(*)::int from pg_class
          where relnamespace = 'todo'::regnamespace and relkind = 'r'
            and has_table_privilege('powersync_role', oid, 'select')) as readable,
        exists (
          select 1 from pg_namespace n, aclexplode(n.nspacl) acl
          where n.nspname = 'public' and acl.grantee = 'powersync_role'::regrole
        ) as public_grant
    `);
    expect(rows[0]).toEqual({ readable: 8, public_grant: false });
  });
});

describe('rol de lectura de Claude (todo_claude_reader)', () => {
  it('lee todas las filas de todo, sin RLS', async () => {
    const { rows } = await asRole('todo_claude_reader', () =>
      db.query<{ total: number }>('select count(*)::int as total from todo.user_settings'),
    );
    expect(rows[0]?.total).toBe(2);
  });

  it('no puede escribir ni leer fuera de todo', async () => {
    const attempts = [
      `insert into todo.tags (owner_id, name) values ('${U1}', 'x')`,
      `delete from todo.tasks`,
      'select * from auth.users',
      'select * from storage.objects',
      'select * from todo_private.storage_trash',
      'create table todo.intrusa (id int)',
    ];
    for (const sql of attempts) {
      const error = await asRole('todo_claude_reader', () => errorOf(() => db.query(sql)));
      expect(error, sql).toMatch(/permission denied/);
    }
  });

  it('tiene la configuración de solo lectura y un tiempo máximo por consulta', async () => {
    const { rows } = await db.query<{ config: string[] }>(
      `select rolconfig as config from pg_roles where rolname = 'todo_claude_reader'`,
    );
    expect(rows[0]?.config).toEqual(
      expect.arrayContaining(['default_transaction_read_only=on', 'statement_timeout=15s']),
    );
  });
});

describe('privilegios por defecto para lo nuevo en todo', () => {
  it('las tablas nuevas las leen PowerSync y Claude; la app recibe permisos tabla por tabla', async () => {
    await db.exec('create table todo.nueva (id uuid primary key)');
    try {
      const { rows } = await db.query<Record<string, boolean>>(`
        select
          has_table_privilege('powersync_role', 'todo.nueva', 'select') as powersync,
          has_table_privilege('todo_claude_reader', 'todo.nueva', 'select') as reader,
          has_table_privilege('authenticated', 'todo.nueva', 'select') as authenticated,
          has_table_privilege('anon', 'todo.nueva', 'select') as anon
      `);
      expect(rows[0]).toEqual({
        powersync: true,
        reader: true,
        authenticated: false,
        anon: false,
      });
    } finally {
      await db.exec('drop table todo.nueva');
    }
  });
});

describe('reversa (docs/shared-db/rollback-todo-schema.sql)', () => {
  // Estado comparable: dónde está cada tabla y función, sus cuerpos, la publicación,
  // los triggers de auth.users y los permisos de PowerSync.
  async function snapshot(target: PGlite) {
    const { rows } = await target.query<{ snapshot: unknown }>(`
      select jsonb_build_object(
        'tables', (select jsonb_agg(n.nspname || '.' || c.relname order by n.nspname, c.relname)
                   from pg_class c join pg_namespace n on n.oid = c.relnamespace
                   where c.relkind = 'r' and n.nspname in ('public', 'private', 'todo', 'todo_private')),
        'functions', (select jsonb_agg(jsonb_build_object(
                        'name', n.nspname || '.' || p.proname, 'src', p.prosrc,
                        'acl', p.proacl::text) order by n.nspname, p.proname)
                      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                      where n.nspname in ('public', 'private', 'todo', 'todo_private')),
        'publication', (select jsonb_agg(schemaname || '.' || tablename order by schemaname, tablename)
                        from pg_publication_tables where pubname = 'powersync'),
        'triggers', (select jsonb_agg(tgname order by tgname) from pg_trigger
                     where tgrelid = 'auth.users'::regclass and not tgisinternal),
        'schemas', (select jsonb_agg(nspname order by nspname) from pg_namespace
                    where nspname in ('public', 'private', 'todo', 'todo_private')),
        'roles', (select jsonb_agg(rolname order by rolname) from pg_roles
                  where rolname like 'todo%' or rolname = 'powersync_role'),
        'powersync_public', has_schema_privilege('powersync_role', 'public', 'usage')
      ) as snapshot
    `);
    return rows[0]?.snapshot;
  }

  it('deja la base exactamente como antes de mover el ToDo', async () => {
    const before = await createDatabase(APP_MIGRATIONS.slice(0, 3));
    const after = await createDatabase(APP_MIGRATIONS);
    try {
      await after.exec(
        readFileSync(
          fileURLToPath(new URL('../../docs/shared-db/rollback-todo-schema.sql', import.meta.url)),
          'utf8',
        ),
      );
      expect(await snapshot(after)).toEqual(await snapshot(before));
    } finally {
      await before.close();
      await after.close();
    }
  }, 60_000);
});

describe('SQL del corte (docs/shared-db/bloque-9)', () => {
  const cutover = (name: string) =>
    readFileSync(
      fileURLToPath(new URL(`../../docs/shared-db/bloque-9/${name}`, import.meta.url)),
      'utf8',
    );

  it('snapshot, migración, control de filas y borrado de la copia', async () => {
    const target = await createDatabase(APP_MIGRATIONS.slice(0, 3));
    try {
      await target.query('insert into auth.users (id) values ($1)', [U1]);
      await target.query(
        `insert into public.folders (owner_id, name, position) values ($1, 'A', 'a0')`,
        [U1],
      );
      await target.exec(cutover('01-snapshot.sql'));
      for (const name of APP_MIGRATIONS.slice(3)) await target.exec(migration(name));

      const [check] = await target.exec(cutover('02-check-counts.sql'));
      expect(check?.rows).toHaveLength(8);
      expect(check?.rows.every((row) => (row as { ok: boolean }).ok)).toBe(true);
      expect(check?.rows[0]).toMatchObject({ tabla: 'folders', en_todo: 1, en_copia: 1 });

      await target.exec(cutover('99-drop-snapshot.sql'));
      const { rows } = await target.query<{ backup: string | null }>(
        `select to_regnamespace('backup_todo_20261203')::text as backup`,
      );
      expect(rows[0]?.backup).toBeNull();
    } finally {
      await target.close();
    }
  }, 60_000);
});
