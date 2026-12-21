-- SCOO: 내 상태 공유 without an Apple Watch.
-- Applied to the project on 2026-12-21 (version 20261221045145); this file is the SQL as applied.
-- The watch sends its state every 5 minutes, so a state lasts 30 minutes after its last refresh. On an iPhone with no
-- watch the user picks the state by hand (p_manual), and it is sent once: it lasts 2 hours, then disappears unless
-- picked again. Friends see that it was picked by hand (activity_manual), so an old "뛰는 중" is not taken as live.
-- Each state now carries the time it stops counting (activity_fresh_until) instead of every check working it out
-- from activity_at. Everything else (positions, 주변 친구 보기, the sharing time) is as in 20261220130820.

alter table public.friend_presence
  add column if not exists activity_manual      boolean not null default false,
  add column if not exists activity_fresh_until timestamptz;

update public.friend_presence
   set activity_fresh_until = activity_at + interval '30 minutes'
 where activity_at is not null and activity_fresh_until is null;

-- 주변 친구 보기 (camera). The tidy-up spares rows whose position or state still counts.
create or replace function public.share_presence(p_lat double precision, p_lng double precision) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
    if me is null then raise exception 'not signed in'; end if;
    insert into public.friend_presence (user_id, lat, lng, updated_at, radar_at)
    values (me, round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, now(), now())
    on conflict (user_id) do update set lat = excluded.lat, lng = excluded.lng, updated_at = now(), radar_at = now();
    delete from public.friend_presence
     where updated_at < now() - interval '30 minutes'
       and (activity_fresh_until is null or activity_fresh_until < now());
end;
$$;

-- 주변 친구 보기 off. Keeps the row (and its position) while 내 상태 공유 still counts.
create or replace function public.stop_presence() returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
    if me is null then return; end if;
    update public.friend_presence set radar_at = null where user_id = me;
    delete from public.friend_presence
     where user_id = me
       and not (activity is not null and activity_fresh_until > now()
                and (activity_until is null or activity_until > now()));
end;
$$;

-- 내 상태 공유. p_manual: picked by hand on the iPhone (lasts 2 hours) rather than sent by the watch (30 minutes).
-- Builds that do not send p_manual keep the watch behavior.
drop function if exists public.share_status(text, real, double precision, double precision, timestamptz);
create function public.share_status(
    p_activity text, p_confidence real default null,
    p_lat double precision default null, p_lng double precision default null,
    p_until timestamptz default null, p_manual boolean default false)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
    if me is null then raise exception 'not signed in'; end if;
    if p_lat is not null and p_lng is not null then
        insert into public.friend_presence (user_id, lat, lng, updated_at)
        values (me, round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, now())
        on conflict (user_id) do update set lat = excluded.lat, lng = excluded.lng, updated_at = now();
    end if;
    update public.friend_presence
       set activity_since       = case when activity is distinct from p_activity then now() else activity_since end,
           activity             = p_activity,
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
           activity_manual = false, activity_fresh_until = null
     where user_id = me;
    delete from public.friend_presence
     where user_id = me and (radar_at is null or radar_at < now() - interval '30 minutes');
end;
$$;

-- The map guestbook: friends whose state still counts and is inside its sharing time, and whether it was picked by
-- hand. A new column changes the result type, so the function is made again (older builds ignore the extra column).
drop function if exists public.friends_nearby_v2();
create function public.friends_nearby_v2()
returns table (
    user_id uuid, nickname text, hero text,
    lat double precision, lng double precision, updated_at timestamptz,
    activity text, activity_since timestamptz, activity_manual boolean
)
language sql stable security definer set search_path = '' as $$
    select p.user_id, pr.nickname, pr.hero, p.lat, p.lng, p.updated_at,
           p.activity, p.activity_since, p.activity_manual
      from public.friend_presence p
      join public.profiles pr on pr.id = p.user_id
     where p.user_id <> auth.uid()
       and p.activity is not null
       and p.activity_fresh_until > now()
       and (p.activity_until is null or p.activity_until > now())
       and public.are_friends(auth.uid(), p.user_id)
       and not public.is_blocked(auth.uid(), p.user_id)
$$;

revoke execute on function public.share_status(text, real, double precision, double precision, timestamptz, boolean) from public, anon;
revoke execute on function public.friends_nearby_v2() from public, anon;
grant  execute on function public.share_status(text, real, double precision, double precision, timestamptz, boolean) to authenticated;
grant  execute on function public.friends_nearby_v2() to authenticated;
