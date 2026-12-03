-- =====================================================================
--  PLANTILLA - Tabla nueva de una app en la base compartida
--
--  Se copia dentro de una migración del repo de la app y se reemplazan
--  <app> (schema) y <tabla>. Cada tabla nueva lleva, siempre:
--    - owner_id con el usuario autenticado y FK a auth.users;
--    - RLS activado con la política "dueño accede a lo suyo";
--    - permisos explícitos para authenticated y nada para anon;
--    - el trigger de updated_at.
--  Nunca FKs hacia tablas de otras apps (solo hacia auth.users).
--  Si la app usa PowerSync, además: agregarla a su publicación y a sus
--  Sync Streams con el schema entre comillas ("<app>"."<tabla>").
-- =====================================================================

create table <app>.<tabla> (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- ...columnas propias (con sus CHECK de longitud y formato)
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index <tabla>_owner_idx on <app>.<tabla> (owner_id);

alter table <app>.<tabla> enable row level security;
revoke all on table <app>.<tabla> from anon;
grant select, insert, update, delete on table <app>.<tabla> to authenticated;

create policy <tabla>_owner_all on <app>.<tabla>
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create trigger <tabla>_set_updated_at
  before update on <app>.<tabla>
  for each row execute function <app>.set_updated_at();
