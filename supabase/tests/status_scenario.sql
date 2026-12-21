-- Run after the activity_scenario.sql setup (friends migrations, 20261118000200, 20261118000300,
-- 20261220113044_friend_activity.sql), 20261220130820_friend_status_split.sql, 20261221045145_manual_status.sql and
-- 20261221051731_exercising.sql, on a fresh database.
-- A and B are friends, C is a stranger. Expected values are in the column names.
\set ON_ERROR_STOP off
\pset format unaligned
\pset fieldsep ' | '
insert into auth.users (id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002'), ('cccccccc-0000-4000-8000-000000000003');
select friend_code as b_code from profiles where id = 'bbbbbbbb-0000-4000-8000-000000000002' \gset
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select request_friend(:'b_code') is not null as a_asks;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', true) is not null as b_accepts;

-- 1. No row and no position: nothing stored, and the caller is told so.
select share_status('walking', 0.9) as false_no_position;
reset role; select count(*) as zero_rows from friend_presence;

-- 2. With a position: stored (rounded), A sees B walking.
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('walking', 0.9, 37.556789, 126.923456) as true_stored;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select lat as lat_37_557, lng as lng_126_923, activity as walking from friends_nearby_v2();

-- 3. Same state keeps its start, a new one moves it.
reset role; update friend_presence set activity_since = now() - interval '12 minutes' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('walking', 0.8) as true_state_only;
reset role; select extract(minute from now() - activity_since)::int as minutes_12 from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('sitting', 0.6) as true_changed;
reset role; select (now() - activity_since) < interval '1 minute' as true_since_moved from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';

-- 4. Bad values refused.
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('dancing', 0.5) as error_bad_activity;
select share_status('sitting', 1.5) as error_bad_confidence;

-- 5. A only uses 주변 친구 보기 (camera): B's map guestbook does not show A, B's camera radar does.
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select share_presence(37.5, 127.0);
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select count(*) as map_shows_a_0 from friends_nearby_v2();
select count(*) as radar_shows_a_1 from friends_nearby();

-- 6. B turns 주변 친구 보기 on then leaves the camera: B's state stays on A's map.
select share_presence(37.556789, 126.923456);
select stop_presence();
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_still_shows_b_1 from friends_nearby_v2();

-- 7. A turns 내 상태 공유 on and off while the camera radar is on: A's position stays for the radar only.
select share_status('standing', 0.7, 37.5, 127.0);
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select count(*) as map_shows_a_1 from friends_nearby_v2();
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select stop_status();
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select count(*) as map_shows_a_after_off_0 from friends_nearby_v2();
select count(*) as radar_shows_a_after_off_1 from friends_nearby();
reset role; select activity is null as true_a_state_cleared from friend_presence where user_id = 'aaaaaaaa-0000-4000-8000-000000000001';

-- 8. Phone in the pocket: no new position for 40 minutes, but the state keeps coming. B stays on A's map, and
--    someone else's share_presence tidy-up does not delete B.
update friend_presence set updated_at = now() - interval '40 minutes' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('walking', 0.9) as true_background;
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select share_presence(35.1, 129.0);
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_shows_b_1, bool_and(updated_at < now() - interval '30 minutes') as true_old_position_time from friends_nearby_v2();
select count(*) as radar_hides_old_position_0 from friends_nearby() where friend_id = 'bbbbbbbb-0000-4000-8000-000000000002';

-- 9. The state stops coming (watch off) while the camera radar keeps the row fresh: the state disappears.
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_presence(37.556789, 126.923456);
reset role; update friend_presence set activity_at = now() - interval '31 minutes',
                                       activity_fresh_until = now() - interval '1 minute' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_after_31_min_0 from friends_nearby_v2();

-- 10. The chosen sharing time is enforced by the server.
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('sitting', 0.6, null, null, now() + interval '1 hour') as true_until_later;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_inside_span_1 from friends_nearby_v2();
reset role; update friend_presence set activity_until = now() - interval '1 second' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_after_span_0 from friends_nearby_v2();

-- 11. Blocking hides; C (stranger) never shows.
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select share_status('running', 0.9, 35.1, 129.0) as true_c_stored;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('sitting', 0.6) as true_b_again;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select string_agg(activity, ',') as only_sitting from friends_nearby_v2();
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select block_user('aaaaaaaa-0000-4000-8000-000000000001') is not null as b_blocks_a;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as map_after_block_0 from friends_nearby_v2();

-- 12. B's radar is still on (step 9): 내 상태 공유 off keeps the row; then the radar off removes it.
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select stop_status();
reset role; select count(*) as b_rows_1 from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select stop_presence();
reset role; select count(*) as b_rows_0 from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';

-- 13. No watch: a state picked by hand lasts 2 hours (the watch's lasts 30 minutes), and friends see it was
--     picked by hand. A watch state afterwards clears the mark.
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select unblock_user('aaaaaaaa-0000-4000-8000-000000000001');
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select request_friend(:'b_code') is not null as a_asks_again;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', true) is not null as b_accepts_again;
select share_status('sitting', 1, 37.5, 127.0, null, true) as true_manual_stored;
reset role; update friend_presence set activity_at = now() - interval '90 minutes',
                                       activity_fresh_until = activity_fresh_until - interval '90 minutes'
 where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select share_presence(35.1, 129.0);
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as manual_after_90_min_1, bool_and(activity_manual) as true_manual_mark from friends_nearby_v2();
reset role; update friend_presence set activity_fresh_until = now() - interval '1 second'
 where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) as manual_after_2_hours_0 from friends_nearby_v2();
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('walking', 0.9) as true_watch_again;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select bool_and(not activity_manual) as true_watch_mark from friends_nearby_v2();
reset role; select extract(epoch from activity_fresh_until - now())::int / 60 as watch_fresh_29_or_30
  from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select stop_status();
select stop_presence();

-- 14. A workout on the watch: "운동 중" with its name. Another workout moves the start; a posture clears the name;
--     a name that is not a plain word is refused, and one sent with a posture is not kept.
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('exercising', 0.95, 37.5, 127.0, null, false, 'swim') as true_exercising;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select activity as exercising, activity_detail as swim from friends_nearby_v2();
reset role; update friend_presence set activity_since = now() - interval '12 minutes' where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('exercising', 0.95, null, null, null, false, 'swim') as true_same_workout;
reset role; select extract(minute from now() - activity_since)::int as minutes_12_kept from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('exercising', 0.95, null, null, null, false, 'yoga') as true_other_workout;
reset role; select (now() - activity_since) < interval '1 minute' as true_since_moved_for_yoga from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('sitting', 0.6, null, null, null, false, 'swim') as true_sitting_with_name;
reset role; select activity_detail is null as true_name_dropped from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_status('exercising', 0.95, null, null, null, false, 'Swim; drop') as error_bad_detail;
select share_status('walking', 0.9) as true_old_build_call;
select stop_status();
reset role; select count(*) as rows_0_after_off from friend_presence where user_id = 'bbbbbbbb-0000-4000-8000-000000000002';

-- 15. Signed-out callers are refused; the old share_activity is gone.
set role anon;
select share_status('walking', 0.5) as error_anon_share;
select stop_status() as error_anon_stop;
select count(*) as error_anon_read from friends_nearby_v2();
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select share_activity('walking', 0.5) as error_share_activity_dropped;
reset role;
