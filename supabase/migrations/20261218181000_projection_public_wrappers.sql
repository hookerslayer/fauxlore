-- Публичные SECURITY DEFINER-обёртки для projection snapshot builder:
-- fauxlore_rpc не имеет USAGE на схему fauxlore.

create or replace function public.state_finance_forecast_api(target_state integer)
returns jsonb
language sql
stable security definer
set search_path to ''
as $function$
  select fauxlore.state_finance_forecast(target_state)
$function$;

revoke all on function public.state_finance_forecast_api(integer) from public, anon, authenticated;
grant execute on function public.state_finance_forecast_api(integer) to fauxlore_rpc;

create or replace function public.state_politics_projection_api(target_state integer)
returns jsonb
language sql
stable security definer
set search_path to ''
as $function$
  select fauxlore.state_politics_projection(target_state)
$function$;

revoke all on function public.state_politics_projection_api(integer) from public, anon, authenticated;
grant execute on function public.state_politics_projection_api(integer) to fauxlore_rpc;
