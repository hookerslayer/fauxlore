-- Единый источник прогноза ресурсов: trade_resource_surplus только читает
-- готовое значение state_resource_forecast.
begin;

drop function if exists fauxlore.state_resource_forecast(integer);
create function fauxlore.state_resource_forecast(target_state integer)
returns table(resource_name text, production numeric, consumption numeric, available numeric, keep_percent numeric, zone_export numeric)
language sql stable security definer set search_path='' as $fn$
  with cfg as (
    select config from fauxlore.economy_parameters where singleton=true
  ),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric population
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=target_state
    where p.kind='land'
  ),
  output as (
    select o.resource_name,sum(o.amount)::numeric production
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    cross join lateral fauxlore.province_slot_output(p.id) o
    where p.kind='land'
      and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end)=target_state
    group by o.resource_name
  ),
  contract_out as (
    select good->>'name' resource_name,sum((good->>'quantity')::numeric) quantity
    from fauxlore.trade_agreements a
    cross join lateral jsonb_array_elements(
      case when a.from_state_id=target_state then coalesce(a.terms->'from_goods','[]'::jsonb)
           when a.to_state_id=target_state then coalesce(a.terms->'to_goods','[]'::jsonb)
           else '[]'::jsonb end
    ) good
    where a.status='accepted'
      and (a.from_state_id=target_state or a.to_state_id=target_state)
    group by good->>'name'
  ),
  amounts as (
    select resource_row->>'name' resource_name,
      coalesce(output.production,0)::numeric production,
      floor(owned_population.population/10*(resource_row->>'consumption')::numeric*
        greatest(0,1+fauxlore.state_permanent_modifier_total(
          target_state,array['consumption','other_consumption','precious_consumption'],null,resource_row->>'name')))::numeric consumption,
      coalesce(contract_out.quantity,0)::numeric contract_out,
      coalesce((select keep_percent from fauxlore.state_resource_trade_policies
        where state_id=target_state and resource_name=resource_row->>'name'),100)::numeric keep
    from cfg
    cross join owned_population
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource_row
    left join output on output.resource_name=resource_row->>'name'
    left join contract_out on contract_out.resource_name=resource_row->>'name'
  ),
  residuals as (
    select resource_name,production,consumption,keep,
      greatest(0,production-consumption-contract_out)::numeric residual
    from amounts
  )
  select resource_name,production,consumption,
    (residual*keep/100)::numeric available,
    keep::numeric keep_percent,
    (residual-residual*keep/100)::numeric zone_export
  from residuals
$fn$;

create or replace function fauxlore.trade_resource_surplus(state_value integer, resource_value text)
returns numeric language sql stable security definer set search_path='' as $fn$
  select coalesce((select f.available from fauxlore.state_resource_forecast(state_value) f
    where f.resource_name=resource_value),0)
$fn$;

notify pgrst,'reload schema';
commit;
