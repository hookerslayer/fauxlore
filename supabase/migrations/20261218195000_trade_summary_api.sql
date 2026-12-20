-- Лёгкий API-вход для снимка trade/finance: только state_trade_forecast_summary,
-- без полного trade-overview (state_resource_forecast и зон).

create or replace function public.state_trade_forecast_summary_api(target_state integer)
returns jsonb
language sql
stable security definer
set search_path to ''
as $function$
  select fauxlore.state_trade_forecast_summary(target_state)
$function$;

revoke all on function public.state_trade_forecast_summary_api(integer) from public, anon, authenticated;
grant execute on function public.state_trade_forecast_summary_api(integer) to fauxlore_rpc;
