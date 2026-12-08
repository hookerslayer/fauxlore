-- 2026.12.06: содержание фортов, стен и портов, надбавка за недозаполненный
-- гарнизон, Судья в постах Стены, престиж в снимке модификаторов.

-- 1. Базовое содержание укреплений удвоено; гарнизон региона, заполненный
-- меньше чем на 30%, платит за укрепления в 1,5 раза больше. Городские и
-- столичная крепости надбавку не получают.
create or replace function fauxlore.garrison_site_upkeep(province_key integer)
 returns numeric
 language sql
 stable security definer
 set search_path to ''
as $function$
with site as (
  select g.*,
    p.province_type,
    coalesce(g.state_id,owner.category_id) as modifier_state,
    (select coalesce(sum(u.quantity),0) from fauxlore.garrison_units u where u.province_id=g.province_id) as garrison_units,
    fauxlore.garrison_capacity(g.province_id) as capacity
  from fauxlore.garrison_sites g
  join fauxlore.provinces p on p.id=g.province_id
  left join fauxlore.province_values owner on owner.province_id=g.province_id and owner.layer='states'
  where g.province_id=province_key
), base as (
  select coalesce((select sum(round(u.quantity*c.upkeep*.4,2)) from fauxlore.garrison_units u
      join fauxlore.military_unit_catalog c on c.id=u.unit_id where u.province_id=s.province_id),0) as troop_cost,
    greatest(0,(case s.fort_level when 1 then 200 when 2 then 400 when 3 then 600 when 4 then 800 else 0 end)
      -case when s.free_fort then 600 else 0 end)
    +greatest(0,(case s.wall_level when 1 then 600 when 2 then 1000 when 3 then 1400 else 0 end)
      -case when s.free_wall then 600 else 0 end) as fort_cost,
    case
      when s.province_type in ('Городская','Столичная') then 1
      when s.capacity>0 and s.garrison_units>=s.capacity*0.3 then 1
      else 1.5
    end as garrison_factor,
    s.modifier_state,s.province_id from site s
)
select floor(greatest(0,base.troop_cost)*(1+fauxlore.state_permanent_modifier_total(
    base.modifier_state,array['garrison_upkeep'],base.province_id,null))*fauxlore.state_cost_multiplier(base.modifier_state))
  +floor(greatest(0,base.fort_cost)*base.garrison_factor*(1+fauxlore.state_permanent_modifier_total(
    base.modifier_state,array['fortification_upkeep'],base.province_id,null))*fauxlore.state_cost_multiplier(base.modifier_state))
from base
$function$;

-- 2. Базовое содержание порта удвоено: 200 -> 400 G за ход.
create or replace function fauxlore.port_upkeep(target_state integer)
 returns numeric
 language sql
 stable security definer
 set search_path to ''
as $function$
 select coalesce(sum(floor(400*fauxlore.state_cost_multiplier(target_state)*greatest(0,1+fauxlore.state_permanent_modifier_total(target_state,array['port_upkeep'],null,null)+coalesce((select sum(a.value) from fauxlore.admin_modifier_assignments a cross join fauxlore.game_calendar g where a.state_id=target_state and a.modifier_key='port_upkeep' and a.target_scope='marker' and a.target_marker_id=m.id and (a.expires_year is null or (g.year*10000+g.turn)<(a.expires_year*10000+a.expires_turn))),0)))),0)
 from fauxlore.map_markers m left join fauxlore.military_port_builds b on b.marker_id=m.id
 where m.type='port' and coalesce(m.state_id,b.state_id)=target_state
$function$;

-- 3. Показатель содержания порта в военном снимке.
do $migration$
declare definition text;
begin
  definition:=pg_get_functiondef('public.military_api(text,integer,jsonb)'::regprocedure);
  if position($old$'port_upkeep_per_turn',floor(200*fauxlore.state_cost_multiplier(sid))$old$ in definition)=0 then
    raise exception 'military_api port upkeep marker not found';
  end if;
  definition:=replace(definition,
    $old$'port_upkeep_per_turn',floor(200*fauxlore.state_cost_multiplier(sid))$old$,
    $new$'port_upkeep_per_turn',floor(400*fauxlore.state_cost_multiplier(sid))$new$);
  execute definition;
end
$migration$;

-- 4. Престиж государства в снимке модификаторов (для вердикта).
do $migration$
declare definition text;
begin
  definition:=pg_get_functiondef('fauxlore.admin_modifiers_api(text,jsonb)'::regprocedure);
  if position($old$'treasury',(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=c.id and t.estate='Корона'))$old$ in definition)=0 then
    raise exception 'admin snapshot treasury marker not found';
  end if;
  definition:=replace(definition,
    $old$'treasury',(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=c.id and t.estate='Корона'))$old$,
    $new$'treasury',(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=c.id and t.estate='Корона'),'prestige',(select coalesce(sp.prestige,0) from fauxlore.state_profiles sp where sp.state_id=c.id))$new$);
  execute definition;
end
$migration$;

-- 5. Судья автора поста (или администратор, если судья не назначен).
do $migration$
declare definition text;
begin
  definition:=pg_get_functiondef('fauxlore.wall_api(text,jsonb)'::regprocedure);
  if position($old$'role',a.role,'state',coalesce(s.name,p.state_name),$old$ in definition)=0 then
    raise exception 'wall list role marker not found';
  end if;
  definition:=replace(definition,
    $old$'role',a.role,'state',coalesce(s.name,p.state_name),$old$,
    $new$'role',a.role,'state',coalesce(s.name,p.state_name),
      'judge',coalesce((select string_agg(j.nickname,', ' order by j.nickname) from fauxlore.judge_assignments ja join fauxlore.accounts j on j.id=ja.judge_id where ja.player_id=p.account_id),(select ad.nickname from fauxlore.accounts ad where ad.role='admin' order by ad.id limit 1)),
      'judge_is_admin',not exists(select 1 from fauxlore.judge_assignments ja where ja.player_id=p.account_id),$new$);
  execute definition;
end
$migration$;

notify pgrst,'reload schema';
