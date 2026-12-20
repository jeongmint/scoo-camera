-- SCOO: friend activity (지금 뭐 하고 있는지). Applied to the project on 2026-12-20 (version 20261220113044).
-- The Apple Watch recognizes lying · sitting · standing · walking · running · cycling · vehicle, the iPhone uploads it
-- next to the rounded presence row, and friends read it with friends_nearby_v2. Only the current state is kept (no
-- history); stop_presence deletes it with the position, and the 30-minute cut-off of friends_nearby applies.

alter table public.friend_presence
  add column if not exists activity text
    check (activity in ('lying','sitting','standing','walking','running','cycling','vehicle','unknown')),
  add column if not exists activity_since timestamptz,
  add column if not exists confidence real
    check (confidence is null or (confidence >= 0 and confidence <= 1));

-- My current state. Only updates an existing presence row: nothing is shared unless my position is shared.
-- activity_since moves only when the state changes, so friends see "12분째".
create or replace function public.share_activity(p_activity text, p_confidence real default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare me uuid := auth.uid();
begin
    if me is null then raise exception 'not signed in'; end if;
    update public.friend_presence
       set activity_since = case when activity is distinct from p_activity then now() else activity_since end,
           activity       = p_activity,
           confidence     = p_confidence
     where user_id = me;
end;
$$;

-- friends_nearby plus the state. Same rules: accepted friends, not blocked, updated in the last 30 minutes.
create or replace function public.friends_nearby_v2()
returns table (
    user_id uuid, nickname text, hero text,
    lat double precision, lng double precision, updated_at timestamptz,
    activity text, activity_since timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
    select p.user_id, pr.nickname, pr.hero, p.lat, p.lng, p.updated_at,
           p.activity, p.activity_since
      from public.friend_presence p
      join public.profiles pr on pr.id = p.user_id
     where p.user_id <> auth.uid()
       and p.updated_at > now() - interval '30 minutes'
       and public.are_friends(auth.uid(), p.user_id)
       and not public.is_blocked(auth.uid(), p.user_id)
$$;

revoke execute on function public.share_activity(text, real) from public, anon;
revoke execute on function public.friends_nearby_v2() from public, anon;
grant  execute on function public.share_activity(text, real) to authenticated;
grant  execute on function public.friends_nearby_v2() to authenticated;
