-- SCOO: 내 상태 공유 and 주변 친구 보기 share one friend_presence row but now have separate lifetimes.
-- Applied to the project on 2026-12-20 (version 20261220130820); this file is the SQL as applied.
-- Fixes from the PR #73 review:
--   * The map guestbook (friends_nearby_v2) shows only friends who turned on 내 상태 공유 and refreshed it in the
--     last 30 minutes, not everyone who opened the camera with 주변 친구 보기.
--   * Turning one feature off no longer deletes the other's data (stop_presence / stop_status).
--   * A state stays alive on its own refresh time (activity_at), so a backgrounded phone that only sends the
--     state (no new position) keeps the friend on the map; the position keeps its own time (updated_at).
--   * The chosen sharing time (1시간 · 오늘까지) is enforced by the server (activity_until), not only by the app.
--   * share_status returns whether anything was stored (no row and no position → false), in one call.
-- Released apps only use share_presence / stop_presence / friends_nearby; those keep their behavior, except that
-- stop_presence leaves an active 내 상태 공유 in place.

alter table public.friend_presence
  add column if not exists activity_at    timestamptz,
  add column if not exists activity_until timestamptz,
  add column if not exists radar_at       timestamptz;

-- 주변 친구 보기 (camera). Same as before, plus radar_at; the tidy-up spares rows whose state is still fresh.
create or replace function public.share_presence(p_lat double precision, p_lng double precision) returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
    if me is null then raise exception 'not signed in'; end if;
    insert into public.friend_presence (user_id, lat, lng, updated_at, radar_at)
    values (me, round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, now(), now())
    on conflict (user_id) do update set lat = excluded.lat, lng = excluded.lng, updated_at = now(), radar_at = now();
    delete from public.friend_presence
     where greatest(updated_at, coalesce(activity_at, updated_at)) < now() - interval '30 minutes';
end;
$$;

-- 주변 친구 보기 off. Keeps the row (and its position) while 내 상태 공유 is still on.
create or replace function public.stop_presence() returns void
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
    if me is null then return; end if;
    update public.friend_presence set radar_at = null where user_id = me;
    delete from public.friend_presence
     where user_id = me
       and not (activity is not null and activity_at > now() - interval '30 minutes'
                and (activity_until is null or activity_until > now()));
end;
$$;

-- 내 상태 공유: the state, and the position when the phone has a fresh one. Returns false when nothing was stored
-- (no position yet). activity_since moves only when the state changes, so friends see "12분째".
create or replace function public.share_status(
    p_activity text, p_confidence real default null,
    p_lat double precision default null, p_lng double precision default null,
    p_until timestamptz default null)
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
       set activity_since = case when activity is distinct from p_activity then now() else activity_since end,
           activity       = p_activity,
           confidence     = p_confidence,
           activity_at    = now(),
           activity_until = p_until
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
       set activity = null, activity_since = null, confidence = null, activity_at = null, activity_until = null
     where user_id = me;
    delete from public.friend_presence
     where user_id = me and (radar_at is null or radar_at < now() - interval '30 minutes');
end;
$$;

-- The map guestbook: friends whose state is on, fresh and inside its sharing time. updated_at is the position's time.
create or replace function public.friends_nearby_v2()
returns table (
    user_id uuid, nickname text, hero text,
    lat double precision, lng double precision, updated_at timestamptz,
    activity text, activity_since timestamptz
)
language sql stable security definer set search_path = '' as $$
    select p.user_id, pr.nickname, pr.hero, p.lat, p.lng, p.updated_at,
           p.activity, p.activity_since
      from public.friend_presence p
      join public.profiles pr on pr.id = p.user_id
     where p.user_id <> auth.uid()
       and p.activity is not null
       and p.activity_at > now() - interval '30 minutes'
       and (p.activity_until is null or p.activity_until > now())
       and public.are_friends(auth.uid(), p.user_id)
       and not public.is_blocked(auth.uid(), p.user_id)
$$;

-- share_activity only ever shipped in unreleased builds; share_status replaces it.
drop function if exists public.share_activity(text, real);

revoke execute on function public.share_status(text, real, double precision, double precision, timestamptz) from public, anon;
revoke execute on function public.stop_status() from public, anon;
grant  execute on function public.share_status(text, real, double precision, double precision, timestamptz) to authenticated;
grant  execute on function public.stop_status() to authenticated;
