-- Run this once in Supabase SQL Editor to allow submissions after a set deadline.
create or replace function submit_attempt(p_set uuid, p_answers jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
declare s sets%rowtype; sc int := 0; i int := 0; q jsonb;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  select * into s from sets where id = p_set;
  if not found then raise exception 'No such set'; end if;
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
