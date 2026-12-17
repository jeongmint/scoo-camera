-- A stand-in for Supabase's pg_cron, so the report_retention migration can run on plain PostgreSQL.
-- pg_cron is not installable here: run that migration without its `create extension` line.
create schema if not exists cron;
create table if not exists cron.job (jobname text primary key, schedule text, command text);
create or replace function cron.schedule(p_name text, p_schedule text, p_command text) returns bigint language sql as $$
    insert into cron.job values (p_name, p_schedule, p_command)
    on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command;
    select 1::bigint $$;
