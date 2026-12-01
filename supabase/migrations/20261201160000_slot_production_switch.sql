-- Этап 2.2c: живое производство читает три ячейки и класс провинции.
-- Заменяются только расчётные CTE в торговых функциях и trade_resource_surplus.
do $migration$
declare
  fn text; start_pos integer; end_pos integer; start_marker text; end_marker text; replacement text;
begin
  fn:=pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  start_marker:=$m$  province_output as ($m$;
  end_marker:=$m$  production as ($m$;
  start_pos:=position(start_marker in fn); end_pos:=position(end_marker in fn);
  if start_pos=0 or end_pos<=start_pos then raise exception 'clear_trade_zones production block changed'; end if;
  replacement:=$m$  province_output as (
    select case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else owner.id end state_id,
      zone.category_id zone_id,o.resource_name,o.amount
    from fauxlore.provinces p
    join fauxlore.province_values zone on zone.province_id=p.id and zone.layer='trade'
    cross join lateral fauxlore.province_slot_output(p.id) o
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    where p.kind='land' and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else owner.id end) is not null
  ),
$m$;
  execute left(fn,start_pos-1)||replacement||substr(fn,end_pos);
end $migration$;

do $migration$
declare
  fn text; start_pos integer; end_pos integer; start_marker text; end_marker text; replacement text;
begin
  fn:=pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  start_marker:=$m$  produced as ($m$;
  end_marker:=$m$population as ($m$;
  start_pos:=position(start_marker in fn); end_pos:=position(end_marker in fn);
  if start_pos=0 or end_pos<=start_pos then raise exception 'finish_trade_value_turn production block changed'; end if;
  replacement:=$m$  produced as (
    select case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else owner.id end state_id,
      o.resource_name,o.amount
    from fauxlore.provinces p
    join fauxlore.province_values zv on zv.province_id=p.id and zv.layer='trade'
    cross join lateral fauxlore.province_slot_output(p.id) o
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    where p.kind='land'
  ),
$m$;
  execute left(fn,start_pos-1)||replacement||substr(fn,end_pos);
end $migration$;

create or replace function fauxlore.trade_resource_surplus(state_value integer, resource_value text)
returns numeric language sql stable security definer set search_path='' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  resource_config as (select r from cfg cross join lateral jsonb_array_elements(cfg.config->'resources') r where r->>'name'=resource_value limit 1),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric amount from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=state_value
    where p.kind='land'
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
  select coalesce(output.amount,0)-floor(owned_population.amount/10*(resource_config.r->>'consumption')::numeric*greatest(0,1+fauxlore.state_permanent_modifier_total(state_value,array['consumption','other_consumption','precious_consumption'],null,resource_value)))
  from output cross join owned_population cross join resource_config
$fn$;
revoke all on function fauxlore.trade_resource_surplus(integer,text) from public,anon,authenticated;

notify pgrst,'reload schema';
