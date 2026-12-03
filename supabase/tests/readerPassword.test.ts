// @vitest-environment node
// scripts/db-reader-password.mjs: el hash SCRAM que genera es exactamente el que guarda
// Postgres para esa contraseña (comparado con PGlite), y el .env se actualiza bien.

import { describe, expect, it } from 'vitest';
import { createDatabase } from './pglite.ts';

type ReaderPasswordModule = {
  scramVerifier: (password: string, salt?: Buffer, iterations?: number) => string;
  setEnvVariable: (envText: string, name: string, value: string) => string;
};

const scriptUrl = new URL('../../scripts/db-reader-password.mjs', import.meta.url).href;
const { scramVerifier, setEnvVariable } = (await import(scriptUrl)) as ReaderPasswordModule;

describe('contraseña del rol lector', () => {
  it('el hash SCRAM coincide con el de Postgres', async () => {
    const db = await createDatabase([]);
    try {
      await db.exec(
        "set password_encryption = 'scram-sha-256'; create role prueba login password 'Clave-de-prueba_123'",
      );
      const { rows } = await db.query<{ rolpassword: string }>(
        "select rolpassword from pg_authid where rolname = 'prueba'",
      );
      const stored = rows[0]?.rolpassword ?? '';
      const [iterations = '', salt = ''] = stored.split('$')[1]?.split(':') ?? [];
      expect(
        scramVerifier('Clave-de-prueba_123', Buffer.from(salt, 'base64'), Number(iterations)),
      ).toBe(stored);
    } finally {
      await db.close();
    }
  }, 60_000);

  it('cada hash usa una sal nueva', () => {
    expect(scramVerifier('x')).not.toBe(scramVerifier('x'));
  });

  it('reemplaza la variable si existe y la agrega si no', () => {
    expect(setEnvVariable('A=1\nURL=viejo\nB=2\n', 'URL', 'nuevo$1')).toBe(
      'A=1\nURL=nuevo$1\nB=2\n',
    );
    expect(setEnvVariable('A=1', 'URL', 'x')).toBe('A=1\nURL=x\n');
    expect(setEnvVariable('', 'URL', 'x')).toBe('URL=x\n');
  });
});
