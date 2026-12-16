-- 2026.12.16.4: лимит развития больше не повышает коррупцию.
-- Вместо этого перегруз снижает потолок контроля (КМ) периферийных провинций:
-- Столица и Город защищают себя и соседние земли, Городок — только себя.
-- Действующий контроль = минимум из текущего контроля и потолка КМ и используется
-- во всех экономических расчётах, включая налоги, производство и рекрутов.

begin;

create or replace function fauxlore.state_development_load(target_state integer) returns numeric
language sql stable security definer set search_path to '' as $$
  select coalesce(sum(greatest(0,coalesce(p.development,0))*coalesce(r.dev_limit_weight,1)),0)
  from fauxlore.provinces p
  join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
  left join fauxlore.province_type_rules r on r.province_type=p.province_class
  where p.kind='land'
$$;

create or replace function fauxlore.state_development_limit(target_state integer, base_mode boolean default false) returns numeric
language sql stable security definer set search_path to '' as $$
  select greatest(0, coalesce(sp.development_limit,0) + coalesce(case
    when base_mode then fauxlore.state_permanent_modifier_total_base(target_state,array['development_limit_flat'],null,null)
    else fauxlore.state_permanent_modifier_total(target_state,array['development_limit_flat'],null,null)
  end,0))
  from fauxlore.state_profiles sp where sp.state_id=target_state
$$;

create or replace function fauxlore.state_development_overload_ratio(target_state integer, base_mode boolean default false) returns numeric
language sql stable security definer set search_path to '' as $$
  with limits as (
    select fauxlore.state_development_limit(target_state,base_mode) as lim,
      fauxlore.state_development_load(target_state) as load
  )
  select case
    when lim>0 then greatest(0,coalesce(load,0)-lim)/lim
    when coalesce(load,0)>0 then 3::numeric
    else 0::numeric
  end
  from limits
$$;

create or replace function fauxlore.province_current_control(province_key integer, target_state integer default null, base_mode boolean default false) returns numeric
language sql stable security definer set search_path to '' as $$
  select greatest(0,least(100,
    coalesce(info.control,100) + 100 * case
      when info.state_id is null then 0
      when base_mode then fauxlore.state_permanent_modifier_total_base(info.state_id,array['control_modifier_pp'],info.id,null)
      else fauxlore.state_permanent_modifier_total(info.state_id,array['control_modifier_pp'],info.id,null)
    end
  ))
  from (
    select p.id,p.control,
      coalesce(target_state,case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else ov.category_id end) as state_id
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    where p.id=province_key
  ) info
$$;

create or replace function fauxlore.province_control_cap(province_key integer, target_state integer default null, base_mode boolean default false) returns numeric
language sql stable security definer set search_path to '' as $$
  with info as (
    select p.id,p.kind,p.province_class,
      coalesce(rule.control_cap,100) as base_cap,
      coalesce(target_state,case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else ov.category_id end) as state_id
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    left join fauxlore.province_type_rules rule on rule.province_type=p.province_class
    where p.id=province_key
  )
  select greatest(0,least(100,
    case
      when info.kind is distinct from 'land' then info.base_cap
      when info.state_id is null then info.base_cap
      when info.province_class in ('Столица','Город','Городок') then info.base_cap
      when exists (
        select 1
        from fauxlore.map_adjacency a
        cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->info.id::text,'[]')) n(value)
        join fauxlore.provinces center on center.id=n.value::integer and center.kind='land'
        join fauxlore.province_values cv on cv.province_id=center.id and cv.layer='states' and cv.category_id=info.state_id
        where a.singleton and center.province_class in ('Столица','Город')
          and (center.occupation is null or lower(center.occupation)=lower((select c.name from fauxlore.map_categories c where c.layer='states' and c.id=info.state_id)))
      ) then info.base_cap
      else info.base_cap * greatest(0.25, 1::numeric / (1 + coalesce(fauxlore.state_development_overload_ratio(info.state_id,base_mode),0)))
    end
  ))
  from info
$$;

create or replace function fauxlore.effective_province_control(province_key integer, target_state integer default null) returns numeric
language sql stable security definer set search_path to '' as $$
  select least(
    fauxlore.province_current_control(province_key,target_state,false),
    fauxlore.province_control_cap(province_key,target_state,false)
  )
$$;

create or replace function fauxlore.effective_province_control_base(province_key integer, target_state integer default null) returns numeric
language sql stable security definer set search_path to '' as $$
  select least(
    fauxlore.province_current_control(province_key,target_state,true),
    fauxlore.province_control_cap(province_key,target_state,true)
  )
$$;

create or replace function fauxlore.corruption_step(development numeric, development_limit numeric, stability numeric, cfg jsonb) returns jsonb
language sql immutable set search_path to '' as $$
  with base as (
    select case when stability>=.75 then -1 when stability>=.5 then 0 when stability>=.25 then 1 else 2 end politics
  )
  select jsonb_build_object(
    'corruption_overload_step_pp',0,
    'corruption_stability_step_pp',politics,
    'corruption_step_pp',greatest(-(cfg#>>'{stateEffects,corruptionRecoveryCapPP}')::numeric,
      least((cfg#>>'{stateEffects,corruptionGrowthCapPP}')::numeric,politics))
  ) from base
$$;

revoke all on function fauxlore.state_development_load(integer) from public,anon,authenticated;
revoke all on function fauxlore.state_development_limit(integer,boolean) from public,anon,authenticated;
revoke all on function fauxlore.state_development_overload_ratio(integer,boolean) from public,anon,authenticated;
revoke all on function fauxlore.province_current_control(integer,integer,boolean) from public,anon,authenticated;
revoke all on function fauxlore.province_control_cap(integer,integer,boolean) from public,anon,authenticated;

do $migration$
declare
  def text;
  old_text text;
  new_text text;
begin
  -- Единый расчёт взвешенной нагрузки в индикаторах.
  def:=pg_get_functiondef('fauxlore.state_indicators_base_cached_loyalties(integer,jsonb)'::regprocedure);
  old_text:=$old$), development_load as (
  select coalesce(sum(greatest(0,coalesce(p.development,0))*coalesce(r.dev_limit_weight,1)),0) as load
  from owned p
  left join fauxlore.province_type_rules r on r.province_type=p.province_class
), relevant as ($old$;
  new_text:=$new$), development_load as (
  select fauxlore.state_development_load(target_state) as load
), relevant as ($new$;
  if position(old_text in def)=0 then raise exception 'development_load marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  -- Карта получает динамический потолок КМ; расчёт набора идёт без вызова функции на каждую провинцию.
  def:=pg_get_functiondef('fauxlore.map_payload_unfiltered()'::regprocedure);
  old_text:=$old$'control_cap',coalesce(ptr.control_cap,100),'base_production_control',least(coalesce(p.control,100),coalesce(ptr.control_cap,100))$old$;
  new_text:=$new$'control_cap',ctl.control_cap$new$;
  if position(old_text in def)=0 then raise exception 'map control fields marker not found'; end if;
  def:=replace(def,old_text,new_text);
  old_text:=$old$from visible p left join layers l on l.province_id=p.id left join fauxlore.map_categories c on c.layer='states' and lower(c.name)=lower(p.occupation) left join fauxlore.province_type_rules ptr on ptr.province_type=p.province_class)$old$;
  new_text:=$new$from visible p left join layers l on l.province_id=p.id left join fauxlore.map_categories c on c.layer='states' and lower(c.name)=lower(p.occupation) left join fauxlore.province_type_rules ptr on ptr.province_type=p.province_class left join controls ctl on ctl.province_id=p.id)$new$;
  if position(old_text in def)=0 then raise exception 'map control join marker not found'; end if;
  def:=replace(def,old_text,new_text);
  old_text:=$old$group by v.province_id)
select s.data||jsonb_build_object('provinces'$old$;
  new_text:=$new$group by v.province_id), center_guards as (
  select distinct cv.category_id as state_id,n.value::integer as province_id
  from fauxlore.provinces center
  join fauxlore.province_values cv on cv.province_id=center.id and cv.layer='states'
  join fauxlore.map_categories sc on sc.layer='states' and sc.id=cv.category_id
  join fauxlore.map_adjacency a on a.singleton
  cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->center.id::text,'[]'::jsonb)) n(value)
  where center.kind='land' and center.province_class in ('Столица','Город')
    and (center.occupation is null or lower(center.occupation)=lower(sc.name))
), state_ratios as (
  select sp.state_id,fauxlore.state_development_overload_ratio(sp.state_id,false) as ratio
  from fauxlore.state_profiles sp
), controls as (
  select p.id as province_id,
    greatest(0,least(100,
      case when st.state_id is null then coalesce(ptr.control_cap,100)
        when p.province_class in ('Столица','Город','Городок') then coalesce(ptr.control_cap,100)
        when cg.state_id is not null then coalesce(ptr.control_cap,100)
        else coalesce(ptr.control_cap,100)*greatest(0.25,1::numeric/(1+coalesce(sr.ratio,0)))
      end
    )) as control_cap
  from visible p
  left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
  left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
  left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
  left join fauxlore.province_type_rules ptr on ptr.province_type=p.province_class
  left join lateral (
    select case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else ov.category_id end as state_id
  ) st on true
  left join center_guards cg on cg.province_id=p.id and cg.state_id=st.state_id
  left join state_ratios sr on sr.state_id=st.state_id
  where p.kind='land'
)
select s.data||jsonb_build_object('provinces'$new$;
  if position(old_text in def)=0 then raise exception 'map control CTE marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  -- Погрузка/высадка требуют полного контроля относительно потолка КМ, а не 100%.
  def:=pg_get_functiondef('public.military_transport_api(text,bigint,bigint,integer)'::regprocedure);
  old_text:='fauxlore.effective_province_control(land_row.id,army.state_id)<100';
  new_text:='fauxlore.effective_province_control(land_row.id,army.state_id)<fauxlore.province_control_cap(land_row.id,army.state_id)';
  if position(old_text in def)=0 then raise exception 'military transport land control marker not found'; end if;
  def:=replace(def,old_text,new_text);
  old_text:='fauxlore.effective_province_control(target_row.id,army.state_id)<100';
  new_text:='fauxlore.effective_province_control(target_row.id,army.state_id)<fauxlore.province_control_cap(target_row.id,army.state_id)';
  if position(old_text in def)=0 then raise exception 'military transport target control marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;
end $migration$;

update fauxlore.economy_parameters
set config=jsonb_set(config,'{stateEffects}',(config->'stateEffects')-'overloadCorruptionPerRatio'-'overloadCorruptionCapPP'),updated_at=now()
where singleton=true and (config->'stateEffects') ?| array['overloadCorruptionPerRatio','overloadCorruptionCapPP'];

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-16','2026.12.16.4','Контроль и перегруз развития',
  'Перегруз лимита развития больше не повышает коррупцию. Вместо этого он снижает потолок контроля (КМ) на периферии: столица и город защищают себя и соседние земли, городок — только себя. Чем больше перегруз, тем сильнее падает потолок; действующий контроль — минимум из текущего контроля и потолка — теперь учитывается и в налогах, и в производстве, и в рекрутах.',
  'mechanics'
where not exists(select 1 from fauxlore.changelog_entries where title='Контроль и перегруз развития');

notify pgrst,'reload schema';

commit;
