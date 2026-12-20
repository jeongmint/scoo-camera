-- Run after presence_scenario.sql's setup (the friends migrations, 20261118000200, 20261118000300) and
-- 20261220113044_friend_activity.sql. Checks: no row → nothing stored, since moves only on change, friends only,
-- blocked and stale rows hidden, bad values refused, stop_presence removes the state too, anon cannot call.
\set ON_ERROR_STOP off
insert into auth.users (id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002'), ('cccccccc-0000-4000-8000-000000000003');
select friend_code as b_code from profiles where id = 'bbbbbbbb-0000-4000-8000-000000000002' \gset
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select request_friend(:'b_code') as a_asks;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', true) as b_accepts;
-- B is not sharing a position yet: the state goes nowhere
select share_activity('walking', 0.9);
reset role; select count(*) as b_rows_before_presence from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_presence(37.556789, 126.923456);
select share_activity('walking', 0.9);
-- the same state again keeps its start; a new state moves it
reset role; update friend_presence set activity_since = now() - interval '12 minutes' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_activity('walking', 0.8);
reset role; select activity, extract(minute from now() - activity_since)::int as minutes_kept, confidence from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_activity('sitting', 0.6);
reset role; select activity, (now() - activity_since) < interval '1 minute' as since_moved from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
-- out-of-list values are refused
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_activity('dancing', 0.5) as refused_bad_activity;
select share_activity('sitting', 1.5) as refused_bad_confidence;
-- C (a stranger) shares too
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select share_presence(37.5, 126.9);
select share_activity('running', 0.9);
-- A sees B sitting (rounded), not C
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select lat, lng, activity from friends_nearby_v2();
-- stale rows disappear
reset role; update friend_presence set updated_at = now() - interval '31 minutes' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as a_sees_after_30_min from friends_nearby_v2();
-- B shares again then blocks A
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_presence(37.556789, 126.923456);
select block_user('aaaaaaaa-0000-4000-8000-000000000001');
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as a_sees_after_block from friends_nearby_v2();
-- stopping removes the state with the position
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select stop_presence();
reset role; select count(*) as rows_left_for_b from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
-- signed-out callers cannot use either function
set role anon;
select share_activity('walking', 0.5) as anon_share_refused;
select count(*) as anon_read_refused from friends_nearby_v2();
reset role;
