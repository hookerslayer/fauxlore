begin;
create or replace function fauxlore.trade_resource_surplus(state_value integer, resource_value text)
returns numeric language sql stable security definer set search_path='' as $fn$
  -- contract_out is applied once inside state_resource_forecast.
  select coalesce((select f.available from fauxlore.state_resource_forecast(state_value) f
    where f.resource_name=resource_value),0)
$fn$;
notify pgrst,'reload schema';
commit;
