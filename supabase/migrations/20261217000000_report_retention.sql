-- SCOO: how long reports are kept (개인정보처리방침 3. 보유·파기). A handled report is deleted one year after it was
-- handled; a report nobody handled, one year after it came in. Deleting an account already clears who reported and
-- who was reported (on delete set null); this removes the rest, including the reported letter's words.
-- pg_cron runs it every day at 04:17 Korea time (19:17 UTC).
create extension if not exists pg_cron;

create or replace function public.purge_old_reports() returns integer
language plpgsql security definer set search_path = public as $$
declare gone integer;
begin
    delete from public.reports where coalesce(reviewed_at, created_at) < now() - interval '1 year';
    get diagnostics gone = row_count;
    return gone;
end;
$$;
revoke all on function public.purge_old_reports() from public, anon, authenticated;

-- Same name again replaces the job, so running this twice keeps one.
select cron.schedule('purge-old-reports', '17 19 * * *', 'select public.purge_old_reports()');
