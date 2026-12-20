-- SCOO: an operator is no longer just a tester. `is_tester` also gives test conveniences (50 bottles a day, 1-minute
-- delivery, more friend-code tries), so adding a beta tester would have let them read reported letters and suspend
-- people. Operator rights now come from `is_operator` alone. Users cannot change it: profiles' UPDATE grant covers
-- only district, hero and nickname. Make someone an operator in the SQL Editor:
--   update public.profiles set is_operator = true where id = '<account id>';
alter table public.profiles add column if not exists is_operator boolean not null default false;

-- Today's only tester is the operator: carry them over (before anyone else becomes a tester).
update public.profiles set is_operator = true where is_tester and not is_operator;

create or replace function public.am_i_operator()
returns boolean
language sql stable security definer set search_path = public
as $$ select coalesce((select is_operator from public.profiles where id = auth.uid()), false) $$;
