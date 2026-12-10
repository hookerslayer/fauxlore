-- 2026.12.10: рейтинг государств больше не считает полные индикаторы дважды на государство.
-- Население и развитие берутся из общего источника state_land_totals, который использует и база индикаторов.

CREATE OR REPLACE FUNCTION fauxlore.state_land_totals(target_state integer) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  with owned as (
    select p.population,p.province_type,p.development
    from fauxlore.provinces p
    join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
    where p.kind='land' and v.category_id=target_state
  )
  select jsonb_build_object(
    'province_count',count(*),
    'population',coalesce(sum(population),0),
    'urban',coalesce(sum(population*case province_type when 'Столичная' then .35 when 'Городская' then .2 else 0 end),0),
    'development',sum(development),
    'missing_development',count(*) filter (where development is null))
  from owned
$$;
CREATE OR REPLACE FUNCTION fauxlore.state_indicators_base_cached_loyalties(target_state integer, cached_loyalties jsonb)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
with cfg as (select config from fauxlore.economy_parameters where singleton),
owned as (
  select p.* from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
  where p.kind='land' and v.category_id=target_state
), aggregates as (
  select (t->>'province_count')::integer province_count,(t->>'population')::numeric population,
    (t->>'urban')::numeric urban,(t->>'development')::numeric development,
    (t->>'missing_development')::integer missing_development
  from (select fauxlore.state_land_totals(target_state) t) lt
), development_load as (
  select coalesce(sum(greatest(0,coalesce(p.development,0))*coalesce(r.dev_limit_weight,1)),0) as load
  from owned p
  left join fauxlore.province_type_rules r on r.province_type=p.province_class
), relevant as (
  select p.*,case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
    then case when lower(p.occupation)=lower(target.name) then .5 else 0 end
    else case when ov.category_id=target_state then 1 else 0 end end share,
    rv.category_id race_id,rel.category_id religion_id
  from fauxlore.provinces p
  left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
  left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
  join fauxlore.map_categories target on target.layer='states' and target.id=target_state
  left join fauxlore.province_values rv on rv.province_id=p.id and rv.layer='races'
  left join fauxlore.province_values rel on rel.province_id=p.id and rel.layer='religions'
  where p.kind='land' and (ov.category_id=target_state or lower(p.occupation)=lower(target.name))
), relevant_values as materialized (
  select p.*,fauxlore.province_value_for_state(p.id,target_state) cached_state_value from relevant p where p.share>0
), estates as (
  select e.name,coalesce(g.status,fauxlore.estate_status_for(target_state,e.name)) status,coalesce(g.loyalty,.5) loyalty,
    coalesce(sum(p.cached_state_value*ep.population/nullif(p.population,0)*case coalesce(g.status,fauxlore.estate_status_for(target_state,e.name)) when 'Ключевое' then 3 when 'Значимое' then 1.5 when 'Бесправное' then .25 else 1 end),0) weight,
    coalesce(sum(ep.population*p.share*fauxlore.estate_tax_rate(target_state,e.name,cfg.config)),0) actual,
    coalesce(sum(ep.population*p.share*(cfg.config#>>array['estateTaxRates',e.name])::numeric),0) baseline
  from unnest(array['Знать','Духовенство','Горожане','Крестьяне']) e(name) cross join cfg
  left join relevant_values p on true
  left join lateral fauxlore.estate_population(coalesce(p.province_class,p.province_type),p.population) ep on ep.estate=e.name
  left join fauxlore.state_group_politics g on g.state_id=target_state and g.group_type='estate' and g.group_key=e.name
  group by e.name,g.status,g.loyalty
), influences as (
  select *,case when privileged_weight>0 and powerless_weight>total_weight*.1 then
    case when status='Бесправное' then .1*adjusted_weight/nullif(powerless_weight,0)
      else .9*adjusted_weight/nullif(privileged_weight,0) end
    else coalesce(adjusted_weight/nullif(total_weight,0),0) end influence
  from (select weighted.*,sum(adjusted_weight) over() total_weight,
    sum(adjusted_weight) filter(where status='Бесправное') over() powerless_weight,
    coalesce(sum(adjusted_weight) filter(where status is distinct from 'Бесправное') over(),0) privileged_weight
    from (select estates.*,weight*case when name='Крестьяне' then greatest(0,1+fauxlore.state_permanent_modifier_total(target_state,array['peasant_influence'],null,null)) else 1 end adjusted_weight from estates) weighted) totals
), loyalties as (select * from jsonb_to_recordset(cached_loyalties) as l(name text, status text, effective_loyalty numeric, influence numeric)), estate_block as (
  select greatest(0,least(1,.5+sum(influence*(effective_loyalty-.6)*2*
    case status when 'Ключевое' then 1.5 when 'Значимое' then 1 when 'Бесправное' then .25 else 0 end+fauxlore.state_permanent_modifier_total(target_state,array[case name when 'Знать' then 'nobility_stabilization' when 'Духовенство' then 'clergy_stabilization' when 'Горожане' then 'burgher_stabilization' when 'Крестьяне' then 'peasant_stabilization' end],null,null)))) value from loyalties
), groups as (
  select v.layer,v.category_id,sum(p.population)::numeric population from owned p
  join fauxlore.province_values v on v.province_id=p.id and v.layer in ('races','religions') group by v.layer,v.category_id
), group_blocks as (
  select l.layer,greatest(0,least(1,case l.layer when 'religions' then .2 else 0 end+
    coalesce(sum(g.population/nullif(t.population,0)*(greatest(0,least(1,coalesce(gp.loyalty,.5)+fauxlore.group_status_loyalty_modifier(target_state,case l.layer when 'races' then 'race' else 'religion' end,g.category_id)+fauxlore.state_group_permanent_loyalty(target_state,case l.layer when 'races' then 'race' else 'religion' end,g.category_id)))-.5)*2),0))) value
  from (values('races'),('religions')) l(layer)
  left join groups g on g.layer=l.layer
  left join (select layer,sum(population) population from groups group by layer) t on t.layer=l.layer
  left join fauxlore.state_group_politics gp on gp.state_id=target_state and gp.group_key=g.category_id::text
    and gp.group_type=case l.layer when 'races' then 'race' else 'religion' end
  group by l.layer
)
select jsonb_build_object('state_id',target_state,'population',a.population,'urban_population',a.urban,
  'rural_population',a.population-a.urban,'urbanization',coalesce(a.urban/nullif(a.population,0),0),
  'province_count',a.province_count,'total_development',case when a.province_count=0 then 0 else a.development end,
  'missing_development_count',a.missing_development,
  'development_limit_base',sp.development_limit,
  'development_limit_modifier',fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null),
  'development_limit',greatest(0,sp.development_limit+fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null)),
  'development_load',dl.load,'overload',greatest(0,dl.load-greatest(0,sp.development_limit+fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null))),
  'overload_ratio',case when greatest(0,sp.development_limit+fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null))>0 then greatest(0,dl.load-greatest(0,sp.development_limit+fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null)))::numeric/greatest(0,sp.development_limit+fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null)) else null end,
  'stability',greatest(0,least(1,(eb.value+(select sum(value) from group_blocks))/3+fauxlore.state_permanent_modifier_total(target_state,array['state_stability_flat'],null,null))),
  'stability_blocks',jsonb_build_object('estate',eb.value,'race',(select value from group_blocks where layer='races'),'religion',(select value from group_blocks where layer='religions')),
  'crime',fauxlore.effective_social_rate(target_state,'crime',sp.crime),'corruption',fauxlore.effective_social_rate(target_state,'corruption',sp.corruption))
from aggregates a cross join development_load dl cross join estate_block eb join fauxlore.state_profiles sp on sp.state_id=target_state
$$

;
CREATE OR REPLACE FUNCTION fauxlore.state_rankings()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $$
with cfg as (select config from fauxlore.economy_parameters where singleton=true),
latest as (select year,turn from fauxlore.trade_state_resource_turns order by year desc,turn desc limit 1),
metrics as (
  select s.state_id,c.name state_name,coalesce(a.nickname,'—') player,
    coalesce((select sum(g.gross) from fauxlore.provinces p
      join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states' and ov.category_id=s.state_id
      cross join lateral fauxlore.province_estate_gross_tax(p.id,s.state_id,1,cfg.config) g),0) taxes,
    coalesce((select sum(o.amount*(r.r->>'value')::numeric) from fauxlore.provinces p
      join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states' and ov.category_id=s.state_id
      cross join lateral fauxlore.province_slot_output(p.id) o
      cross join lateral (select r from jsonb_array_elements(cfg.config->'resources') r where r->>'name'=o.resource_name limit 1) r),0) production,
    coalesce((select sum(duty_income) from fauxlore.trade_state_resource_turns t where t.state_id=s.state_id and (t.year,t.turn)=(l.year,l.turn)),0)
      +coalesce((select sum(local_income+export_income) from fauxlore.trade_zone_income_turns z where z.state_id=s.state_id and (z.year,z.turn)=(l.year,l.turn)),0) trade,
    coalesce(case when (lt.t->>'province_count')::integer=0 then 0 else (lt.t->>'development')::numeric end,0) development,
    coalesce((lt.t->>'population')::numeric,0) population,
    coalesce(s.prestige,0) prestige,
    coalesce(s.recruits,0) recruits,
    coalesce((select sum(u.quantity) from fauxlore.military_formations f
      join fauxlore.military_formation_units u on u.formation_id=f.id
      where f.state_id=s.state_id and f.active),0) army
  from fauxlore.state_profiles s
  join fauxlore.map_categories c on c.layer='states' and c.id=s.state_id
  left join lateral (select a.nickname from fauxlore.accounts a
    join fauxlore.account_states ast on ast.account_id=a.id and ast.layer='states' and ast.state_id=s.state_id
    order by a.id limit 1) a on true
  cross join lateral (select fauxlore.state_land_totals(s.state_id) t) lt
  cross join cfg cross join latest l
),
values_by_metric as (
  select 'income' metric,'Общие доходы' title,state_id,state_name,player,taxes+trade value from metrics
  union all select 'prestige','Престиж',state_id,state_name,player,prestige from metrics
  union all select 'taxes','Налоги',state_id,state_name,player,taxes from metrics
  union all select 'production','Производство',state_id,state_name,player,production from metrics
  union all select 'trade','Торговля',state_id,state_name,player,trade from metrics
  union all select 'development','Развитие',state_id,state_name,player,development from metrics
  union all select 'recruits','Рекруты',state_id,state_name,player,recruits from metrics
  union all select 'army','Армия',state_id,state_name,player,army from metrics
  union all select 'population','Население',state_id,state_name,player,population from metrics
),
ranked as (
  select metric,title,rank() over(partition by metric order by value desc,state_name) place,state_name,player
  from values_by_metric
)
select jsonb_object_agg(metric,jsonb_build_object('title',title,'rows',rows)) from (
  select metric,title,jsonb_agg(jsonb_build_object('rank',place,'state_name',state_name,'player',player) order by place,state_name) rows
  from ranked group by metric,title
) x
$$

;
notify pgrst,'reload schema';
