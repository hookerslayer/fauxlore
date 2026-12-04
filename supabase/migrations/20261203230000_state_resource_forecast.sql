-- Server-side current resource forecast for the trade table. The client must
-- not compare a projection-only production estimate with server modifiers.
create or replace function fauxlore.state_resource_forecast(target_state integer)
returns table(resource_name text, production numeric, consumption numeric, available numeric)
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
      coalesce(contract_out.quantity,0)::numeric contract_out
    from cfg
    cross join owned_population
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource_row
    left join output on output.resource_name=resource_row->>'name'
    left join contract_out on contract_out.resource_name=resource_row->>'name'
  )
  select resource_name,production,consumption,
    greatest(0,production-consumption-contract_out)::numeric available
  from amounts
$fn$;
revoke all on function fauxlore.state_resource_forecast(integer) from public,anon,authenticated;

do $migration$
declare
  definition text;
  marker text;
  replacement text;
begin
  definition := pg_get_functiondef('fauxlore.trade_overview_api(text,text,jsonb,uuid)'::regprocedure);
  if position('current_resources' in definition)=0 then
    marker := $m$'resources',coalesce((select jsonb_agg(to_jsonb(r) order by r.resource_name)$m$;
    if position(marker in definition)=0 then
      raise exception 'trade_overview_api resources marker not found';
    end if;
    replacement := $m$'current_resources',coalesce((select jsonb_agg(to_jsonb(f) order by f.resource_name) from fauxlore.state_resource_forecast(target_state) f),'[]'::jsonb),$m$ || marker;
    execute replace(definition,marker,replacement);
  end if;
end
$migration$;

notify pgrst,'reload schema';
