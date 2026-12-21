-- Applied to the project on 2026-12-21 (version 20261221051731); this file is the SQL as applied.
-- SCOO: "운동 중" for 내 상태 공유.
-- While a workout runs on the Apple Watch that is not walking, running, hiking or cycling (those keep their own
-- states), the watch sends activity 'exercising' and the workout's name (activity_detail: 'swim', 'yoga', …), so
-- friends see "운동 중 · 수영 · 12분째" instead of a posture guessed from a swimming arm. Only the kind of workout is
-- shared: heart rate, distance and the rest stay on the watch and in Health.
-- Builds without exercising read it as an unknown value (the friend shows as "이 근처에 있어요"); builds that do not
-- send p_detail keep working.

alter table public.friend_presence drop constraint if exists friend_presence_activity_check;
alter table public.friend_presence add constraint friend_presence_activity_check
    check (activity in ('lying','sitting','standing','walking','running','cycling','vehicle','exercising','unknown'));

alter table public.friend_presence
  add column if not exists activity_detail text
    check (activity_detail is null or activity_detail ~ '^[a-z]{1,20}$');

-- 내 상태 공유. p_detail is kept only with 'exercising'; a new workout moves activity_since like a new state.
drop function if exists public.share_status(text, real, double precision, double precision, timestamptz, boolean);
create function public.share_status(
    p_activity text, p_confidence real default null,
    p_lat double precision default null, p_lng double precision default null,
    p_until timestamptz default null, p_manual boolean default false, p_detail text default null)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
    me uuid := auth.uid();
    detail text := case when p_activity = 'exercising' then p_detail end;
begin
    if me is null then raise exception 'not signed in'; end if;
    if p_lat is not null and p_lng is not null then
        insert into public.friend_presence (user_id, lat, lng, updated_at)
        values (me, round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, now())
        on conflict (user_id) do update set lat = excluded.lat, lng = excluded.lng, updated_at = now();
    end if;
    update public.friend_presence
       set activity_since       = case when activity is distinct from p_activity or activity_detail is distinct from detail
                                       then now() else activity_since end,
           activity             = p_activity,
           activity_detail      = detail,
           confidence           = p_confidence,
           activity_at          = now(),
           activity_until       = p_until,
           activity_manual      = coalesce(p_manual, false),
           activity_fresh_until = now() + case when coalesce(p_manual, false) then interval '2 hours'
                                               else interval '30 minutes' end
     where user_id = me;
    return found;
end;
$$;

-- 내 상태 공유 off. Keeps the row while 주변 친구 보기 is still on.
create or replace function public.stop_status() returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
    if me is null then return; end if;
    update public.friend_presence
       set activity = null, activity_since = null, confidence = null, activity_at = null, activity_until = null,
           activity_manual = false, activity_fresh_until = null, activity_detail = null
     where user_id = me;
    delete from public.friend_presence
     where user_id = me and (radar_at is null or radar_at < now() - interval '30 minutes');
end;
$$;

-- The map guestbook, now with the workout's name. A new column changes the result type, so the function is made
-- again (older builds ignore the extra column).
drop function if exists public.friends_nearby_v2();
create function public.friends_nearby_v2()
returns table (
    user_id uuid, nickname text, hero text,
    lat double precision, lng double precision, updated_at timestamptz,
    activity text, activity_since timestamptz, activity_manual boolean, activity_detail text
)
language sql stable security definer set search_path = '' as $$
    select p.user_id, pr.nickname, pr.hero, p.lat, p.lng, p.updated_at,
           p.activity, p.activity_since, p.activity_manual, p.activity_detail
      from public.friend_presence p
      join public.profiles pr on pr.id = p.user_id
     where p.user_id <> auth.uid()
       and p.activity is not null
       and p.activity_fresh_until > now()
       and (p.activity_until is null or p.activity_until > now())
       and public.are_friends(auth.uid(), p.user_id)
       and not public.is_blocked(auth.uid(), p.user_id)
$$;

revoke execute on function public.share_status(text, real, double precision, double precision, timestamptz, boolean, text) from public, anon;
revoke execute on function public.friends_nearby_v2() from public, anon;
grant  execute on function public.share_status(text, real, double precision, double precision, timestamptz, boolean, text) to authenticated;
grant  execute on function public.friends_nearby_v2() to authenticated;
