-- Compute all resource balances in one pass per state instead of scanning
-- province slots once for every resource.
create or replace function fauxlore.state_resource_balances(target_state integer)
returns table(resource_name text, amount numeric, status text)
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
    select o.resource_name,sum(o.amount)::numeric amount
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    cross join lateral fauxlore.province_slot_output_base(p.id) o
    where p.kind='land'
      and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end)=target_state
    group by o.resource_name
  ),
  amounts as (
    select resource->>'name' resource_name,
      (coalesce(output.amount,0)
        - floor(owned_population.population/10*(resource->>'consumption')::numeric*
          greatest(0,1+fauxlore.state_permanent_modifier_total_base(
            target_state,array['consumption','other_consumption','precious_consumption'],null,resource->>'name'))))::numeric amount
    from cfg
    cross join owned_population
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource
    left join output on output.resource_name=resource->>'name'
  )
  select resource_name,amount,
    case when amount<=-100 then 'deficit' when amount>=500 then 'surplus' else 'normal' end status
  from amounts
$fn$;
revoke all on function fauxlore.state_resource_balances(integer) from public,anon,authenticated;

notify pgrst,'reload schema';
