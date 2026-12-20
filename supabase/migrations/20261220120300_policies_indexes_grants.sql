-- SCOO: tidy-ups from the database advisors.
-- RLS policies read auth.uid() once per query, not once per row, and apply to signed-in users only.
drop policy if exists "friendships: read mine" on public.friendships;
create policy "friendships: read mine" on public.friendships for select to authenticated
    using ((select auth.uid()) in (requester, addressee));

drop policy if exists "messages: read mine" on public.messages;
create policy "messages: read mine" on public.messages for select to authenticated
    using ((select auth.uid()) in (sender, receiver));

drop policy if exists "profiles: read own" on public.profiles;
create policy "profiles: read own" on public.profiles for select to authenticated
    using (id = (select auth.uid()));

drop policy if exists "profiles: update own" on public.profiles;
create policy "profiles: update own" on public.profiles for update to authenticated
    using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Until supabase/pending/bottles_lockdown.sql removes it.
drop policy if exists "bottles: read mine" on public.bottles;
create policy "bottles: read mine" on public.bottles for select to authenticated
    using ((select auth.uid()) in (sender, receiver));

-- Foreign keys without an index (blocking checks, account deletion).
create index if not exists blocks_blocked_idx      on public.blocks (blocked);
create index if not exists reports_reporter_idx    on public.reports (reporter);
create index if not exists reports_reviewed_by_idx on public.reports (reviewed_by);

-- Privileges nothing uses. The app reads the views and writes only through functions.
revoke truncate, references, trigger on public.bottles, public.friendships, public.messages, public.profiles
    from authenticated, anon;
revoke insert, update, delete, truncate, references, trigger on public.my_messages, public.my_bottles
    from authenticated, anon;
