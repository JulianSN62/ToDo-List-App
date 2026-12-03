import { describe, expect, it } from 'vitest';
import { isFatalSyncError } from './syncErrors';

describe('isFatalSyncError', () => {
  it('descarta los cambios que el servidor nunca va a aceptar', () => {
    for (const code of ['22001', '22P02', '23505', '23514', '42501', '42703', 'PGRST204']) {
      expect(isFatalSyncError(code), code).toBe(true);
    }
  });

  it('reintenta si no encuentra la tabla o el schema (la base se está actualizando)', () => {
    for (const code of ['42P01', 'PGRST205', 'PGRST106', '3F000']) {
      expect(isFatalSyncError(code), code).toBe(false);
    }
  });

  it('reintenta los errores de red, del servidor o sin código', () => {
    for (const code of [undefined, '', '08006', '57014', 'PGRST301', '500']) {
      expect(isFatalSyncError(code), String(code)).toBe(false);
    }
  });
});
