-- SCOO: letter photos leave the server with their letter. A photo stays in the `letters` bucket only while a letter
-- carries it, or a report still keeps it for review (reports go a year after handling, 20261217000000). Removing a
-- letter (operator review), deleting an account (its letters go with it) or a send that never happened all leave a
-- photo nobody refers to: once a day the `letter-photo-sweep` edge function deletes those older than a day (the day
-- gives a fresh upload time to be sent). Storage rows cannot be deleted from SQL (protect_objects_delete), so the
-- function removes them through the Storage API. The database and the function share a random secret in Vault.

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

do $$
begin
    if not exists (select 1 from vault.secrets where name = 'cleanup_hook_secret') then
        perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'cleanup_hook_secret');
    end if;
end $$;

-- Only the edge function (service role) may read it.
create or replace function public.cleanup_hook_secret() returns text
language sql stable security definer set search_path = public as $$
    select decrypted_secret from vault.decrypted_secrets where name = 'cleanup_hook_secret'
$$;
revoke all on function public.cleanup_hook_secret() from public, anon, authenticated;
grant execute on function public.cleanup_hook_secret() to service_role;

-- Letter photos no letter or report refers to any more, oldest first.
create or replace function public.stale_letter_photos(p_limit integer default 500) returns setof text
language sql stable security definer set search_path = public as $$
    select o.name
      from storage.objects o
     where o.bucket_id = 'letters'
       and o.created_at < now() - interval '1 day'
       and not exists (select 1 from public.messages m where m.photo = o.name)
       and not exists (select 1 from public.reports r where r.photo = o.name)
     order by o.created_at
     limit greatest(1, least(coalesce(p_limit, 500), 1000))
$$;
revoke all on function public.stale_letter_photos(integer) from public, anon, authenticated;
grant execute on function public.stale_letter_photos(integer) to service_role;

-- Asks the edge function to sweep. Does nothing without the secret.
create or replace function public.sweep_letter_photos() returns void
language plpgsql security definer set search_path = public as $$
declare
    secret text;
begin
    select decrypted_secret into secret from vault.decrypted_secrets where name = 'cleanup_hook_secret';
    if secret is null then return; end if;
    perform net.http_post(
        url := 'https://ofwexbasbwumfvswkixb.supabase.co/functions/v1/letter-photo-sweep',
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-cleanup-secret', secret),
        body := '{}'::jsonb
    );
end;
$$;
revoke all on function public.sweep_letter_photos() from public, anon, authenticated;

-- Every day at 04:47 Korea time (19:47 UTC), after the report cleanup at 04:17 has let go of old reports' photos.
select cron.schedule('sweep-letter-photos', '47 19 * * *', 'select public.sweep_letter_photos()');
