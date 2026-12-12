-- Run this once in Supabase: SQL Editor -> New query -> paste -> Run

create table profiles (id uuid primary key references auth.users on delete cascade, name text not null, created_at timestamptz default now());
create table admins (email text primary key);
create table sets (id uuid primary key default gen_random_uuid(), title text not null, deadline timestamptz not null, questions jsonb not null, created_at timestamptz default now());
create table attempts (user_id uuid references auth.users on delete cascade, set_id uuid references sets on delete cascade, answers jsonb not null default '{}', score int, total int, submitted boolean not null default false, updated_at timestamptz default now(), primary key (user_id, set_id));
create table completions (user_id uuid references auth.users on delete cascade, set_id uuid references sets on delete cascade, submitted_at timestamptz default now(), primary key (user_id, set_id));

create function is_admin() returns boolean language sql security definer set search_path=public stable as
$$ select exists (select 1 from admins where email = auth.jwt()->>'email') $$;

alter table profiles enable row level security;
alter table admins enable row level security;
alter table sets enable row level security;
alter table attempts enable row level security;
alter table completions enable row level security;

-- profiles: you manage your own name; admin can read all names
create policy "profiles read" on profiles for select using (id = auth.uid() or is_admin());
create policy "profiles insert" on profiles for insert with check (id = auth.uid());
create policy "profiles update" on profiles for update using (id = auth.uid());

-- sets: any signed-in user reads; only admin writes
create policy "sets read" on sets for select using (auth.uid() is not null);
create policy "sets admin write" on sets for all using (is_admin()) with check (is_admin());

-- attempts: ONLY the owner can see them (admin cannot). Drafts only; final submit goes through the function below.
create policy "attempts read own" on attempts for select using (user_id = auth.uid());
create policy "attempts draft insert" on attempts for insert with check (user_id = auth.uid() and submitted = false);
create policy "attempts draft update" on attempts for update using (user_id = auth.uid() and submitted = false) with check (user_id = auth.uid() and submitted = false);

-- completions: you see yours, admin sees all. No insert policy: only submit_attempt() can add rows.
create policy "completions read" on completions for select using (user_id = auth.uid() or is_admin());

create function submit_attempt(p_set uuid, p_answers jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
declare s sets%rowtype; sc int := 0; i int := 0; q jsonb;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into s from sets where id = p_set;
  if not found then raise exception 'No such set'; end if;
  if now() > s.deadline then raise exception 'The deadline has passed'; end if;
  if exists (select 1 from completions where user_id = auth.uid() and set_id = p_set) then raise exception 'Already submitted'; end if;
  for q in select * from jsonb_array_elements(s.questions) loop
    if (p_answers ->> i::text) is not null and (p_answers ->> i::text)::int = (q ->> 'answer')::int then sc := sc + 1; end if;
    i := i + 1;
  end loop;
  insert into attempts (user_id, set_id, answers, score, total, submitted) values (auth.uid(), p_set, p_answers, sc, i, true)
    on conflict (user_id, set_id) do update set answers = excluded.answers, score = excluded.score, total = excluded.total, submitted = true, updated_at = now();
  insert into completions (user_id, set_id) values (auth.uid(), p_set);
  return jsonb_build_object('score', sc, 'total', i);
end $$;

-- Make yourself admin (replace with YOUR Google email):
insert into admins (email) values ('suthishkumar100@gmail.com');
