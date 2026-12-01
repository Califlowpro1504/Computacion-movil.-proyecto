begin;

-- New Supabase projects may require explicit Data API grants for SQL-created tables.
-- The profile policies still determine which rows an authenticated user can access.
alter table public.profiles enable row level security;
grant select on public.profiles to authenticated;
grant update (nombre, apellido, telefono) on public.profiles to authenticated;

commit;
