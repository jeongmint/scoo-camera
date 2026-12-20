-- Run after the stubs (local_supabase_stubs, local_push_stubs, local_storage_stubs, local_cron_stubs) and every
-- migration (push, report_retention and letter_photo_cleanup without their `create extension` lines).
-- Expected results are in the comments.
\set ON_ERROR_STOP off
insert into auth.users (id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002'),
                                   ('cccccccc-0000-4000-8000-000000000003');
update profiles set is_operator = (id = 'cccccccc-0000-4000-8000-000000000003');   -- C is the operator
select friend_code as b_code from profiles where id = 'bbbbbbbb-0000-4000-8000-000000000002' \gset
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select request_friend(:'b_code') is not null as a_asks;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', true) is not null as b_accepts;
-- A uploads four photos: kept (in a letter), reported (letter removed, report kept), removed (letter removed),
-- never sent. And a fifth, just uploaded and not sent yet.
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
insert into storage.objects (bucket_id, name) values
    ('letters', 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000a.jpg'),
    ('letters', 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000b.jpg'),
    ('letters', 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000c.jpg'),
    ('letters', 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000d.jpg');
select send_message('bbbbbbbb-0000-4000-8000-000000000002', null, null, 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000a.jpg') is not null as kept;
select send_message('bbbbbbbb-0000-4000-8000-000000000002', null, null, 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000b.jpg') is not null as reported;
select send_message('bbbbbbbb-0000-4000-8000-000000000002', null, null, 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000c.jpg') is not null as removed;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select report_message((select id from my_messages where photo like '%b.jpg'), '이상한 사진', false) as b_reports;
select report_message((select id from my_messages where photo like '%c.jpg'), '이상한 사진', false) as b_reports_too;
-- C removes both letters; then the report of c is purged (handled long ago).
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select bool_and(resolve_report(r.id, 'remove')) as c_removes from review_reports() r;              -- t
reset role;
update reports set reviewed_at = now() - interval '13 months' where photo like '%c.jpg';
select purge_old_reports() as purged;                                                           -- 1
-- All four are two days old; a fifth was just uploaded.
update storage.objects set created_at = now() - interval '2 days';
insert into storage.objects (bucket_id, name) values ('letters', 'aaaaaaaa-0000-4000-8000-000000000001/00000000-0000-4000-8000-00000000000e.jpg');
select string_agg(right(n, 5), ', ' order by n) as stale from stale_letter_photos() n;           -- c.jpg, d.jpg
-- Deleting B's account takes A's letter to B with it: the kept photo is stale too.
delete from auth.users where id = 'bbbbbbbb-0000-4000-8000-000000000002';
select string_agg(right(n, 5), ', ' order by n) as stale_after from stale_letter_photos() n;     -- a.jpg, c.jpg, d.jpg
select count(*) as limited from stale_letter_photos(2);                                         -- 2
-- Nobody but the server may list, read the secret or ask for a sweep.
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select count(*) from stale_letter_photos();                                                    -- ERROR permission denied
select cleanup_hook_secret();                                                                  -- ERROR permission denied
select sweep_letter_photos();                                                                  -- ERROR permission denied
reset role;
select sweep_letter_photos();
select url like '%/functions/v1/letter-photo-sweep' as calls_sweep, headers ? 'x-cleanup-secret' as with_secret
  from net.sent order by id desc limit 1;                                                      -- t, t
select jobname, schedule from cron.job order by jobname;          -- purge-old-reports 17 19 * * *, sweep-letter-photos 47 19 * * *
