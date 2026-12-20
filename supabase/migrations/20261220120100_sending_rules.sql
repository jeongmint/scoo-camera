-- SCOO: sending rules that had gaps.
-- 1. A suspended account could still send a bottle, accept a friend request it had received, or accept one by
--    entering the code of someone who had already asked (request_friend's update path). The insert triggers on
--    messages and friendships did not see those. Now the functions check first (`assert_not_suspended`).
-- 2. Two people who blocked each other could still be matched by bottles. The partner search now skips them.
-- 3. The daily bottle limit, 30 letters a minute and 50 letter photos a day were "count, then insert": two requests at
--    the same moment both got through. Each account's sends now wait for one another (a transaction lock per account).
-- Bodies are the server's as of 2026-12-20 with only these changes.

create or replace function public.assert_not_suspended(p_user uuid)
returns void
language plpgsql stable security definer set search_path = public
as $$
declare stop timestamptz;
begin
    select suspended_until into stop from public.profiles where id = p_user;
    if stop is not null and stop > now() then
        raise exception 'suspended until %', to_char(stop at time zone 'Asia/Seoul', 'YYYY-MM-DD')
              using errcode = 'P0001';
    end if;
end;
$$;
revoke execute on function public.assert_not_suspended(uuid) from public, anon, authenticated;

create or replace function public.send_bottle(p_parent_a text, p_parent_b text, p_origin text, p_wants_news boolean,
                                              p_fast boolean default false)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
    me          uuid := auth.uid();
    tester      boolean;
    sent_today  integer;
    travel      interval;
    mine        uuid;
    partner     public.bottles%rowtype;
begin
    if me is null then raise exception 'not signed in'; end if;
    perform public.assert_not_suspended(me);
    -- one send at a time per account, so the daily count below cannot be raced
    perform pg_advisory_xact_lock(hashtextextended('send_bottle:' || me::text, 0));
    select coalesce(is_tester, false) into tester from public.profiles where id = me;

    select count(*) into sent_today from public.bottles
     where sender = me and sent_at >= date_trunc('day', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
    if sent_today >= (case when tester then 50 else 1 end) then
        raise exception 'daily limit reached' using errcode = 'P0001';
    end if;

    travel := case when p_fast and tester then interval '1 minute' else interval '1 day' end;

    insert into public.bottles (sender, parent_a, parent_b, origin, wants_news)
    values (me, p_parent_a, p_parent_b, p_origin, p_wants_news)
    returning id into mine;

    -- the oldest bottle someone else left at sea, never from someone either of us blocked
    select * into partner from public.bottles
     where receiver is null and (sender is null or sender <> me) and id <> mine
       and (sender is null or not public.is_blocked(me, sender))
     order by sent_at
     limit 1
     for update skip locked;

    if found then
        update public.bottles set receiver = me, matched_at = now(), arrives_at = now() + travel where id = partner.id;
        if partner.settled or partner.sender is null then
            -- its sender already got something back: I adopt it, and my bottle keeps waiting for someone,
            -- already settled because my one thing back is this bottle
            update public.bottles set settled = true where id = mine;
        else
            update public.bottles set receiver = partner.sender, matched_at = now(), arrives_at = now() + travel where id = mine;
        end if;
    end if;

    return mine;
end;
$$;

create or replace function public.request_friend(p_code text)
returns text
language plpgsql security definer set search_path = public
as $$
declare
    me    uuid := auth.uid();
    them  uuid;
    attempts integer;
begin
    if me is null then raise exception 'not signed in'; end if;
    perform public.assert_not_suspended(me);
    insert into public.friend_code_tries as t (user_id, day, tries)
    values (me, (now() at time zone 'Asia/Seoul')::date, 1)
    on conflict (user_id, day) do update set tries = t.tries + 1
    returning t.tries into attempts;
    -- operators and testers may try more codes (testing with many accounts)
    if attempts > 30 and not public.am_i_operator()
       and not coalesce((select is_tester from public.profiles where id = me), false) then
        raise exception 'too many tries' using errcode = 'P0006';
    end if;
    select id into them from public.profiles where friend_code = upper(trim(p_code));
    if them is null or public.is_blocked(me, them) then return 'not_found'; end if;
    if them = me then raise exception 'that is your own code' using errcode = 'P0003'; end if;
    if public.are_friends(me, them) then return 'already'; end if;
    if exists (select 1 from public.friendships where requester = them and addressee = me) then
        update public.friendships set accepted = true where requester = them and addressee = me;
        return 'friends';
    end if;
    insert into public.friendships (requester, addressee) values (me, them) on conflict do nothing;
    return 'requested';
end;
$$;

create or replace function public.respond_friend(p_requester uuid, p_accept boolean)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare changed integer;
begin
    if p_accept then
        perform public.assert_not_suspended(auth.uid());
        update public.friendships set accepted = true where requester = p_requester and addressee = auth.uid() and not accepted;
    else
        delete from public.friendships where requester = p_requester and addressee = auth.uid() and not accepted;
    end if;
    get diagnostics changed = row_count;
    return changed = 1;
end;
$$;

create or replace function public.send_message(p_to uuid, p_body text, p_sticker text, p_photo text default null)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
    me  uuid := auth.uid();
    new_id uuid;
    recent integer;
    photos integer;
begin
    if me is null then raise exception 'not signed in'; end if;
    -- one send at a time per account, so the per-minute and photo counts below cannot be raced
    perform pg_advisory_xact_lock(hashtextextended('send_message:' || me::text, 0));
    if not public.are_friends(me, p_to) or public.is_blocked(me, p_to) then
        raise exception 'not friends' using errcode = 'P0004';
    end if;
    select count(*) into recent from public.messages where sender = me and created_at > now() - interval '1 minute';
    if recent >= 30 then raise exception 'slow down' using errcode = 'P0005'; end if;
    if p_photo is not null then
        -- the photo must be mine and already uploaded
        if split_part(p_photo, '/', 1) <> me::text
           or not exists (select 1 from storage.objects where bucket_id = 'letters' and name = p_photo) then
            raise exception 'photo not found' using errcode = 'P0006';
        end if;
        select count(*) into photos from public.messages
         where sender = me and photo is not null and created_at > now() - interval '1 day';
        if photos >= 50 then raise exception 'photo limit reached' using errcode = 'P0007'; end if;
    end if;
    insert into public.messages (sender, receiver, body, sticker, photo)
    values (me, p_to, nullif(trim(p_body), ''), nullif(trim(p_sticker), ''), p_photo)
    returning id into new_id;
    return new_id;
end;
$$;
