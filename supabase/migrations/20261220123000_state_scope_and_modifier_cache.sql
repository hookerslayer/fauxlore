-- Ускорение государственных вкладок: постоянные модификаторы государства
-- переиспользуются до изменения ревизии, а снимок военного дела больше не
-- возвращает администратору все сухопутные провинции мира.
begin;

create table if not exists fauxlore.state_permanent_modifier_cache (
  state_id integer primary key,
  revision text not null,
  base_rows jsonb,
  modifier_rows jsonb,
  updated_at timestamp with time zone default now() not null
);
alter table fauxlore.state_permanent_modifier_cache enable row level security;
revoke all on table fauxlore.state_permanent_modifier_cache from public, anon, authenticated;

create or replace function fauxlore.state_permanent_modifiers_base(target_state integer)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $function$
declare
  current_revision text;
  cached jsonb;
  computed jsonb;
begin
  if target_state is null then return '[]'::jsonb; end if;

  select coalesce((select value_json#>>'{}' from fauxlore._settings where key='data_revision'),'')||':'||
         coalesce((select value_json#>>'{}' from fauxlore._settings where key='live_revision'),'')
    into current_revision;

  select base_rows into cached
  from fauxlore.state_permanent_modifier_cache
  where state_id=target_state and revision=current_revision;
  if cached is not null then return cached; end if;

  with state_row as (
    select sp.principles,sp.state_id from fauxlore.state_profiles sp where sp.state_id=target_state
  ), present_groups as (
    select distinct v.layer source_kind,c.name source_key
    from fauxlore.province_values owner_value
    join fauxlore.provinces p on p.id=owner_value.province_id and p.kind='land'
    join fauxlore.province_values v on v.province_id=p.id and v.layer in ('races','religions')
    join fauxlore.map_categories c on c.layer=v.layer and c.id=v.category_id
    where owner_value.layer='states' and owner_value.category_id=target_state
  ), active as (
    select d.* from fauxlore.permanent_modifier_definitions d cross join state_row s
    where (d.source_kind in ('authority','structure','economy','military') and
      case d.source_kind when 'authority' then s.principles->>'authority' when 'structure' then s.principles->>'structure'
        when 'economy' then s.principles->>'economy' when 'military' then s.principles->>'military' end=d.source_key)
      or (d.source_kind='race' and exists(
        select 1 from fauxlore.state_profiles sp3
        join fauxlore.map_categories c3 on c3.layer='races' and c3.id=sp3.official_race_id
        where sp3.state_id=s.state_id and c3.name=d.source_key))
      or (d.source_kind='religion' and exists(
        select 1 from fauxlore.state_profiles sp2
        join fauxlore.map_categories c2 on c2.layer='religions' and c2.id=sp2.official_religion_id
        where sp2.state_id=s.state_id and c2.name=d.source_key))
  ), modifiers as (
    select d.source_kind,d.source_key,d.value,d.modifier_key,d.effect,d.unit,d.scope,d.condition_text,
      case d.source_kind when 'authority' then 1 when 'structure' then 2 when 'economy' then 3 when 'military' then 4 when 'race' then 5 else 6 end sort_order,
      null::integer target_province_id,null::integer target_trade_zone_id,null::integer expires_year,null::integer expires_turn
    from active d
    union all
    select 'admin',a.source,a.value,a.modifier_key,a.effect,a.unit,
      case a.target_scope when 'state' then 'Государство' when 'province' then 'Провинция' when 'capital' then 'Область:Столица' when 'cities' then 'Область:Города' when 'regions' then 'Область:Регионы' when 'race' then 'Область:Раса:'||a.target_group_id when 'religion' then 'Область:Религия:'||a.target_group_id when 'marker' then 'Область:Порт:'||a.target_marker_id end,'',7,a.province_id,null::integer,a.expires_year,a.expires_turn
    from fauxlore.admin_modifier_assignments a cross join fauxlore.game_calendar g
    where a.state_id=target_state
      and (a.province_id is null or exists(select 1 from fauxlore.province_values owner where owner.province_id=a.province_id and owner.layer='states' and owner.category_id=target_state))
      and (a.expires_year is null or (g.year*10000+g.turn)<(a.expires_year*10000+a.expires_turn))
    union all
    select 'admin_global',gm.source,gm.value,gm.modifier_key,gm.effect,gm.unit,gm.scope,gm.condition_text,8,
      null::integer,gm.trade_zone_id,gm.expires_year,gm.expires_turn
    from fauxlore.admin_global_modifiers gm cross join fauxlore.game_calendar g
    where (gm.target_kind='state_group' and target_state=any(gm.state_ids)
        or gm.target_kind='trade_zone' and exists(
          select 1 from fauxlore.province_values owner
          join fauxlore.province_values zone on zone.province_id=owner.province_id and zone.layer='trade' and zone.category_id=gm.trade_zone_id
          where owner.layer='states' and owner.category_id=target_state))
      and (gm.expires_year is null or (g.year*10000+g.turn)<(gm.expires_year*10000+gm.expires_turn))
    union all
    select 'trait',td.name,(e->>'value')::numeric,e->>'key',coalesce(e->>'label',e->>'key'),coalesce(e->>'unit',''),'Государство','',9,
      null::integer,null::integer,null::integer,null::integer
    from fauxlore.state_characters ch
    join fauxlore.character_traits ct on ct.character_id=ch.id
    join fauxlore.trait_definitions td on td.key=ct.trait_key and td.active
    cross join lateral jsonb_array_elements(td.effects) e
    where ch.state_id=target_state and ch.is_current_ruler and ch.alive
      and (e->>'key') not in ('death_chance','birth_chance')
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'source_kind',source_kind,'source',source_key,'key',modifier_key,'effect',effect,'value',value,
    'unit',unit,'scope',scope,'condition',condition_text,'status','Активен',
    'duration',case when expires_year is null then 'Постоянный' else 'До хода '||expires_turn||' ('||expires_year||')' end,
    'target_province_id',target_province_id,'target_trade_zone_id',target_trade_zone_id)
    order by sort_order,source_key,modifier_key), '[]'::jsonb) || coalesce((
      select jsonb_agg(jsonb_build_object('source_kind','admin','source',e.title,'key',f.modifier_key,
        'effect',f.effect,'value',f.value,'unit',f.unit,
        'scope',case f.scope when 'province' then 'Провинция' else 'Государство' end,
        'condition','','status','Активен',
        'duration',case when e.remaining_turns is null then 'Постоянный' else e.remaining_turns||' ход.' end,
        'target_province_id',case when f.scope='province' then e.province_id else null end,
        'target_trade_zone_id',null,'local_event_id',e.id) order by e.id,f.id)
      from fauxlore.local_events e join fauxlore.local_event_effects f on f.event_id=e.id
      join fauxlore.provinces ep on ep.id=e.province_id
      left join fauxlore.province_values v on v.layer='states' and v.province_id=e.province_id
      join fauxlore.map_categories target on target.layer='states' and target.id=target_state
      where e.ended_at is null and (v.category_id=target_state or
        (f.scope='province' and lower(ep.occupation)=lower(target.name)))), '[]'::jsonb) || coalesce((select jsonb_agg(jsonb_build_object('source_kind','admin_history','source',e.source,'key','instant_'||e.effect_key,'effect',case e.effect_key when 'population' then 'Разовое изменение населения' else 'Разовое изменение развития' end,'value',e.value,'unit',case e.effect_key when 'population' then 'чел.' else 'ур.' end,'scope',p.name,'condition','','status','Применён','duration','Разовое','target_province_id',e.province_id,'target_trade_zone_id',null) order by e.created_at desc,e.id desc) from fauxlore.instant_modifier_events e join fauxlore.provinces p on p.id=e.province_id where e.state_id=target_state),'[]'::jsonb) || coalesce((select jsonb_agg(jsonb_build_object('source_kind','admin_history','source',e.source,'key','instant_resource_'||e.resource,'effect',case e.resource when 'treasury' then 'Разовое изменение Казны · '||e.estate else 'Разовое изменение Престижа' end,'value',e.value,'unit',case e.resource when 'treasury' then 'G' else 'ОП' end,'scope','Государство','condition','','status','Применён','duration','Разовое','target_province_id',null,'target_trade_zone_id',null) order by e.created_at desc,e.id desc) from fauxlore.instant_resource_modifier_events e where e.state_id=target_state),'[]'::jsonb)
  into computed
  from modifiers;

  insert into fauxlore.state_permanent_modifier_cache(state_id,revision,base_rows,updated_at)
  values(target_state,current_revision,computed,now())
  on conflict(state_id) do update
    set revision=excluded.revision,
        base_rows=excluded.base_rows,
        modifier_rows=case when fauxlore.state_permanent_modifier_cache.revision=excluded.revision
          then fauxlore.state_permanent_modifier_cache.modifier_rows else null end,
        updated_at=excluded.updated_at;
  return computed;
end
$function$;

create or replace function fauxlore.state_permanent_modifiers(target_state integer)
returns jsonb
language plpgsql
volatile
security definer
set search_path to ''
as $function$
declare
  current_revision text;
  cached jsonb;
  computed jsonb;
begin
  if target_state is null then return '[]'::jsonb; end if;

  select coalesce((select value_json#>>'{}' from fauxlore._settings where key='data_revision'),'')||':'||
         coalesce((select value_json#>>'{}' from fauxlore._settings where key='live_revision'),'')
    into current_revision;

  select modifier_rows into cached
  from fauxlore.state_permanent_modifier_cache
  where state_id=target_state and revision=current_revision;
  if cached is not null then return cached; end if;

  select coalesce(jsonb_agg(value order by ord),'[]'::jsonb) into computed
  from (
    select value,ord from jsonb_array_elements(fauxlore.state_permanent_modifiers_base(target_state))
      with ordinality as t(value,ord)
    union all
    select value,1000+ord from jsonb_array_elements(fauxlore.state_resource_modifier_rows(target_state))
      with ordinality as t(value,ord)
  ) rows;

  insert into fauxlore.state_permanent_modifier_cache(state_id,revision,modifier_rows,updated_at)
  values(target_state,current_revision,computed,now())
  on conflict(state_id) do update
    set revision=excluded.revision,
        modifier_rows=excluded.modifier_rows,
        base_rows=case when fauxlore.state_permanent_modifier_cache.revision=excluded.revision
          then fauxlore.state_permanent_modifier_cache.base_rows else null end,
        updated_at=excluded.updated_at;
  return computed;
end
$function$;

drop trigger if exists fauxlore_live_revision on fauxlore.permanent_modifier_definitions;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.permanent_modifier_definitions for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.admin_modifier_assignments;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.admin_modifier_assignments for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.admin_global_modifiers;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.admin_global_modifiers for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.character_traits;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.character_traits for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.trait_definitions;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.trait_definitions for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.local_events;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.local_events for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.local_event_effects;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.local_event_effects for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.instant_modifier_events;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.instant_modifier_events for each statement execute function fauxlore.bump_live_revision();
drop trigger if exists fauxlore_live_revision on fauxlore.instant_resource_modifier_events;
create trigger fauxlore_live_revision after insert or delete or update on fauxlore.instant_resource_modifier_events for each statement execute function fauxlore.bump_live_revision();

CREATE OR REPLACE FUNCTION public.military_api(action text, target_state integer DEFAULT NULL::integer, payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare account_row fauxlore.accounts; sid integer; is_admin boolean; province_key integer; unit_row fauxlore.military_unit_catalog;
 formation_key bigint; group_row fauxlore.mercenary_groups; request_row fauxlore.military_diplomacy;
 amount integer; price numeric; reserve integer; crown numeric; target_id integer; new_id bigint; relation text; indicator_snapshot jsonb; control_modifier numeric; local_control_modifiers boolean;
begin
 account_row:=fauxlore.current_account(); is_admin:=account_row.role='admin';
 sid:=coalesce(target_state,(select state_id from fauxlore.account_states where account_id=account_row.id order by state_id limit 1));
 if sid is null and action not in ('catalog','admin_queue') then raise sqlstate '22023' using message='Не выбрано государство'; end if;
 if action not in ('catalog','admin_queue') and not is_admin and not exists
  (select 1 from fauxlore.account_states where account_id=account_row.id and state_id=sid) then
  raise sqlstate '42501' using message='Нет доступа к государству'; end if;
 if action in ('hire','assign_leader') and exists(select 1 from fauxlore.colonization_missions cm where cm.status='active' and cm.fleet_id=(payload->>'formation_id')::bigint) then
  raise sqlstate '22023' using message='Флотилия занята колонизационной миссией'; end if;
if action='snapshot' then
  indicator_snapshot:=fauxlore.state_indicators(sid);
  control_modifier:=fauxlore.state_permanent_modifier_total(sid,array['control_modifier_pp'],NULL,NULL);
  local_control_modifiers:=EXISTS(SELECT 1 FROM jsonb_array_elements(fauxlore.state_permanent_modifiers(sid)) modifier WHERE modifier->>'key'='control_modifier_pp' AND (modifier->>'target_province_id' IS NOT NULL OR coalesce(modifier->>'scope','')<>'Государство'));
  return jsonb_build_object(
   'state_id',sid,'is_admin',is_admin,'port_build_cost',floor(10000*fauxlore.state_cost_multiplier(sid)),'port_upkeep_per_turn',floor(800*fauxlore.state_cost_multiplier(sid)),
   'upkeep_breakdown',fauxlore.military_upkeep_summary(sid),'leader_prestige_cost',fauxlore.leader_prestige_cost(sid),'leader_hire_cost',floor(2500*greatest(1,
    (select count(*) from fauxlore.military_leaders where state_id=sid and status in ('active','wounded','captured'))
    -greatest(1,2+floor(coalesce((indicator_snapshot->>'population')::numeric,0)/1000000)::integer+
      case when coalesce((indicator_snapshot->>'stability')::numeric,.5)<.3 then -1
      when coalesce((indicator_snapshot->>'stability')::numeric,.5)>=.7 then 1 else 0 end+floor(fauxlore.state_permanent_modifier_total(sid,array['leader_limit_flat'],null,null))::integer)+2)*fauxlore.state_cost_multiplier(sid)),
   'recruits',(select recruits from fauxlore.state_profiles where state_id=sid),
   'recruitment',case when indicator_snapshot ? 'recruit_growth' and indicator_snapshot ? 'recruit_limit' then jsonb_build_object('recruit_growth',indicator_snapshot->'recruit_growth','recruit_limit',indicator_snapshot->'recruit_limit') else fauxlore.state_recruitment(sid) end,
   'leader_limit',greatest(1,2+floor(coalesce((indicator_snapshot->>'population')::numeric,0)/1000000)::integer+
     case when coalesce((indicator_snapshot->>'stability')::numeric,.5)<.3 then -1
       when coalesce((indicator_snapshot->>'stability')::numeric,.5)>=.7 then 1 else 0 end+floor(fauxlore.state_permanent_modifier_total(sid,array['leader_limit_flat'],null,null))::integer),
   'leader_limit',greatest(1,2+floor(coalesce((indicator_snapshot->>'population')::numeric,0)/1000000)::integer+
     case when coalesce((indicator_snapshot->>'stability')::numeric,.5)<.3 then -1
       when coalesce((indicator_snapshot->>'stability')::numeric,.5)>=.7 then 1 else 0 end+floor(fauxlore.state_permanent_modifier_total(sid,array['leader_limit_flat'],null,null))::integer),
   'crown',(select balance from fauxlore.state_treasuries where state_id=sid and estate='Корона'),
   'traditions',(select jsonb_build_object('land',fauxlore.effective_tradition(sid,'land'),'naval',fauxlore.effective_tradition(sid,'naval')) from fauxlore.military_traditions t where state_id=sid),
   'catalog',(with factors as materialized (select u.*,fauxlore.military_unit_cost_factor(sid,u.id,'hire') as _hire_factor,fauxlore.military_unit_cost_factor(sid,u.id,'upkeep') as _upkeep_factor from fauxlore.military_unit_catalog u where u.active and (u.state_id is null or u.state_id=sid)) select coalesce(jsonb_agg((to_jsonb(u)-'_hire_factor'-'_upkeep_factor')||jsonb_build_object('hire_factor',u._hire_factor,'upkeep_factor',u._upkeep_factor,'hire_price',floor(u.hire_cost*u._hire_factor),'upkeep_price',floor(u.upkeep*u._upkeep_factor)) order by u.domain,u.id),'[]'::jsonb) from factors u),
   'formations',(select coalesce(jsonb_agg(to_jsonb(f)||jsonb_build_object('city_company_id',(select cc.id from fauxlore.city_mercenary_companies cc where cc.formation_id=f.id and cc.status='hired'),'city_upkeep_price',(select fauxlore.city_mercenary_company_price(cc.id) from fauxlore.city_mercenary_companies cc where cc.formation_id=f.id and cc.status='hired'),'units',
     (select coalesce(jsonb_agg(jsonb_build_object('unit_id',fu.unit_id,'name',u.name,'quantity',fu.quantity,'upkeep',u.upkeep,'capacity',u.capacity,'unit_upkeep',floor(u.upkeep*fauxlore.military_unit_cost_factor(sid,u.id,'upkeep')),'total_upkeep',case when f.kind='regular' then floor(u.upkeep*fauxlore.military_unit_cost_factor(sid,u.id,'upkeep')*greatest(0,fu.quantity-case when u.name='Копейщик' then least(fu.quantity,coalesce(f.free_upkeep_quantity,0)) else 0 end)) when f.kind='militia' then floor(fu.quantity*u.upkeep*fauxlore.state_cost_multiplier(sid)) else 0 end) order by fu.unit_id),'[]'::jsonb)
      from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id where fu.formation_id=f.id)) order by f.id),'[]'::jsonb)
     from fauxlore.military_formations f where f.state_id=sid and f.active),
   'leaders',(select coalesce(jsonb_agg(to_jsonb(l) order by l.id),'[]'::jsonb) from fauxlore.military_leaders l where l.state_id=sid and l.status<>'dead'),
   'mercenaries',(select coalesce(jsonb_agg(to_jsonb(g)||jsonb_build_object('hire_price',floor(g.price*greatest(0,1+fauxlore.state_permanent_modifier_total(sid,array['mercenary_hire_cost'],null,null))*fauxlore.state_cost_multiplier(sid)),'upkeep_price',g.price*greatest(0,1+fauxlore.state_permanent_modifier_total(sid,array['mercenary_upkeep'],null,null))*fauxlore.state_cost_multiplier(sid),'hired_by',
      (select state_id from fauxlore.military_formations f where f.mercenary_group_id=g.id and f.active limit 1)) order by g.id),'[]'::jsonb)
      from fauxlore.mercenary_groups g where g.active),
   'states',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'relation',
      case when c.id=sid then 'own' when exists(select 1 from fauxlore.military_wars w where w.active and
       ((w.attacker_id=sid and w.defender_id=c.id) or (w.defender_id=sid and w.attacker_id=c.id)) and not w.justified and w.attacker_id=sid) then 'unjustified_war'
       when exists(select 1 from fauxlore.military_wars w where w.active and
       ((w.attacker_id=sid and w.defender_id=c.id) or (w.defender_id=sid and w.attacker_id=c.id))) then 'justified_war' else 'peace' end) order by c.name),'[]'::jsonb)
      from fauxlore.map_categories c join fauxlore.state_profiles sp on sp.state_id=c.id where c.layer='states'),
   'diplomacy',(select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at desc),'[]'::jsonb)
     from fauxlore.military_diplomacy d where d.from_state_id=sid or d.to_state_id=sid),
   'battles',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'province_id',b.province_id,'province_name',p.name,'domain',b.domain,'year',b.year,'turn',b.turn,'participants',b.participants,'retreat_options',(select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'name',d.name) order by d.name),'[]'::jsonb) from fauxlore.map_adjacency adj join lateral jsonb_array_elements_text(adj.neighbors->b.province_id::text) neighbor(value) on true join fauxlore.provinces d on d.id=neighbor.value::integer where adj.singleton and d.kind=case when b.domain='naval' then 'sea' else 'land' end and fauxlore.military_province_mask_id((d.center->>0)::double precision,(d.center->>1)::double precision)=d.id)) order by b.created_at),'[]'::jsonb)
     from fauxlore.military_battles b join fauxlore.provinces p on p.id=b.province_id where b.status='pending' and (is_admin or exists(select 1 from jsonb_array_elements(b.participants) participant where (participant->>'state_id')::integer=sid))),
   'provinces',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'kind',p.kind,'type',p.province_type,'owned',pv.category_id=sid,
      'capital',exists(select 1 from fauxlore.map_markers m where m.province_id=p.id and m.type='capital'),
      'city',exists(select 1 from fauxlore.map_markers m where m.province_id=p.id and m.type='city'),
      'port',exists(select 1 from fauxlore.map_markers m join fauxlore.map_adjacency a on a.singleton join lateral jsonb_array_elements_text(a.neighbors->m.province_id::text) n(value) on true join fauxlore.province_values v on v.province_id=n.value::integer and v.layer='states' and v.category_id=sid where m.province_id=p.id and m.type='port' and m.state_id=sid),'controlled',coalesce((select c.id from fauxlore.map_categories c where c.layer='states' and lower(c.name)=lower(p.occupation)),pv.category_id)=sid and case when local_control_modifiers then fauxlore.effective_province_control(p.id,sid)=100 else greatest(0,least(100,coalesce(p.control,100)+100*control_modifier))=100 end,'neighbors',coalesce(adj.neighbors,'[]'::jsonb)) order by p.name),'[]'::jsonb)
      from fauxlore.provinces p left join fauxlore.province_values pv on pv.province_id=p.id and pv.layer='states'
      left join (select e.key::integer id,e.value neighbors from fauxlore.map_adjacency g cross join lateral jsonb_each(g.neighbors) e where g.singleton) adj on adj.id=p.id
      where pv.category_id=sid
        or exists(select 1 from fauxlore.military_formations f where f.state_id=sid and f.active and f.province_id=p.id)
        or (p.kind='land' and p.occupation is not null and lower(p.occupation)=lower((select c.name from fauxlore.map_categories c where c.layer='states' and c.id=sid)))
        or (p.kind='sea' and (
      exists(select 1 from fauxlore.military_formations f where f.state_id=sid and f.active and f.province_id=p.id)
      or exists(select 1 from fauxlore.military_battles b where b.province_id=p.id and b.status='pending')
      or exists(select 1 from fauxlore.map_markers m join fauxlore.map_adjacency a on a.singleton join lateral jsonb_array_elements_text(a.neighbors->m.province_id::text) n(value) on true join fauxlore.province_values v on v.province_id=n.value::integer and v.layer='states' and v.category_id=sid where m.province_id=p.id and m.type='port' and m.state_id=sid)
    ))
        or exists(select 1 from fauxlore.mercenary_groups g where g.active and g.city_province_id=p.id))
  );
 elsif action='diplomacy_snapshot' then
  return jsonb_build_object('state_id',sid,'states',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'relation',
      case when c.id=sid then 'own' when exists(select 1 from fauxlore.military_wars w where w.active and
       ((w.attacker_id=sid and w.defender_id=c.id) or (w.defender_id=sid and w.attacker_id=c.id)) and not w.justified and w.attacker_id=sid) then 'unjustified_war'
       when exists(select 1 from fauxlore.military_wars w where w.active and
       ((w.attacker_id=sid and w.defender_id=c.id) or (w.defender_id=sid and w.attacker_id=c.id))) then 'justified_war' else 'peace' end) order by c.name),'[]'::jsonb)
      from fauxlore.map_categories c join fauxlore.state_profiles sp on sp.state_id=c.id where c.layer='states'),
   'diplomacy',(select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at desc),'[]'::jsonb)
     from fauxlore.military_diplomacy d where d.from_state_id=sid or d.to_state_id=sid));
 elsif action='upkeep_snapshot' then
  return jsonb_build_object('upkeep_breakdown',fauxlore.military_upkeep_summary(sid));
 elsif action='admin_queue' then
  if not is_admin then raise sqlstate '42501' using message='Доступно только администратору'; end if;
  return jsonb_build_object('requests',(select coalesce(jsonb_agg(to_jsonb(d) order by d.created_at),'[]'::jsonb)
   from fauxlore.military_diplomacy d where d.status in ('awaiting_admin')));
 elsif action in ('hire','preview_hire') then
  amount:=coalesce((payload->>'quantity')::integer,0); province_key:=(payload->>'province_id')::integer;
  if amount<1 or amount>100000 then raise sqlstate '22023' using message='Укажите число юнитов от 1 до 100 000'; end if;
  select * into unit_row from fauxlore.military_unit_catalog where id=(payload->>'unit_id')::bigint and active and hireable and (state_id is null or state_id=sid);
  if not found then raise sqlstate '22023' using message='Тип юнита недоступен'; end if;
  if unit_row.domain='naval' then
   if not exists(select 1 from fauxlore.map_markers m join fauxlore.map_adjacency a on a.singleton
      join lateral jsonb_array_elements_text(a.neighbors->m.province_id::text) n(value) on true
      join fauxlore.province_values v on v.province_id=n.value::integer and v.layer='states' and v.category_id=sid
      where m.province_id=province_key and m.type='port' and m.state_id=sid) then
    raise sqlstate '22023' using message='Флот нанимается только в порту'; end if;
  else
   if not exists(select 1 from fauxlore.map_markers m join fauxlore.province_values pv on pv.province_id=m.province_id and pv.layer='states'
      where m.province_id=province_key and m.type in ('city','capital') and pv.category_id=sid) then
    raise sqlstate '22023' using message='Сухопутные и осадные юниты нанимаются в своих городах'; end if;
  end if;
  if unit_row.prerequisite='tumens' and not exists(select 1 from fauxlore.state_profiles where state_id=sid and principles->>'military'='Тумены') then
   raise sqlstate '22023' using message='Нужен принцип «Тумены»'; end if;
  if unit_row.prerequisite='saltpeter' and not exists
    (select 1 from fauxlore.trade_state_resource_turns r where r.state_id=sid and lower(r.resource_name)=lower('Селитра')
      and r.production+r.contract_import+r.zone_import>r.consumption+r.contract_export+r.zone_export
      and (r.year,r.turn)=(select year,turn from fauxlore.trade_state_resource_turns order by year desc,turn desc limit 1)) then
   raise sqlstate '22023' using message='Нужен избыток селитры'; end if;
  select recruits into reserve from fauxlore.state_profiles where state_id=sid for update;
  if reserve<amount*unit_row.recruit_cost then raise sqlstate '22023' using message='Недостаточно рекрутов'; end if;
  price:=floor(amount*unit_row.hire_cost*fauxlore.military_unit_cost_factor(sid,unit_row.id,'hire'));
  select balance into crown from fauxlore.state_treasuries where state_id=sid and estate='Корона' for update;
  if coalesce(crown,0)<price then raise sqlstate '22023' using message='Недостаточно монет в казне Короны'; end if;
  formation_key:=nullif(payload->>'formation_id','')::bigint;
  if formation_key is not null and not exists(select 1 from fauxlore.military_formations f where f.id=formation_key and f.state_id=sid and f.active
    and f.kind='regular' and f.province_id=province_key and f.domain=case when unit_row.domain='naval' then 'naval' else 'land' end) then
    raise sqlstate '22023' using message='Формирование недоступно для пополнения'; end if;
  if action='preview_hire' then return jsonb_build_object('cost',price,'recruits',amount*unit_row.recruit_cost,
      'unit_id',unit_row.id,'quantity',amount); end if;
  if formation_key is null then
   insert into fauxlore.military_formations(state_id,name,domain,province_id)
    values(sid,coalesce(nullif(left(btrim(payload->>'name'),100),''),case when unit_row.domain='naval' then 'Новая флотилия' else 'Новая армия' end),
      case when unit_row.domain='naval' then 'naval' else 'land' end,province_key) returning id into formation_key;
  end if;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity) values(formation_key,unit_row.id,amount)
    on conflict(formation_id,unit_id) do update set quantity=fauxlore.military_formation_units.quantity+excluded.quantity;
  update fauxlore.state_profiles set recruits=recruits-amount*unit_row.recruit_cost,treasury=treasury-price where state_id=sid;
  update fauxlore.state_treasuries set balance=balance-price,updated_at=now() where state_id=sid and estate='Корона';
  return jsonb_build_object('formation_id',formation_key,'cost',price,'recruits',amount*unit_row.recruit_cost);
 elsif action in ('split_formation','merge_formations','transfer_units','delete_formation','create_formation','rename_formation','split_formation','merge_formations','transfer_units','delete_formation','create_formation','rename_formation','admin_unit','admin_mercenary','hire_mercenary','build_port','hire_leader','allocate_leader','assign_leader') then
  return fauxlore.military_actions_extra(action,sid,payload); elsif action='propose' then
  target_id:=(payload->>'to_state_id')::integer;
  if target_id=sid or not exists(select 1 from fauxlore.state_profiles where state_id=target_id) then
   raise sqlstate '22023' using message='Выберите другое государство'; end if;
  if payload->>'kind' not in ('war','peace','passage') then raise sqlstate '22023' using message='Неизвестный договор'; end if;
  if payload->>'kind'='war' then
   if coalesce(length(btrim(payload->>'casus_belli')),0)<2 then raise sqlstate '22023' using message='Выберите Casus Belli'; end if;
   if exists(select 1 from fauxlore.military_wars where active and least(attacker_id,defender_id)=least(sid,target_id)
     and greatest(attacker_id,defender_id)=greatest(sid,target_id)) then raise sqlstate '22023' using message='Война между государствами уже идёт'; end if;
   insert into fauxlore.military_diplomacy(kind,from_state_id,to_state_id,casus_belli,status)
    values('war',sid,target_id,left(payload->>'casus_belli',200),'awaiting_admin') returning id into new_id;
  elsif payload->>'kind'='peace' then
   select id into new_id from fauxlore.military_wars where active and least(attacker_id,defender_id)=least(sid,target_id)
    and greatest(attacker_id,defender_id)=greatest(sid,target_id);
   if new_id is null then raise sqlstate '22023' using message='Между государствами нет войны'; end if;
   if coalesce(length(btrim(payload->>'terms')),0)<2 then raise sqlstate '22023' using message='Укажите условия мира'; end if;
   insert into fauxlore.military_diplomacy(kind,from_state_id,to_state_id,war_id,terms)
    values('peace',sid,target_id,new_id,left(payload->>'terms',10000)) returning id into new_id;
  else
   insert into fauxlore.military_diplomacy(kind,from_state_id,to_state_id,terms)
    values('passage',sid,target_id,left(coalesce(payload->>'terms',''),10000)) returning id into new_id;
  end if;
  insert into fauxlore.notifications(account_id,kind,title,message)
   select a.account_id,'military','Новое дипломатическое действие','Государство отправило договор или объявление войны.'
   from fauxlore.account_states a where a.state_id=target_id;
  if payload->>'kind'='war' then
   insert into fauxlore.notifications(account_id,kind,title,message)
    select id,'military','Война ожидает решения','Проверьте объявление войны в профиле администратора.' from fauxlore.accounts where role='admin';
  end if;
  return jsonb_build_object('id',new_id,'status',case when payload->>'kind'='war' then 'awaiting_admin' else 'pending' end);
 elsif action='decide' then
  select * into request_row from fauxlore.military_diplomacy where id=(payload->>'id')::bigint for update;
  if not found then raise sqlstate '22023' using message='Заявка не найдена'; end if;
  if not is_admin and (request_row.to_state_id<>sid or request_row.status not in ('pending','accepted')) then
   raise sqlstate '42501' using message='Нет доступа к решению'; end if;
  if is_admin and request_row.status not in ('awaiting_admin','accepted') then raise sqlstate '22023' using message='Заявка ещё не готова для судьи'; end if;
  if request_row.status='accepted' and (request_row.kind<>'passage' or payload->>'decision'<>'end') then
    raise sqlstate '22023' using message='Договор уже действует'; end if;
  if payload->>'decision'='reject' then
   update fauxlore.military_diplomacy set status='rejected',decided_at=now() where id=request_row.id;
  elsif payload->>'decision'='accept' then
   if request_row.kind='war' then
    if not is_admin then raise sqlstate '42501' using message='Войну подтверждает судья'; end if;
    insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified)
     values(request_row.from_state_id,request_row.to_state_id,request_row.casus_belli,coalesce((payload->>'justified')::boolean,false)) returning id into new_id;
    update fauxlore.military_diplomacy set status='accepted',war_id=new_id,justified=coalesce((payload->>'justified')::boolean,false),decided_at=now() where id=request_row.id;
   elsif request_row.kind='peace' then
    if is_admin then
     update fauxlore.military_wars set active=false,ended_at=now(),peace_terms=request_row.terms where id=request_row.war_id;
     update fauxlore.military_diplomacy set status='accepted',decided_at=now() where id=request_row.id;
    else
     update fauxlore.military_diplomacy set status='awaiting_admin' where id=request_row.id;
    end if;
   else
    update fauxlore.military_diplomacy set status='accepted',decided_at=now() where id=request_row.id;
   end if;
  elsif payload->>'decision'='end' and request_row.kind='passage' and request_row.status='accepted' and
   (is_admin or request_row.from_state_id=sid or request_row.to_state_id=sid) then
   update fauxlore.military_diplomacy set status='ended',decided_at=now() where id=request_row.id;
  else raise sqlstate '22023' using message='Неизвестное решение'; end if;
  insert into fauxlore.notifications(account_id,kind,title,message)
   select a.account_id,'military','Решение по договору','Статус военного дипломатического действия изменён.'
   from fauxlore.account_states a where a.state_id in (request_row.from_state_id,request_row.to_state_id);
  if request_row.kind='peace' and request_row.status='pending' and payload->>'decision'='accept' then
   insert into fauxlore.notifications(account_id,kind,title,message)
    select id,'military','Мир ожидает утверждения','Проверьте условия мира и подтвердите итог вручную.' from fauxlore.accounts where role='admin';
  end if;
  return jsonb_build_object('id',request_row.id,'ok',true);
 end if;
 raise sqlstate '22023' using message='Неизвестная военная операция';
end $function$


;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-20','2026.12.20.1','Быстрые вкладки государства и военное дело',
  'Вкладка военного дела больше не запрашивает все провинции мира: сервер возвращает только провинции государства, активных формирований и нужные для действий соседние земли. Рассчитанные модификаторы государства теперь переиспользуются до изменения данных, поэтому вкладки государства открываются быстрее. Правила и баланс не менялись.',
  'fix'
where not exists(select 1 from fauxlore.changelog_entries where version='2026.12.20.1');

notify pgrst,'reload schema';

commit;
