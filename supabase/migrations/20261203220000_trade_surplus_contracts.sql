-- Trade availability must not offer resources already committed to accepted
-- agreements. Zone export remains a residual and can be displaced by a new
-- contract, so it is not subtracted here.
create or replace function fauxlore.trade_resource_surplus(state_value integer, resource_value text)
returns numeric language sql stable security definer set search_path='' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  resource_config as (select r from cfg cross join lateral jsonb_array_elements(cfg.config->'resources') r where r->>'name'=resource_value limit 1),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric amount from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=state_value
    where p.kind='land'
  ),
  contract_out as (
    select coalesce(sum((good->>'quantity')::numeric),0)::numeric amount
    from fauxlore.trade_agreements a
    cross join lateral jsonb_array_elements(
      case when a.from_state_id=state_value then coalesce(a.terms->'from_goods','[]'::jsonb)
           when a.to_state_id=state_value then coalesce(a.terms->'to_goods','[]'::jsonb)
           else '[]'::jsonb end
    ) good
    where a.status='accepted'
      and (a.from_state_id=state_value or a.to_state_id=state_value)
      and good->>'name'=resource_value
  ),
  output as (
    select coalesce(sum(o.amount),0)::numeric amount
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    cross join lateral fauxlore.province_slot_output(p.id) o
    where p.kind='land' and o.resource_name=resource_value
      and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else ov.category_id end)=state_value
  )
  select coalesce(output.amount,0)-coalesce(contract_out.amount,0)-floor(owned_population.amount/10*(resource_config.r->>'consumption')::numeric*greatest(0,1+fauxlore.state_permanent_modifier_total(state_value,array['consumption','other_consumption','precious_consumption'],null,resource_value)))
  from output cross join owned_population cross join resource_config cross join contract_out
$fn$;
revoke all on function fauxlore.trade_resource_surplus(integer,text) from public,anon,authenticated;

notify pgrst,'reload schema';
