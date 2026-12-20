-- SCOO: a bottle never tells who is on the other side. The `my_bottles` view hid sender and receiver, but the
-- `bottles` table itself was readable row by row (my own bottles, both sides), so a direct REST read showed the other
-- person's account id. Step one (this file): the list comes from a function that only returns what the view showed,
-- and the bottle_moments policy checks ownership through a helper. Step two (supabase/pending/bottles_lockdown.sql)
-- takes the table read away once the app that calls rpc/my_bottles is installed.

create or replace function public.my_bottles()
returns table (
    id uuid, direction text, parent_a text, parent_b text, origin text,
    wants_news boolean, sent_at timestamptz, matched_at timestamptz,
    arrives_at timestamptz, opened boolean, settled boolean, sea_reward boolean
)
language sql stable security definer set search_path = ''
as $$
    select b.id,
           case when b.sender = auth.uid() then 'outgoing' else 'incoming' end,
           b.parent_a, b.parent_b, b.origin, b.wants_news, b.sent_at, b.matched_at,
           b.arrives_at, b.opened,
           (b.sender = auth.uid()) and b.settled,
           (b.sender = auth.uid()) and b.sea_reward
      from public.bottles b
     where auth.uid() is not null
       and (b.sender = auth.uid() or b.receiver = auth.uid())
$$;
revoke execute on function public.my_bottles() from public, anon;
grant  execute on function public.my_bottles() to authenticated;

-- Whether a bottle is one I sent (for the letters its new family sends back).
create or replace function public.is_my_sent_bottle(p_bottle uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.bottles where id = p_bottle and sender = auth.uid()) $$;
revoke execute on function public.is_my_sent_bottle(uuid) from public, anon;
grant  execute on function public.is_my_sent_bottle(uuid) to authenticated;

drop policy if exists "bottle_moments: sender reads" on public.bottle_moments;
create policy "bottle_moments: sender reads" on public.bottle_moments
    for select to authenticated using (public.is_my_sent_bottle(bottle_id));
