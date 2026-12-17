-- Run after the stubs (local_supabase_stubs, local_push_stubs, local_storage_stubs, local_cron_stubs) and every
-- migration (push and report_retention without their `create extension` lines). Expected results are in the comments.
\set ON_ERROR_STOP off
insert into auth.users (id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002');
-- Four reports of A by B: handled 13 months ago, handled 11 months ago (came in 2 years ago),
-- open for 13 months, open for a month.
insert into reports (reporter, reported, body, status, created_at, reviewed_at) values
    ('bbbbbbbb-0000-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-000000000001', 'old handled', 'removed',
     now() - interval '14 months', now() - interval '13 months'),
    ('bbbbbbbb-0000-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-000000000001', 'recently handled', 'dismissed',
     now() - interval '2 years', now() - interval '11 months'),
    ('bbbbbbbb-0000-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-000000000001', 'old open', 'open',
     now() - interval '13 months', null),
    ('bbbbbbbb-0000-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-000000000001', 'new open', 'open',
     now() - interval '1 month', null);
-- Nobody but the server may run it.
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select purge_old_reports();                                                                    -- ERROR permission denied
set role anon;
select purge_old_reports();                                                                    -- ERROR permission denied
reset role;
select purge_old_reports() as purged;                                                          -- 2
select string_agg(body, ', ' order by body) as kept from reports;                              -- new open, recently handled
select purge_old_reports() as purged_again;                                                    -- 0
-- Scheduled once, every day 19:17 UTC (04:17 KST), even if the migration runs twice.
select jobname, schedule, command from cron.job;                    -- purge-old-reports | 17 19 * * * | select public.purge_old_reports()
