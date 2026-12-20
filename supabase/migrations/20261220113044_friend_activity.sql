-- SCOO: friends nearby with what they are doing (lying, sitting, walking, …). Applied to the server directly on
-- 2026-12-20 (version 20261220113044) before it was in this folder; copied here from the server as it was applied.
alter table public.friend_presence
  add column if not exists activity text
    check (activity in ('lying','sitting','standing','walking','running','cycling','vehicle','unknown')),
  add column if not exists activity_since timestamptz,
  add column if not exists confidence real
    check (confidence is null or (confidence >= 0 and confidence <= 1));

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
