-- Public-обёртка рейтинга для PostgREST (схема public).
create or replace function public.state_rankings()
returns jsonb language sql stable security definer set search_path='' as $fn$
  select fauxlore.state_rankings()
$fn$;
revoke all on function public.state_rankings() from public;
grant execute on function public.state_rankings() to authenticated;
notify pgrst,'reload schema';
