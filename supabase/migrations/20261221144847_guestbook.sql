-- SCOO: 지도 방명록, with friends.
-- A photo in the map guestbook stays on the phone unless its owner chooses 친구 공개 for it. A shared photo is uploaded
-- to the private `guestbook` bucket and listed here with its day and its place rounded to about 100 m (3 decimals),
-- so friends see roughly where, never the exact spot. Accepted friends who have not blocked each other can see it,
-- react (a few emoji) and leave a comment. Turning it back to 나만 보기 deletes the row, its reactions and comments;
-- the file goes with the app's delete, or with the daily sweep (`letter-photo-sweep` also sweeps this bucket).
-- Everything goes through the functions below; the tables have no policies.

-- ---------------------------------------------------------------------------
-- Storage
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('guestbook', 'guestbook', false, 2097152, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 2097152, allowed_mime_types = array['image/jpeg'];

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.guestbook_photos (
    -- the photo's id on its owner's phone
    id          uuid primary key,
    owner       uuid not null references auth.users (id) on delete cascade,
    taken_at    timestamptz not null,
    -- the owner's local day the photo belongs to (the map shows one day at a time)
    day         date not null,
    lat         double precision not null check (lat between -90 and 90),
    lng         double precision not null check (lng between -180 and 180),
    path        text not null unique check (path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),
    created_at  timestamptz not null default now()
);
create index if not exists guestbook_photos_day on public.guestbook_photos (day, owner);
create index if not exists guestbook_photos_owner on public.guestbook_photos (owner, created_at);

create table if not exists public.guestbook_reactions (
    photo_id    uuid not null references public.guestbook_photos (id) on delete cascade,
    user_id     uuid not null references auth.users (id) on delete cascade,
    emoji       text not null check (emoji in ('💚', '🥺', '📸', '😍', '😂', '👍', '🔥', '🎉')),
    created_at  timestamptz not null default now(),
    primary key (photo_id, user_id, emoji)
);
create index if not exists guestbook_reactions_user on public.guestbook_reactions (user_id);

create table if not exists public.guestbook_comments (
    id          bigint generated always as identity primary key,
    photo_id    uuid not null references public.guestbook_photos (id) on delete cascade,
    author      uuid not null references auth.users (id) on delete cascade,
    body        text not null check (char_length(body) between 1 and 200),
    created_at  timestamptz not null default now()
);
create index if not exists guestbook_comments_photo on public.guestbook_comments (photo_id, created_at);
create index if not exists guestbook_comments_author on public.guestbook_comments (author, created_at);

alter table public.guestbook_photos enable row level security;
alter table public.guestbook_reactions enable row level security;
alter table public.guestbook_comments enable row level security;
revoke all on public.guestbook_photos, public.guestbook_reactions, public.guestbook_comments from anon, authenticated;

-- Reports of a shared photo or a comment (operators remove them with resolve_report).
alter table public.reports add column if not exists guestbook_photo uuid;
alter table public.reports add column if not exists guestbook_comment bigint;

-- ---------------------------------------------------------------------------
-- Who sees what
-- ---------------------------------------------------------------------------
-- Me, or an accepted friend neither of us has blocked.
create or replace function public.guestbook_can_see(p_owner uuid) returns boolean
language sql stable security definer set search_path = public as $$
    select p_owner = auth.uid()
        or (public.are_friends(auth.uid(), p_owner) and not public.is_blocked(auth.uid(), p_owner))
$$;
revoke all on function public.guestbook_can_see(uuid) from public, anon, authenticated;

-- Whether a guestbook file is a shared photo the caller may see.
create or replace function public.guestbook_file_for_me(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
    select exists (select 1 from public.guestbook_photos g where g.path = p_name and public.guestbook_can_see(g.owner))
$$;
revoke all on function public.guestbook_file_for_me(text) from public, anon;
grant execute on function public.guestbook_file_for_me(text) to authenticated;

drop policy if exists "guestbook: upload own" on storage.objects;
create policy "guestbook: upload own" on storage.objects for insert to authenticated
    with check (bucket_id = 'guestbook' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "guestbook: replace own" on storage.objects;
create policy "guestbook: replace own" on storage.objects for update to authenticated
    using (bucket_id = 'guestbook' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "guestbook: read own or shared with me" on storage.objects;
create policy "guestbook: read own or shared with me" on storage.objects for select to authenticated
    using (bucket_id = 'guestbook' and (
        (storage.foldername(name))[1] = (select auth.uid())::text
        or public.guestbook_file_for_me(name)
        or (public.am_i_operator() and public.is_reported_photo('guestbook/' || name))
    ));
drop policy if exists "guestbook: delete own" on storage.objects;
create policy "guestbook: delete own" on storage.objects for delete to authenticated
    using (bucket_id = 'guestbook' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- ---------------------------------------------------------------------------
-- My photos
-- ---------------------------------------------------------------------------
-- 친구 공개: after uploading `<me>/<id>.jpg`, list it (or update its day and place). The place is rounded here.
-- At most 50 new photos a day.
create or replace function public.guestbook_share(p_id uuid, p_taken_at timestamptz, p_day date,
                                                  p_lat double precision, p_lng double precision)
returns void
language plpgsql security definer set search_path = public as $$
declare
    me     uuid := auth.uid();
    file   text := auth.uid()::text || '/' || p_id::text || '.jpg';
    today  integer;
begin
    if me is null then raise exception 'not signed in'; end if;
    perform public.assert_not_suspended(me);
    perform pg_advisory_xact_lock(hashtextextended('guestbook_share:' || me::text, 0));
    if exists (select 1 from public.guestbook_photos where id = p_id and owner <> me) then
        raise exception 'not yours' using errcode = 'P0004';
    end if;
    if not exists (select 1 from storage.objects where bucket_id = 'guestbook' and name = file) then
        raise exception 'photo not found' using errcode = 'P0006';
    end if;
    if not exists (select 1 from public.guestbook_photos where id = p_id) then
        select count(*) into today from public.guestbook_photos where owner = me and created_at > now() - interval '1 day';
        if today >= 50 then raise exception 'photo limit reached' using errcode = 'P0007'; end if;
    end if;
    insert into public.guestbook_photos (id, owner, taken_at, day, lat, lng, path)
    values (p_id, me, p_taken_at, p_day,
            round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, file)
    on conflict (id) do update
       set taken_at = excluded.taken_at, day = excluded.day, lat = excluded.lat, lng = excluded.lng;
end;
$$;

-- 나만 보기 again: the photo, its reactions and comments leave the server. Returns the file to delete (or null).
create or replace function public.guestbook_unshare(p_id uuid) returns text
language sql security definer set search_path = public as $$
    delete from public.guestbook_photos where id = p_id and owner = auth.uid() returning path
$$;

-- The pin was moved on the map (rounded like the rest).
create or replace function public.guestbook_move(p_id uuid, p_lat double precision, p_lng double precision)
returns boolean
language sql security definer set search_path = public as $$
    update public.guestbook_photos
       set lat = round(p_lat::numeric, 3)::double precision, lng = round(p_lng::numeric, 3)::double precision
     where id = p_id and owner = auth.uid()
    returning true
$$;

-- My shared photos' ids, so a reinstalled phone knows which ones are 친구 공개.
create or replace function public.guestbook_my_shared() returns table (id uuid)
language sql stable security definer set search_path = public as $$
    select g.id from public.guestbook_photos g where g.owner = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- A day on the map
-- ---------------------------------------------------------------------------
-- My shared photos and my friends' for one day, with how many reactions and comments each has.
create or replace function public.guestbook_day(p_day date)
returns table (id uuid, owner uuid, nickname text, hero text, mine boolean, taken_at timestamptz,
               lat double precision, lng double precision, path text, reactions integer, comments integer)
language sql stable security definer set search_path = public as $$
    select g.id, g.owner, pr.nickname, pr.hero, g.owner = auth.uid(), g.taken_at, g.lat, g.lng, g.path,
           (select count(*)::int from public.guestbook_reactions r where r.photo_id = g.id),
           (select count(*)::int from public.guestbook_comments c
             where c.photo_id = g.id and not public.is_blocked(auth.uid(), c.author))
      from public.guestbook_photos g
      join public.profiles pr on pr.id = g.owner
     where g.day = p_day and auth.uid() is not null and public.guestbook_can_see(g.owner)
     order by g.taken_at
$$;

-- Days around p_day (inclusive, at most 62) that have photos to show, for the date arrows.
create or replace function public.guestbook_days(p_from date, p_to date) returns table (day date)
language sql stable security definer set search_path = public as $$
    select distinct g.day from public.guestbook_photos g
     where g.day between p_from and least(p_to, p_from + 61)
       and auth.uid() is not null and public.guestbook_can_see(g.owner)
     order by 1
$$;

-- ---------------------------------------------------------------------------
-- Reactions and comments
-- ---------------------------------------------------------------------------
create or replace function public.guestbook_photo_reactions(p_id uuid)
returns table (emoji text, count integer, mine boolean)
language sql stable security definer set search_path = public as $$
    select r.emoji, count(*)::int, bool_or(r.user_id = auth.uid())
      from public.guestbook_reactions r
      join public.guestbook_photos g on g.id = r.photo_id
     where r.photo_id = p_id and public.guestbook_can_see(g.owner)
       and not public.is_blocked(auth.uid(), r.user_id)
     group by r.emoji
     order by min(r.created_at)
$$;

create or replace function public.guestbook_react(p_id uuid, p_emoji text, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); photo_owner uuid;
begin
    if me is null then raise exception 'not signed in'; end if;
    select owner into photo_owner from public.guestbook_photos where id = p_id;
    if photo_owner is null or not public.guestbook_can_see(photo_owner) then return false; end if;
    if p_on then
        perform public.assert_not_suspended(me);
        insert into public.guestbook_reactions (photo_id, user_id, emoji) values (p_id, me, p_emoji)
        on conflict do nothing;
    else
        delete from public.guestbook_reactions where photo_id = p_id and user_id = me and emoji = p_emoji;
    end if;
    return true;
end;
$$;

create or replace function public.guestbook_photo_comments(p_id uuid)
returns table (id bigint, author uuid, nickname text, hero text, body text, created_at timestamptz,
               mine boolean, can_delete boolean)
language sql stable security definer set search_path = public as $$
    select c.id, c.author, pr.nickname, pr.hero, c.body, c.created_at,
           c.author = auth.uid(), c.author = auth.uid() or g.owner = auth.uid()
      from public.guestbook_comments c
      join public.guestbook_photos g on g.id = c.photo_id
      join public.profiles pr on pr.id = c.author
     where c.photo_id = p_id and public.guestbook_can_see(g.owner)
       and not public.is_blocked(auth.uid(), c.author)
     order by c.created_at
$$;

-- One line on a photo. 10 a minute and 200 a day per account.
create or replace function public.guestbook_comment(p_id uuid, p_body text) returns bigint
language plpgsql security definer set search_path = public as $$
declare
    me          uuid := auth.uid();
    photo_owner uuid;
    line        text := nullif(trim(p_body), '');
    recent      integer;
    new_id      bigint;
begin
    if me is null then raise exception 'not signed in'; end if;
    perform public.assert_not_suspended(me);
    if line is null then raise exception 'empty' using errcode = '22023'; end if;
    select owner into photo_owner from public.guestbook_photos where id = p_id;
    if photo_owner is null or not public.guestbook_can_see(photo_owner) then
        raise exception 'not friends' using errcode = 'P0004';
    end if;
    perform pg_advisory_xact_lock(hashtextextended('guestbook_comment:' || me::text, 0));
    select count(*) into recent from public.guestbook_comments where author = me and created_at > now() - interval '1 minute';
    if recent >= 10 then raise exception 'slow down' using errcode = 'P0005'; end if;
    select count(*) into recent from public.guestbook_comments where author = me and created_at > now() - interval '1 day';
    if recent >= 200 then raise exception 'slow down' using errcode = 'P0005'; end if;
    insert into public.guestbook_comments (photo_id, author, body) values (p_id, me, left(line, 200))
    returning id into new_id;
    return new_id;
end;
$$;

-- The author, or the photo's owner, can take a comment down.
create or replace function public.guestbook_delete_comment(p_id bigint) returns boolean
language sql security definer set search_path = public as $$
    delete from public.guestbook_comments c
     using public.guestbook_photos g
     where c.id = p_id and g.id = c.photo_id and auth.uid() in (c.author, g.owner)
    returning true
$$;

-- Report a friend's shared photo (p_comment null) or a comment on a photo I can see. p_block also blocks them.
create or replace function public.guestbook_report(p_photo uuid, p_comment bigint, p_reason text, p_block boolean)
returns boolean
language plpgsql security definer set search_path = public as $$
declare
    me    uuid := auth.uid();
    photo public.guestbook_photos%rowtype;
    who   uuid;
    line  text;
begin
    if me is null then raise exception 'not signed in'; end if;
    select * into photo from public.guestbook_photos where id = p_photo;
    if not found or not public.guestbook_can_see(photo.owner) then return false; end if;
    if p_comment is null then
        who := photo.owner;
    else
        select author, body into who, line from public.guestbook_comments where id = p_comment and photo_id = p_photo;
        if who is null then return false; end if;
    end if;
    if who = me then return false; end if;
    insert into public.reports (reporter, reported, photo, body, reason, guestbook_photo, guestbook_comment)
    values (me, who, case when p_comment is null then 'guestbook/' || photo.path end, line,
            left(nullif(trim(p_reason), ''), 300), p_photo, p_comment);
    if p_block then perform public.block_user(who); end if;
    return true;
end;
$$;

-- A comment on my photo → me (not my own comments).
create or replace function public.push_on_guestbook_comment() returns trigger
language plpgsql security definer set search_path = public as $$
declare photo_owner uuid;
begin
    select owner into photo_owner from public.guestbook_photos where id = new.photo_id;
    if photo_owner is not null and photo_owner <> new.author then
        perform public.queue_push(photo_owner, '지도 방명록',
            public.display_name(new.author) || ' 님이 사진에 한 줄 남겼어요', 'guestbook');
    end if;
    return new;
end;
$$;
revoke all on function public.push_on_guestbook_comment() from public, anon, authenticated;
drop trigger if exists push_on_guestbook_comment on public.guestbook_comments;
create trigger push_on_guestbook_comment after insert on public.guestbook_comments
    for each row execute function public.push_on_guestbook_comment();

-- ---------------------------------------------------------------------------
-- Operators and cleanup
-- ---------------------------------------------------------------------------
-- resolve_report as of 2026-12-21, plus: 'remove' / 'suspend' also delete a reported guestbook photo or comment,
-- and close the other open reports of the same one.
create or replace function public.resolve_report(p_id bigint, p_action text, p_note text default null, p_days int default 7)
returns boolean
language plpgsql security definer set search_path = public as $$
declare
    rep public.reports%rowtype;
    outcome text;
begin
    if not public.am_i_operator() then raise exception 'operators only' using errcode = '42501'; end if;
    outcome := case p_action when 'dismiss' then 'dismissed' when 'remove' then 'removed' when 'suspend' then 'suspended' end;
    if outcome is null then raise exception 'unknown action' using errcode = '22023'; end if;
    select * into rep from public.reports where id = p_id for update;
    if not found then return false; end if;
    if p_action in ('remove', 'suspend') then
        if rep.message_id is not null then delete from public.messages where id = rep.message_id; end if;
        if rep.guestbook_comment is not null then
            delete from public.guestbook_comments where id = rep.guestbook_comment;
        elsif rep.guestbook_photo is not null then
            delete from public.guestbook_photos where id = rep.guestbook_photo;
        end if;
    end if;
    if p_action = 'suspend' and rep.reported is not null then
        update public.profiles
           set suspended_until = greatest(coalesce(suspended_until, now()), now())
                                 + make_interval(days => greatest(1, least(coalesce(p_days, 7), 365)))
         where id = rep.reported;
    end if;
    update public.reports
       set status = outcome, action_note = left(nullif(trim(p_note), ''), 300), reviewed_by = auth.uid(), reviewed_at = now()
     where id = p_id
        or (status = 'open' and (
               (rep.message_id is not null and message_id = rep.message_id)
            or (rep.guestbook_comment is not null and guestbook_comment = rep.guestbook_comment)
            or (rep.guestbook_comment is null and rep.guestbook_photo is not null
                and guestbook_comment is null and guestbook_photo = rep.guestbook_photo)));
    return true;
end;
$$;

-- Guestbook files no shared photo or report refers to any more (unshared, removed, or the account is gone).
create or replace function public.stale_guestbook_photos(p_limit integer default 500) returns setof text
language sql stable security definer set search_path = public as $$
    select o.name
      from storage.objects o
     where o.bucket_id = 'guestbook'
       and o.created_at < now() - interval '1 day'
       and not exists (select 1 from public.guestbook_photos g where g.path = o.name)
       and not exists (select 1 from public.reports r where r.photo = 'guestbook/' || o.name)
     order by o.created_at
     limit greatest(1, least(coalesce(p_limit, 500), 1000))
$$;
revoke all on function public.stale_guestbook_photos(integer) from public, anon, authenticated;
grant execute on function public.stale_guestbook_photos(integer) to service_role;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
revoke all on function public.guestbook_share(uuid, timestamptz, date, double precision, double precision) from public, anon;
revoke all on function public.guestbook_unshare(uuid) from public, anon;
revoke all on function public.guestbook_move(uuid, double precision, double precision) from public, anon;
revoke all on function public.guestbook_my_shared() from public, anon;
revoke all on function public.guestbook_day(date) from public, anon;
revoke all on function public.guestbook_days(date, date) from public, anon;
revoke all on function public.guestbook_photo_reactions(uuid) from public, anon;
revoke all on function public.guestbook_react(uuid, text, boolean) from public, anon;
revoke all on function public.guestbook_photo_comments(uuid) from public, anon;
revoke all on function public.guestbook_comment(uuid, text) from public, anon;
revoke all on function public.guestbook_delete_comment(bigint) from public, anon;
revoke all on function public.guestbook_report(uuid, bigint, text, boolean) from public, anon;
revoke all on function public.resolve_report(bigint, text, text, int) from public, anon;
grant execute on function public.guestbook_share(uuid, timestamptz, date, double precision, double precision) to authenticated;
grant execute on function public.guestbook_unshare(uuid) to authenticated;
grant execute on function public.guestbook_move(uuid, double precision, double precision) to authenticated;
grant execute on function public.guestbook_my_shared() to authenticated;
grant execute on function public.guestbook_day(date) to authenticated;
grant execute on function public.guestbook_days(date, date) to authenticated;
grant execute on function public.guestbook_photo_reactions(uuid) to authenticated;
grant execute on function public.guestbook_react(uuid, text, boolean) to authenticated;
grant execute on function public.guestbook_photo_comments(uuid) to authenticated;
grant execute on function public.guestbook_comment(uuid, text) to authenticated;
grant execute on function public.guestbook_delete_comment(bigint) to authenticated;
grant execute on function public.guestbook_report(uuid, bigint, text, boolean) to authenticated;
grant execute on function public.resolve_report(bigint, text, text, int) to authenticated;
