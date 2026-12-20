-- SCOO: step two of 20261220120000_bottle_privacy. Apply ONLY after every installed app reads bottles through
-- rpc/my_bottles (the version from 2026-12-20 on): older apps read the my_bottles view, which this removes.
-- Then move this file into migrations/ with the date it was applied.
revoke select on public.bottles from authenticated, anon;
drop policy if exists "bottles: read mine" on public.bottles;
drop view if exists public.my_bottles;
