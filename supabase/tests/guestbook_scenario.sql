-- Run on a fresh database after the local stubs, the friends migrations, 20261118000200, 20261119000000_operator_mode,
-- 20261125000000_report_review, 20261125010000_abuse_limits, 20261220120100_sending_rules, 20261220120200_operator_flag, 20261221144847_guestbook.sql and
-- 20261221150558_guestbook_fixes.sql.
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

-- 1. B shares a photo: not before the file is there; then listed with the place rounded to 3 decimals.
select guestbook_share('11111111-0000-4000-8000-000000000001', now(), '2026-12-21', 37.486789, 127.122345) as error_no_file;
insert into storage.objects (bucket_id, name) values ('guestbook', 'bbbbbbbb-0000-4000-8000-000000000002/11111111-0000-4000-8000-000000000001.jpg');
select guestbook_share('11111111-0000-4000-8000-000000000001', now(), '2026-12-21', 37.486789, 127.122345);
select count(*) as b_sees_own_1, bool_and(mine) as true_mine from guestbook_day('2026-12-21');

-- 2. A (friend) sees it rounded; C (stranger) does not; nobody else's folder can be written.
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select lat as lat_37_487, lng as lng_127_122, mine as false_mine from guestbook_day('2026-12-21');
select guestbook_days('2026-12-01', '2026-12-31') as day_2026_12_21;
select guestbook_file_for_me('bbbbbbbb-0000-4000-8000-000000000002/11111111-0000-4000-8000-000000000001.jpg') as true_a_may_read;
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select count(*) as c_sees_0 from guestbook_day('2026-12-21');
select guestbook_file_for_me('bbbbbbbb-0000-4000-8000-000000000002/11111111-0000-4000-8000-000000000001.jpg') as false_c_may_read;
select guestbook_react('11111111-0000-4000-8000-000000000001', '💚', true) as false_c_react;
select guestbook_comment('11111111-0000-4000-8000-000000000001', '안녕') as error_c_comment;
-- C cannot take over B's photo id.
insert into storage.objects (bucket_id, name) values ('guestbook', 'cccccccc-0000-4000-8000-000000000003/11111111-0000-4000-8000-000000000001.jpg');
select guestbook_share('11111111-0000-4000-8000-000000000001', now(), '2026-12-21', 35.1, 129.0) as error_not_yours;

-- 3. A reacts and comments; counts show on the day; A's own reaction is marked; bad emoji refused.
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select guestbook_react('11111111-0000-4000-8000-000000000001', '💚', true) as true_react;
select guestbook_react('11111111-0000-4000-8000-000000000001', '💚', true) as true_react_again_no_double;
select guestbook_react('11111111-0000-4000-8000-000000000001', '🍕', true) as error_bad_emoji;
select guestbook_comment('11111111-0000-4000-8000-000000000001', '  이날 색감 너무 예쁘다!  ') is not null as true_comment;
select guestbook_comment('11111111-0000-4000-8000-000000000001', '   ') as error_empty;
select reactions as reactions_1, comments as comments_1 from guestbook_day('2026-12-21');
select emoji, count as count_1, mine as true_mine from guestbook_photo_reactions('11111111-0000-4000-8000-000000000001');
select body as trimmed, mine as true_mine, can_delete as true_can_delete from guestbook_photo_comments('11111111-0000-4000-8000-000000000001');

-- 4. B (owner) can delete A's comment; A cannot delete B's.
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select can_delete as true_owner_can_delete, mine as false_not_mine from guestbook_photo_comments('11111111-0000-4000-8000-000000000001');
select guestbook_comment('11111111-0000-4000-8000-000000000001', '고마워') as b_comment_id \gset
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select guestbook_delete_comment(:b_comment_id) is null as true_a_cannot_delete;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select guestbook_delete_comment(:b_comment_id) as true_deleted;

-- 5. Moving the pin rounds again; only the owner can.
select guestbook_move('11111111-0000-4000-8000-000000000001', 37.4999, 127.0001) as true_moved;
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select guestbook_move('11111111-0000-4000-8000-000000000001', 1, 1) is null as true_a_cannot_move;
select lat as lat_37_5, lng as lng_127 from guestbook_day('2026-12-21');

-- 6. Comment limit: 10 a minute.
select count(guestbook_comment('11111111-0000-4000-8000-000000000001', 'x' || g)) from generate_series(1, 9) g;
select guestbook_comment('11111111-0000-4000-8000-000000000001', 'eleventh') as error_slow_down;

-- 7. A reports B's photo; operator removes it: the photo, reactions and comments go; the file stays for review.
select guestbook_report('11111111-0000-4000-8000-000000000001', null, '이상해요', false) as true_reported;
reset role;
select photo as reported_path, reported = 'bbbbbbbb-0000-4000-8000-000000000002' as true_reported_b from reports;
update profiles set is_operator = true where id = 'cccccccc-0000-4000-8000-000000000003';
select max(id) as report_id from reports \gset
set role authenticated; set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select resolve_report(:report_id, 'remove') as true_resolved;
reset role;
select count(*) as photos_0 from guestbook_photos;
select count(*) as reactions_0 from guestbook_reactions;
select count(*) as comments_0 from guestbook_comments;
update storage.objects set created_at = now() - interval '2 days';
select count(*) as stale_1_c_only from stale_guestbook_photos();

-- 8. Share again, A blocks B: A no longer sees it, B no longer sees A's comment.
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
insert into storage.objects (bucket_id, name) values ('guestbook', 'bbbbbbbb-0000-4000-8000-000000000002/22222222-0000-4000-8000-000000000002.jpg');
select guestbook_share('22222222-0000-4000-8000-000000000002', now(), '2026-12-21', 37.5, 127.0);
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select guestbook_comment('22222222-0000-4000-8000-000000000002', 'hello') is not null as true_comment;
select block_user('bbbbbbbb-0000-4000-8000-000000000002');
select count(*) as a_sees_0_after_block from guestbook_day('2026-12-21');
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select comments as comments_0_from_blocked from guestbook_day('2026-12-21');

-- 9. 나만 보기: the row goes and the file to delete comes back; my_shared is empty.
select guestbook_unshare('22222222-0000-4000-8000-000000000002') as path_back;
select count(*) as shared_0 from guestbook_my_shared();

-- 11. Review fixes.
-- A photo an operator took down cannot come back under the same id.
select guestbook_share('11111111-0000-4000-8000-000000000001', now(), '2026-12-21', 37.5, 127.0) as error_taken_down;
-- An unshared id stays B's: C cannot claim it.
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
insert into storage.objects (bucket_id, name) values ('guestbook', 'cccccccc-0000-4000-8000-000000000003/22222222-0000-4000-8000-000000000002.jpg');
select guestbook_share('22222222-0000-4000-8000-000000000002', now(), '2026-12-21', 35.1, 129.0) as error_not_yours_after_unshare;
-- B shares it again (same id is fine for its owner).
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select guestbook_share('22222222-0000-4000-8000-000000000002', now(), '2026-12-21', 37.5, 127.0);
select count(*) as reshared_1 from guestbook_my_shared();
-- A reported file: unshare hands back no path, and B can neither delete nor overwrite it.
insert into storage.objects (bucket_id, name) values ('guestbook', 'bbbbbbbb-0000-4000-8000-000000000002/33333333-0000-4000-8000-000000000003.jpg');
select guestbook_share('33333333-0000-4000-8000-000000000003', now(), '2026-12-21', 37.5, 127.0);
select count(*) as shared_2 from guestbook_my_shared();
reset role;
insert into reports (reporter, reported, photo, guestbook_photo)
values ('cccccccc-0000-4000-8000-000000000003', 'bbbbbbbb-0000-4000-8000-000000000002',
        'guestbook/bbbbbbbb-0000-4000-8000-000000000002/33333333-0000-4000-8000-000000000003.jpg',
        '33333333-0000-4000-8000-000000000003');
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select guestbook_unshare('33333333-0000-4000-8000-000000000003') is null as true_no_path_for_reported;
delete from storage.objects where name = 'bbbbbbbb-0000-4000-8000-000000000002/33333333-0000-4000-8000-000000000003.jpg';
delete from storage.objects where name = 'bbbbbbbb-0000-4000-8000-000000000002/22222222-0000-4000-8000-000000000002.jpg';
reset role;
select count(*) filter (where name like '%33333333%') as reported_file_1,
       count(*) filter (where name like 'bbbb%22222222%') as own_file_0
  from storage.objects;
-- Unsharing does not free daily slots: three ids are B's.
select count(*) as b_ids_3 from guestbook_ids where owner = 'bbbbbbbb-0000-4000-8000-000000000002';

-- 10. Signed out: refused.
set role anon;
select count(*) as error_anon from guestbook_day('2026-12-21');
reset role;
