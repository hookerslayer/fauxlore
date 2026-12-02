-- Рейтинги государств без раскрытия значений.
create or replace function fauxlore.state_rankings()
returns jsonb language sql stable security definer set search_path='' as $fn$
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
    coalesce((fauxlore.state_indicators(s.state_id)->>'total_development')::numeric,0) development,
    coalesce((fauxlore.state_indicators(s.state_id)->>'population')::numeric,0) population,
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
$fn$;
revoke all on function fauxlore.state_rankings() from public;
grant execute on function fauxlore.state_rankings() to authenticated;
notify pgrst,'reload schema';
