-- SCOO: keeps the Free plan project from pausing for inactivity. Supabase pauses a project with too few database
-- requests over a week; a scheduled job (.github/workflows/keep-alive.yml) calls this once a day.
-- It reads nothing and changes nothing.
create or replace function public.keep_alive() returns timestamptz
language sql stable set search_path = public as $$
    select now()
$$;
revoke all on function public.keep_alive() from public;
grant execute on function public.keep_alive() to anon, authenticated;
