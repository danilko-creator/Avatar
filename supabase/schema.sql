-- Run in the Supabase SQL editor before setting cloud-config.js.
create table if not exists public.avatar_character_sheets (
  owner uuid primary key references auth.users(id) on delete cascade,
  characters jsonb not null default '[]'::jsonb,
  constraint avatar_character_sheets_array check (jsonb_typeof(characters) = 'array')
);
alter table public.avatar_character_sheets enable row level security;
revoke all on table public.avatar_character_sheets from anon;
grant select, insert, update, delete on table public.avatar_character_sheets to authenticated;
create policy "read own sheets" on public.avatar_character_sheets for select to authenticated using ((select auth.uid()) = owner);
create policy "insert own sheets" on public.avatar_character_sheets for insert to authenticated with check ((select auth.uid()) = owner);
create policy "update own sheets" on public.avatar_character_sheets for update to authenticated using ((select auth.uid()) = owner) with check ((select auth.uid()) = owner);
create policy "delete own sheets" on public.avatar_character_sheets for delete to authenticated using ((select auth.uid()) = owner);
