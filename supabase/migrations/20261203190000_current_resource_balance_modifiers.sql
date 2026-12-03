-- Resource balance modifiers always use the current forecast.
-- The resource-effect rows themselves are excluded from this forecast to avoid
-- a recursive dependency (resource status -> permanent modifiers -> production).
do $migration$
declare
  definition text;
begin
  definition := pg_get_functiondef('fauxlore.state_permanent_modifier_total(integer,text[],integer,text)'::regprocedure);
  definition := replace(definition,
    'FUNCTION fauxlore.state_permanent_modifier_total(',
    'FUNCTION fauxlore.state_permanent_modifier_total_base(');
  definition := replace(definition,
    'fauxlore.state_permanent_modifiers(target_state)',
    'fauxlore.state_permanent_modifiers_base(target_state)');
  execute definition;

  definition := pg_get_functiondef('fauxlore.province_slot_output(integer)'::regprocedure);
  definition := replace(definition,
    'FUNCTION fauxlore.province_slot_output(',
    'FUNCTION fauxlore.province_slot_output_base(');
  definition := replace(definition,
    'fauxlore.state_permanent_modifier_total(',
    'fauxlore.state_permanent_modifier_total_base(');
  execute definition;

  definition := pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  definition := replace(definition,
    'FUNCTION fauxlore.trade_resource_surplus(',
    'FUNCTION fauxlore.trade_resource_surplus_base(');
  definition := replace(definition,
    'fauxlore.province_slot_output(p.id)',
    'fauxlore.province_slot_output_base(p.id)');
  definition := replace(definition,
    'fauxlore.state_permanent_modifier_total(',
    'fauxlore.state_permanent_modifier_total_base(');
  execute definition;
end
$migration$;

revoke all on function fauxlore.state_permanent_modifier_total_base(integer,text[],integer,text) from public,anon,authenticated;
revoke all on function fauxlore.province_slot_output_base(integer) from public,anon,authenticated;
revoke all on function fauxlore.trade_resource_surplus_base(integer,text) from public,anon,authenticated;

create or replace function fauxlore.state_resource_balances(target_state integer)
returns table(resource_name text, amount numeric, status text)
language sql stable security definer set search_path='' as $fn$
  with cfg as (
    select config from fauxlore.economy_parameters where singleton=true
  )
  select resource->>'name' resource_name,
    coalesce(fauxlore.trade_resource_surplus_base(target_state, resource->>'name'),0)::numeric amount,
    case
      when coalesce(fauxlore.trade_resource_surplus_base(target_state, resource->>'name'),0)<=-100 then 'deficit'
      when coalesce(fauxlore.trade_resource_surplus_base(target_state, resource->>'name'),0)>=500 then 'surplus'
      else 'normal' end status
  from cfg
  cross join lateral jsonb_array_elements(cfg.config->'resources') resource
$fn$;
revoke all on function fauxlore.state_resource_balances(integer) from public,anon,authenticated;

notify pgrst,'reload schema';
