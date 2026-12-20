-- 2026-12-20 security fixes. Run after the stubs (local_supabase_stubs, local_push_stubs, local_storage_stubs,
-- local_cron_stubs) and every migration (without `create extension` lines). Expected results are in the comments.
\set ON_ERROR_STOP off
insert into auth.users (id) values ('aaaaaaaa-0000-4000-8000-000000000001'), ('bbbbbbbb-0000-4000-8000-000000000002'),
                                   ('cccccccc-0000-4000-8000-000000000003'), ('dddddddd-0000-4000-8000-000000000004');
update profiles set is_tester = (id = 'cccccccc-0000-4000-8000-000000000003');
-- 3. The tester from before became the operator; a new tester is not one.
select count(*) filter (where is_operator) as operators, count(*) filter (where is_tester) as testers from profiles; -- 0, 1 (set after the migration)
update profiles set is_operator = true where id = 'cccccccc-0000-4000-8000-000000000003';
update profiles set is_tester = true where id = 'dddddddd-0000-4000-8000-000000000004';
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-4000-8000-000000000004';
select am_i_operator() as tester_is_operator;                                                     -- f
select count(*) from review_reports();                                                             -- ERROR operators only
update profiles set is_operator = true where id = 'dddddddd-0000-4000-8000-000000000004';          -- ERROR permission denied
set request.jwt.claim.sub = 'cccccccc-0000-4000-8000-000000000003';
select am_i_operator() as operator_is_operator;                                                   -- t

-- 1. A and B swap bottles. The list says nothing about the other side.
set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select send_bottle('tori','sia','마포구',true,false) is not null as a_sends;
set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select send_bottle('nyamo','dia','성동구',true,false) is not null as b_sends;
select direction, parent_a from my_bottles() order by direction;                                  -- incoming tori, outgoing nyamo
select count(*) as columns_named_sender from pg_proc, unnest(proargnames) as arg
 where proname = 'my_bottles' and arg in ('sender', 'receiver');                                   -- 0
select is_my_sent_bottle((select id from my_bottles() where direction = 'outgoing')) as mine,
       is_my_sent_bottle((select id from my_bottles() where direction = 'incoming')) as theirs;   -- t, f
set role anon; set request.jwt.claim.sub = '';
select count(*) from my_bottles();                                                                -- ERROR permission denied
-- bottles_lockdown (pending) then hides the table itself:
reset role;
begin;
\i pending/bottles_lockdown.sql
set local role authenticated; set local request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select count(*) from bottles;                                                                     -- ERROR permission denied
rollback;
begin;
\i pending/bottles_lockdown.sql
set local role authenticated; set local request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select count(*) as still_listed from my_bottles();                                                -- 2
rollback;
reset role;

-- 2. D blocks A. A's next bottle waits at sea; D's bottle does not take it.
update bottles set sent_at = sent_at - interval '2 days' where sender = 'aaaaaaaa-0000-4000-8000-000000000001';
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select send_bottle('mori','kuru','마포구',false,false) is not null as a_sends_again;               -- waits at sea
set request.jwt.claim.sub = 'dddddddd-0000-4000-8000-000000000004';
select block_user('aaaaaaaa-0000-4000-8000-000000000001');
select send_bottle('nyamo','dia','성동구',false,false) is not null as d_sends;
reset role;
select count(*) as d_matched_with_a from bottles
 where sender = 'dddddddd-0000-4000-8000-000000000004' and receiver = 'aaaaaaaa-0000-4000-8000-000000000001'; -- 0
select count(*) as a_still_waiting from bottles
 where sender = 'aaaaaaaa-0000-4000-8000-000000000001' and receiver is null;                     -- 1

-- 4. B is suspended: no bottle, no accepting a request, no accepting by entering the code.
select friend_code as a_code from profiles where id = 'aaaaaaaa-0000-4000-8000-000000000001' \gset
select friend_code as b_code from profiles where id = 'bbbbbbbb-0000-4000-8000-000000000002' \gset
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-4000-8000-000000000001';
select request_friend(:'b_code') as a_asks_b;                                                     -- requested
reset role;
update profiles set suspended_until = now() + interval '3 days' where id = 'bbbbbbbb-0000-4000-8000-000000000002';
update bottles set sent_at = sent_at - interval '2 days' where sender = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select send_bottle('nyamo','dia','성동구',false,false);                                           -- ERROR suspended until
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', true);                              -- ERROR suspended until
select request_friend(:'a_code');                                                                 -- ERROR suspended until
select respond_friend('aaaaaaaa-0000-4000-8000-000000000001', false) as declining_still_works;    -- t
select count(*) from assert_not_suspended('bbbbbbbb-0000-4000-8000-000000000002');                -- ERROR permission denied
reset role;
select count(*) as friendships_left from friendships;                                             -- 0

-- 5. The per-account lock is taken (a second session would wait); one send still works.
update profiles set suspended_until = null where id = 'bbbbbbbb-0000-4000-8000-000000000002';
set role authenticated; set request.jwt.claim.sub = 'bbbbbbbb-0000-4000-8000-000000000002';
select send_bottle('nyamo','dia','성동구',false,false) is not null as b_sends_after;               -- t
select send_bottle('nyamo','dia','성동구',false,false);                                           -- ERROR daily limit reached
reset role;

-- 6-8. Policies, indexes, grants.
select tablename, policyname, roles from pg_policies
 where policyname in ('friendships: read mine','messages: read mine','profiles: read own','profiles: update own','bottles: read mine')
 order by 1, 2;                                                                                   -- 5 rows, {authenticated}
select count(*) as new_indexes from pg_indexes
 where indexname in ('blocks_blocked_idx','reports_reporter_idx','reports_reviewed_by_idx');      -- 3
select count(*) as truncate_grants from information_schema.role_table_grants
 where table_schema = 'public' and grantee in ('anon','authenticated') and privilege_type in ('TRUNCATE','TRIGGER','REFERENCES'); -- 0
select count(*) as view_writes from information_schema.role_table_grants
 where table_schema = 'public' and table_name in ('my_messages','my_bottles') and grantee in ('anon','authenticated')
   and privilege_type in ('INSERT','UPDATE','DELETE');                                            -- 0
