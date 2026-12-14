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
create policy "anyone can read visible prayers" on public.prayers for select to anon using (hidden = false);
drop policy if exists "anyone can post a prayer" on public.prayers;
create policy "anyone can post a prayer" on public.prayers for insert to anon with check (true);
grant usage on schema public to anon;
grant select on public.prayers to anon;
grant insert (text) on public.prayers to anon;

create or replace function public.pray(p_id bigint) returns integer
language sql security definer set search_path = public as $$
  update prayers set prayed = prayed + 1 where id = p_id and hidden = false returning prayed;
$$;
create or replace function public.report_prayer(p_id bigint) returns void
language sql security definer set search_path = public as $$
  update prayers set reports = reports + 1, hidden = (reports + 1) >= 3 where id = p_id;
$$;
grant execute on function public.pray(bigint) to anon;
grant execute on function public.report_prayer(bigint) to anon;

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
grant execute on function public.get_church(text) to anon;
grant execute on function public.create_church(text, integer) to anon;
grant execute on function public.set_church_verse(text, uuid, integer) to anon;
