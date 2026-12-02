-- SCOO: tell a sea reward apart from other settled bottles, so the phone can (re)apply it exactly once.
-- `settled` is also set when my bottle's partner was already settled (my one thing back is that bottle),
-- so it alone cannot say "the sea owes this sender a new character". `sea_reward` is set only by settle_bottle.

alter table public.bottles add column if not exists sea_reward boolean not null default false;

-- Same columns as before, `sea_reward` added at the end (only for my own bottles).
create or replace view public.my_bottles with (security_invoker = true) as
select
    id,
    case when sender = auth.uid() then 'outgoing' else 'incoming' end as direction,
    parent_a, parent_b, origin, wants_news, sent_at, matched_at, arrives_at, opened,
    (sender = auth.uid() and settled) as settled,
    (sender = auth.uid() and sea_reward) as sea_reward
from public.bottles
where sender = auth.uid() or receiver = auth.uid();
grant select on public.my_bottles to authenticated;

create or replace function public.settle_bottle(p_id uuid, p_fast boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare
    me uuid := auth.uid();
    tester boolean;
    travel interval;
    changed integer;
begin
    if me is null then raise exception 'not signed in'; end if;
    select coalesce(is_tester, false) into tester from public.profiles where id = me;
    travel := case when p_fast and tester then interval '1 minute' else interval '1 day' end;
    update public.bottles set settled = true, sea_reward = true
     where id = p_id and sender = me and receiver is null and not settled and sent_at <= now() - travel;
    get diagnostics changed = row_count;
    return changed = 1;
end;
$$;

revoke all on function public.settle_bottle(uuid, boolean) from public, anon;
grant execute on function public.settle_bottle(uuid, boolean) to authenticated;
