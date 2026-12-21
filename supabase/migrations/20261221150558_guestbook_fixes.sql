-- SCOO: 지도 방명록 fixes from review.
-- 1. A reported photo's file stays until the report is handled: the owner can no longer delete or overwrite it,
--    and guestbook_unshare does not hand its path back for deletion (the sweep keeps reported files anyway).
-- 2. A photo an operator took down cannot be shared again under the same id.
-- 3. A photo id belongs to the first account that shared it (guestbook_ids), so a friend who saw the id cannot
--    claim it after the owner unshares.
-- 4. The 50-a-day limit counts first shares in guestbook_ids, which unsharing does not delete.

create table if not exists public.guestbook_ids (
    id          uuid primary key,
    owner       uuid not null references auth.users (id) on delete cascade,
    created_at  timestamptz not null default now()
);
create index if not exists guestbook_ids_owner on public.guestbook_ids (owner, created_at);
alter table public.guestbook_ids enable row level security;
revoke all on public.guestbook_ids from anon, authenticated;
insert into public.guestbook_ids (id, owner, created_at)
select id, owner, created_at from public.guestbook_photos
on conflict (id) do nothing;

drop policy if exists "guestbook: replace own" on storage.objects;
create policy "guestbook: replace own" on storage.objects for update to authenticated
    using (bucket_id = 'guestbook' and (storage.foldername(name))[1] = (select auth.uid())::text
           and not public.is_reported_photo('guestbook/' || name));
drop policy if exists "guestbook: delete own" on storage.objects;
create policy "guestbook: delete own" on storage.objects for delete to authenticated
    using (bucket_id = 'guestbook' and (storage.foldername(name))[1] = (select auth.uid())::text
           and not public.is_reported_photo('guestbook/' || name));

create or replace function public.guestbook_share(p_id uuid, p_taken_at timestamptz, p_day date,
                                                  p_lat double precision, p_lng double precision)
returns void
language plpgsql security definer set search_path = public as $$
declare
    me     uuid := auth.uid();
    file   text := auth.uid()::text || '/' || p_id::text || '.jpg';
    first  uuid;
    today  integer;
begin
    if me is null then raise exception 'not signed in'; end if;
    perform public.assert_not_suspended(me);
    perform pg_advisory_xact_lock(hashtextextended('guestbook_share:' || me::text, 0));
    select owner into first from public.guestbook_ids where id = p_id;
    if first is not null and first <> me then
        raise exception 'not yours' using errcode = 'P0004';
    end if;
    if exists (select 1 from public.reports
                where guestbook_photo = p_id and guestbook_comment is null and status in ('removed', 'suspended')) then
        raise exception 'taken down' using errcode = 'P0008';
    end if;
    if not exists (select 1 from storage.objects where bucket_id = 'guestbook' and name = file) then
        raise exception 'photo not found' using errcode = 'P0006';
    end if;
    if first is null then
        select count(*) into today from public.guestbook_ids where owner = me and created_at > now() - interval '1 day';
        if today >= 50 then raise exception 'photo limit reached' using errcode = 'P0007'; end if;
        insert into public.guestbook_ids (id, owner) values (p_id, me);
    end if;
    insert into public.guestbook_photos (id, owner, taken_at, day, lat, lng, path)
    values (p_id, me, p_taken_at, p_day,
            round(p_lat::numeric, 3)::double precision, round(p_lng::numeric, 3)::double precision, file)
    on conflict (id) do update
       set taken_at = excluded.taken_at, day = excluded.day, lat = excluded.lat, lng = excluded.lng;
end;
$$;

-- 나만 보기 again. Returns the file for the app to delete, or null when there is none or it was reported (kept for
-- the operator; the sweep deletes it once the report record is gone).
create or replace function public.guestbook_unshare(p_id uuid) returns text
language sql security definer set search_path = public as $$
    with gone as (
        delete from public.guestbook_photos where id = p_id and owner = auth.uid() returning path
    )
    select path from gone where not public.is_reported_photo('guestbook/' || path)
$$;

revoke all on function public.guestbook_share(uuid, timestamptz, date, double precision, double precision) from public, anon;
revoke all on function public.guestbook_unshare(uuid) from public, anon;
grant execute on function public.guestbook_share(uuid, timestamptz, date, double precision, double precision) to authenticated;
grant execute on function public.guestbook_unshare(uuid) to authenticated;
