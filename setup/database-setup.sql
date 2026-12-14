-- Selah: shared prayer wall and church spaces
-- Paste all of this into Supabase > SQL Editor > New query, then press Run.

-- Prayer wall
create table if not exists public.prayers (
  id bigint generated always as identity primary key,
  text text not null check (char_length(text) between 3 and 200),
  prayed integer not null default 0,
  reports integer not null default 0,
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.prayers enable row level security;
drop policy if exists "anyone can read visible prayers" on public.prayers;
create policy "anyone can read visible prayers" on public.prayers for select to anon, authenticated using (hidden = false);
drop policy if exists "anyone can post a prayer" on public.prayers;
create policy "anyone can post a prayer" on public.prayers for insert to anon, authenticated with check (true);
grant usage on schema public to anon, authenticated;
grant select on public.prayers to anon, authenticated;
grant insert (text) on public.prayers to anon, authenticated;

create or replace function public.pray(p_id bigint) returns integer
language sql security definer set search_path = public as $$
  update prayers set prayed = prayed + 1 where id = p_id and hidden = false returning prayed;
$$;
create or replace function public.report_prayer(p_id bigint) returns void
language sql security definer set search_path = public as $$
  update prayers set reports = reports + 1, hidden = (reports + 1) >= 3 where id = p_id;
$$;
grant execute on function public.pray(bigint) to anon, authenticated;
grant execute on function public.report_prayer(bigint) to anon, authenticated;

-- Church spaces
create table if not exists public.churches (
  code text primary key,
  name text not null check (char_length(name) between 2 and 80),
  verse_id integer not null check (verse_id >= 0),
  owner_key uuid not null,
  created_at timestamptz not null default now()
);
alter table public.churches enable row level security;  -- no direct access; only the functions below

create or replace function public.get_church(p_code text)
returns table (c_code text, c_name text, c_verse integer)
language sql security definer set search_path = public as $$
  select code, name, verse_id from churches where code = upper(trim(p_code));
$$;
create or replace function public.create_church(p_name text, p_verse integer)
returns table (c_code text, c_key uuid)
language plpgsql security definer set search_path = public as $$
declare nc text; nk uuid := gen_random_uuid();
begin
  loop
    nc := upper(substr(md5(random()::text), 1, 6));
    exit when not exists (select 1 from churches where code = nc);
  end loop;
  insert into churches (code, name, verse_id, owner_key) values (nc, trim(p_name), p_verse, nk);
  return query select nc, nk;
end $$;
create or replace function public.set_church_verse(p_code text, p_key uuid, p_verse integer)
returns boolean language sql security definer set search_path = public as $$
  update churches set verse_id = p_verse where code = upper(trim(p_code)) and owner_key = p_key returning true;
$$;
grant execute on function public.get_church(text) to anon, authenticated;
grant execute on function public.create_church(text, integer) to anon, authenticated;
grant execute on function public.set_church_verse(text, uuid, integer) to anon, authenticated;

-- Accounts: each person's saved progress (only they can see their own row)
create table if not exists public.user_state (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text,
  name text,
  data jsonb not null default '{}'::jsonb,
  lang text,
  streak integer,
  verses_read integer,
  notes_count integer,
  last_active timestamptz default now(),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
alter table public.user_state enable row level security;
drop policy if exists "read own progress" on public.user_state;
create policy "read own progress" on public.user_state for select to authenticated using (auth.uid() = user_id);
drop policy if exists "add own progress" on public.user_state;
create policy "add own progress" on public.user_state for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists "update own progress" on public.user_state;
create policy "update own progress" on public.user_state for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
grant select, insert, update on public.user_state to authenticated;

-- Lets a person delete their own account and all their saved data
create or replace function public.delete_me() returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from auth.users where id = auth.uid();
end $$;
revoke execute on function public.delete_me() from public, anon;
grant execute on function public.delete_me() to authenticated;

-- Owner's overview (visible only in the Supabase dashboard, not to app users)
create or replace view public.usage_overview with (security_invoker = on) as
select count(*) as people,
       count(*) filter (where last_active > now() - interval '7 days') as active_last_7_days,
       round(avg(streak), 1) as average_streak,
       sum(verses_read) as total_verses_read,
       sum(notes_count) as total_notes
from public.user_state;
revoke all on public.usage_overview from anon, authenticated;
