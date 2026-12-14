-- Новая модель выпуска и потребления ресурсов.
-- Выпуск: T * население * (доля ячейки / сумма долей ячеек провинции) * множители.
-- Потребление: население * доля ресурса (сумма долей = 1 на жителя).
-- Пороги статусов относительные; штрафы и бонусы масштабируются глубиной
-- покрытия и значимостью ресурса в корзине государства.
begin;

-- 1. Базовый коэффициент выпуска и доли корзины потребления.
update fauxlore.economy_parameters ep
set config = jsonb_set(
  jsonb_set(ep.config, '{productionBase}', to_jsonb(1.88), true),
  '{resources}',
  (select jsonb_agg(
      case when c.name is not null then jsonb_set(slot.value, '{consumption}', to_jsonb(c.value)) else slot.value end
      order by slot.ord)
   from jsonb_array_elements(ep.config->'resources') with ordinality slot(value, ord)
   left join (values
     ('Зерно',0.2836),('Морепродукты',0.2178),('Животноводство',0.1843),('Фрукты',0.1312),
     ('Лес',0.0886),('Металлы',0.0270),('Соль',0.0193),('Хлопок',0.0083),('Красители',0.0082),
     ('Селитра',0.0058),('Драгоценные металлы',0.0043),('Жемчуг',0.0041),('Кофе',0.0033),
     ('Сахар',0.0031),('Мех',0.0029),('Эфемера',0.0028),('Чай',0.0027),('Шёлк',0.0021),('Табак',0.0006)
   ) c(name, value) on c.name = slot.value->>'name'),
  true)
where ep.singleton;

-- 2. Проверка нового параметра в административном API.
do $mig$
declare
  def text;
  marker text;
begin
  def := pg_get_functiondef('fauxlore.economy_config_api(text,text,jsonb,uuid)'::regprocedure);
  if position('productionBase' in def) > 0 then return; end if;
  marker := $m$if jsonb_typeof(next_config->'stateEffects') is distinct from 'object' then$m$;
  if position(marker in def) = 0 then raise exception 'economy_config_api marker not found'; end if;
  def := replace(def, marker,
    $ins$if jsonb_typeof(next_config->'productionBase') is distinct from 'number'
      or (next_config->>'productionBase')::numeric < 0.1 or (next_config->>'productionBase')::numeric > 100 then
    raise sqlstate '22023' using message='Базовый выпуск на жителя должен быть числом от 0,1 до 100'; end if;
  $ins$ || marker);
  execute def;
end $mig$;

-- Любое сохранение констант экономики меняет корзину потребления и балансы,
-- поэтому сбрасываем кэш ресурсных модификаторов.
do $mig$
declare
  def text;
  marker text;
begin
  def := pg_get_functiondef('fauxlore.economy_config_api(text,text,jsonb,uuid)'::regprocedure);
  if position('state_resource_modifier_cache' in def) > 0 then return; end if;
  marker := $m$update fauxlore.economy_parameters set config=next_config,updated_at=now() where singleton=true;$m$;
  if position(marker in def) = 0 then raise exception 'economy_config_api update marker not found'; end if;
  def := replace(def, marker, marker || E'\n  update fauxlore._settings set value_json = to_jsonb((value_json#>>''{}'')::bigint + 1) where key = ''data_revision'';\n  delete from fauxlore.state_resource_modifier_cache;');
  execute def;
end $mig$;

-- 3. Перебалансировка хозяйственных укладов.
update fauxlore.permanent_modifier_definitions set value = 0.5
 where source_kind = 'economy' and source_key = 'Работорговля' and modifier_key = 'production';
update fauxlore.permanent_modifier_definitions set value = 0.35
 where source_kind = 'economy' and source_key = 'Крепостничество' and modifier_key = 'production';
update fauxlore.permanent_modifier_definitions set value = -0.10
 where source_kind = 'economy' and source_key = 'Корсарство' and modifier_key = 'production';
delete from fauxlore.permanent_modifier_definitions
 where source_kind = 'economy' and source_key in ('Гильдии','Адмиралтейство') and modifier_key = 'consumption';

-- 4. Рост преступности: мягче шаги и предел.
create or replace function fauxlore.crime_step(coverage numeric, stability numeric)
returns jsonb language sql immutable set search_path to '' as $$
with steps as (
  select case when coverage>=95 then 0 when coverage>=85 then 1 when coverage>=70 then 2 else 3 end food,
    case when stability>=.75 then -1 when stability>=.5 then 0 when stability>=.25 then 1 else 2 end politics
)
select jsonb_build_object('food_step_pp',food,'stability_step_pp',politics,
  'crime_step_pp',greatest(-1,least(3,food+politics))) from steps
$$;

-- 5. Выпуск: доля ячейки вместо коэффициента ресурса, преступность вполсилы.
create or replace function fauxlore.province_slot_output(province_key integer)
returns table(slot smallint, resource_name text, amount numeric)
language sql stable security definer set search_path to '' as $$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  prov as (
    select p.id,p.population,p.development,p.occupation,p.landform,p.relief,p.soil,
      climate.name as climate_name,
      ov.category_id as owner_id,
      case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end as controller_id,
      coalesce(owner_profile.crime,.2) as crime,
      coalesce(rule.control_cap,100) as control_cap,
      coalesce(rule.slot1_factor,0) as f1,
      coalesce(rule.slot2_factor,0) as f2,
      coalesce(rule.slot3_factor,0) as f3
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    left join fauxlore.state_profiles owner_profile on owner_profile.state_id=ov.category_id
    left join fauxlore.province_type_rules rule on rule.province_type=p.province_class
    left join fauxlore.province_values cv on cv.province_id=p.id and cv.layer='climate'
    left join fauxlore.map_categories climate on climate.layer='climate' and climate.id=cv.category_id
    where p.id=province_key and p.kind='land'
  ),
  slots as (
    select s.slot,c.name as resource_name,
      case s.slot when 1 then prov.f1 when 2 then prov.f2 else prov.f3 end as slot_factor,
      prov.*
    from fauxlore.province_resources_slot s
    join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    cross join prov
    where s.province_id=province_key
  ),
  weighted as (
    select slots.*, sum(slots.slot_factor) over () as slot_total
    from slots
  )
  select weighted.slot, weighted.resource_name,
    floor(greatest(weighted.population,0)::numeric*
      coalesce((cfg.config->>'productionBase')::numeric,1.88)*
      case when weighted.slot_total>0 then weighted.slot_factor/weighted.slot_total else 0 end*
      least(coalesce(fauxlore.effective_province_control(weighted.id,null),100),weighted.control_cap)/100*
      greatest(0,coalesce(weighted.development,100))::numeric/100*
      coalesce(fauxlore.group_status_effect(weighted.controller_id,'race',
        (select category_id from fauxlore.province_values where province_id=weighted.id and layer='races'),'production'),1)*
      coalesce(fauxlore.group_status_effect(weighted.controller_id,'religion',
        (select category_id from fauxlore.province_values where province_id=weighted.id and layer='religions'),'production'),1)*
      (1-0.5*fauxlore.effective_social_rate(weighted.owner_id,'crime',weighted.crime))*
      greatest(0,1+fauxlore.state_permanent_modifier_total(weighted.controller_id,
        array['production','urban_production','regional_production','metal_production','ephemera_production'],
        weighted.id,weighted.resource_name))*
      case when weighted.occupation is not null and lower(weighted.occupation)<>lower(coalesce((select name from fauxlore.map_categories where layer='states' and id=weighted.owner_id),''))
        then coalesce((cfg.config->>'occupationMultiplier')::numeric,.5) else 1 end*
      case weighted.climate_name when 'Холодный' then .8 when 'Тропический' then 1.2 else 1 end*
      case weighted.relief when 'hills' then .95 when 'mountains' then .85 when 'high_mountains' then .75 else 1 end*
      case weighted.landform when 'forest' then .85 when 'marsh' then .6 when 'ephemeral_wastes' then 0 else 1 end*
      case when weighted.slot=1 and weighted.resource_name not in ('Морепродукты','Животноводство')
        then case weighted.soil when 'chernozem' then 1.65 when 'poor' then .8 when 'stony' then .6 else 1 end
        else 1 end)::numeric as amount
  from weighted
  cross join cfg
  order by weighted.slot
$$;

create or replace function fauxlore.province_slot_output_base(province_key integer)
returns table(slot smallint, resource_name text, amount numeric)
language sql stable security definer set search_path to '' as $$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  prov as (
    select p.id,p.population,p.development,p.occupation,p.landform,p.relief,p.soil,
      climate.name as climate_name,
      ov.category_id as owner_id,
      case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end as controller_id,
      coalesce(owner_profile.crime,.2) as crime,
      coalesce(rule.control_cap,100) as control_cap,
      coalesce(rule.slot1_factor,0) as f1,
      coalesce(rule.slot2_factor,0) as f2,
      coalesce(rule.slot3_factor,0) as f3
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    left join fauxlore.state_profiles owner_profile on owner_profile.state_id=ov.category_id
    left join fauxlore.province_type_rules rule on rule.province_type=p.province_class
    left join fauxlore.province_values cv on cv.province_id=p.id and cv.layer='climate'
    left join fauxlore.map_categories climate on climate.layer='climate' and climate.id=cv.category_id
    where p.id=province_key and p.kind='land'
  ),
  slots as (
    select s.slot,c.name as resource_name,
      case s.slot when 1 then prov.f1 when 2 then prov.f2 else prov.f3 end as slot_factor,
      prov.*
    from fauxlore.province_resources_slot s
    join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    cross join prov
    where s.province_id=province_key
  ),
  weighted as (
    select slots.*, sum(slots.slot_factor) over () as slot_total
    from slots
  )
  select weighted.slot, weighted.resource_name,
    floor(greatest(weighted.population,0)::numeric*
      coalesce((cfg.config->>'productionBase')::numeric,1.88)*
      case when weighted.slot_total>0 then weighted.slot_factor/weighted.slot_total else 0 end*
      least(coalesce(fauxlore.effective_province_control_base(weighted.id,null),100),weighted.control_cap)/100*
      greatest(0,coalesce(weighted.development,100))::numeric/100*
      coalesce(fauxlore.group_status_effect(weighted.controller_id,'race',
        (select category_id from fauxlore.province_values where province_id=weighted.id and layer='races'),'production'),1)*
      coalesce(fauxlore.group_status_effect(weighted.controller_id,'religion',
        (select category_id from fauxlore.province_values where province_id=weighted.id and layer='religions'),'production'),1)*
      (1-0.5*fauxlore.effective_social_rate_base(weighted.owner_id,'crime',weighted.crime))*
      greatest(0,1+fauxlore.state_permanent_modifier_total_base(weighted.controller_id,
        array['production','urban_production','regional_production','metal_production','ephemera_production'],
        weighted.id,weighted.resource_name))*
      case when weighted.occupation is not null and lower(weighted.occupation)<>lower(coalesce((select name from fauxlore.map_categories where layer='states' and id=weighted.owner_id),''))
        then coalesce((cfg.config->>'occupationMultiplier')::numeric,.5) else 1 end*
      case weighted.climate_name when 'Холодный' then .8 when 'Тропический' then 1.2 else 1 end*
      case weighted.relief when 'hills' then .95 when 'mountains' then .85 when 'high_mountains' then .75 else 1 end*
      case weighted.landform when 'forest' then .85 when 'marsh' then .6 when 'ephemeral_wastes' then 0 else 1 end*
      case when weighted.slot=1 and weighted.resource_name not in ('Морепродукты','Животноводство')
        then case weighted.soil when 'chernozem' then 1.65 when 'poor' then .8 when 'stony' then .6 else 1 end
        else 1 end)::numeric as amount
  from weighted
  cross join cfg
  order by weighted.slot
$$;

-- 6. Единый расчёт потребления по корзине.
create or replace function fauxlore.state_resource_consumption(target_state integer, use_base boolean)
returns table(resource_name text, consumption numeric)
language sql stable security definer set search_path to '' as $$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric population
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=target_state
    where p.kind='land'
  )
  select resource->>'name' resource_name,
    floor(owned_population.population*(resource->>'consumption')::numeric*
      greatest(0,1+case when use_base then fauxlore.state_permanent_modifier_total_base(
        target_state,array['consumption','other_consumption','precious_consumption'],null,resource->>'name')
        else fauxlore.state_permanent_modifier_total(
        target_state,array['consumption','other_consumption','precious_consumption'],null,resource->>'name') end))::numeric consumption
  from cfg
  cross join owned_population
  cross join lateral jsonb_array_elements(cfg.config->'resources') resource
$$;
revoke all on function fauxlore.state_resource_consumption(integer,boolean) from public, anon, authenticated;

-- 7. Баланс и статусы: покрытие ниже 50% — дефицит, 150% и выше — профицит.
create or replace function fauxlore.state_resource_balances(target_state integer)
returns table(resource_name text, amount numeric, status text)
language sql stable security definer set search_path to '' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  output as (
    select o.resource_name, sum(o.amount)::numeric amount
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
  trade as (
    select t.resource_name,
      t.contract_import + t.zone_import - t.contract_export - t.zone_export as amount
    from fauxlore.state_trade_flows(target_state) t
  ),
  consumption as (
    select c.resource_name, c.consumption
    from fauxlore.state_resource_consumption(target_state,true) c
  ),
  amounts as (
    select resource->>'name' resource_name,
      (coalesce(output.amount,0) - coalesce(cons.consumption,0) + coalesce(trade.amount,0))::numeric amount,
      coalesce(cons.consumption,0)::numeric consumption
    from cfg
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource
    left join output on output.resource_name=resource->>'name'
    left join trade on trade.resource_name=resource->>'name'
    left join consumption cons on cons.resource_name=resource->>'name'
  )
  select resource_name, amount,
    case when consumption<=0 then 'normal'
      when amount < -consumption/2 then 'deficit'
      when amount >= consumption/2 then 'surplus'
      else 'normal' end status
  from amounts
$fn$;
revoke all on function fauxlore.state_resource_balances(integer) from public, anon, authenticated;

create or replace function fauxlore.state_resource_forecast(target_state integer)
returns table(resource_name text, production numeric, consumption numeric, available numeric, keep_percent numeric, zone_export numeric)
language sql stable security definer set search_path to '' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  output as (
    select o.resource_name, sum(o.amount)::numeric production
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
    select good->>'name' resource_name, sum((good->>'quantity')::numeric) quantity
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
  imports as (
    select t.resource_name, (t.contract_import + t.zone_import)::numeric amount
    from fauxlore.state_trade_flows(target_state) t
  ),
  consumption as (
    select c.resource_name, c.consumption
    from fauxlore.state_resource_consumption(target_state,false) c
  ),
  amounts as (
    select resource_row->>'name' resource_name,
      coalesce(output.production,0)::numeric production,
      coalesce(cons.consumption,0)::numeric consumption,
      coalesce(contract_out.quantity,0)::numeric contract_out,
      coalesce(imports.amount,0)::numeric imported,
      coalesce((select keep_percent from fauxlore.state_resource_trade_policies
        where state_id=target_state and resource_name=resource_row->>'name'),100)::numeric keep
    from cfg
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource_row
    left join output on output.resource_name=resource_row->>'name'
    left join contract_out on contract_out.resource_name=resource_row->>'name'
    left join imports on imports.resource_name=resource_row->>'name'
    left join consumption cons on cons.resource_name=resource_row->>'name'
  ),
  residuals as (
    select resource_name, production, consumption, keep,
      greatest(0, production - consumption - contract_out + imported)::numeric residual
    from amounts
  )
  select resource_name, production, consumption,
    (residual*keep/100)::numeric available,
    keep::numeric keep_percent,
    (residual-residual*keep/100)::numeric zone_export
  from residuals
$fn$;
revoke all on function fauxlore.state_resource_forecast(integer) from public, anon, authenticated;

-- 8. Ресурсные модификаторы пропорциональны глубине нехватки/избытка и доле
-- ресурса в потреблении государства (полная сила при доле 5% и выше).
create or replace function fauxlore.state_resource_modifier_rows(target_state integer)
returns jsonb language plpgsql volatile security definer set search_path to '' as $fn$
declare
  current_revision text;
  cached jsonb;
  computed jsonb;
begin
  if target_state is null then return '[]'::jsonb; end if;

  select coalesce((select value_json#>>'{}' from fauxlore._settings where key='data_revision'),'')||':'||
         coalesce((select value_json#>>'{}' from fauxlore._settings where key='live_revision'),'')
    into current_revision;

  select rows into cached
  from fauxlore.state_resource_modifier_cache
  where state_id=target_state and revision=current_revision;
  if cached is not null then return cached; end if;

  with consumption as (
    select c.resource_name, c.consumption
    from fauxlore.state_resource_consumption(target_state,true) c
  ),
  total as (
    select coalesce(sum(consumption),0)::numeric total from consumption
  ),
  scored as (
    select b.resource_name, b.status, e.modifier_key, e.effect, e.value, e.unit, e.scope, e.sort_order,
      case when b.status='deficit'
        then least(1, greatest(0, (0.5 - (b.amount + c.consumption) / nullif(c.consumption,0)) / 0.5))
        else least(1, greatest(0, ((b.amount + c.consumption) / nullif(c.consumption,0) - 1.5) / 0.5)) end as depth,
      case when c.consumption<=0 or total.total<=0 then 0
        else least(1, c.consumption / (0.05 * total.total)) end as relevance
    from fauxlore.state_resource_balances(target_state) b
    join consumption c on c.resource_name=b.resource_name
    join fauxlore.resource_balance_effects e on e.resource_name=b.resource_name and e.status=b.status
    left join fauxlore.state_profiles sp on sp.state_id=target_state
    left join fauxlore.map_categories rel on rel.layer='religions' and rel.id=sp.official_religion_id
    cross join total
    where e.exclude_religion is null or coalesce(rel.name,'')<>e.exclude_religion
  ),
  scaled as (
    select resource_name, status, modifier_key, effect, unit, scope, sort_order,
      case when unit in ('ур.','провинции','ОП/ход')
        then round(value*depth*relevance) else round(value*depth*relevance,6) end as scaled_value
    from scored
    where depth>0 and relevance>0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'source_kind','resource','source',resource_name,'key',modifier_key,'effect',effect,
    'value',scaled_value,'unit',unit,'scope',scope,'condition','','status','Активен',
    'duration',case status when 'deficit' then 'Пока дефицит' else 'Пока профицит' end,
    'target_province_id',null::integer,'target_trade_zone_id',null::integer)
    order by resource_name, sort_order), '[]'::jsonb)
  into computed
  from scaled
  where scaled_value<>0;

  insert into fauxlore.state_resource_modifier_cache(state_id,revision,rows,updated_at)
  values(target_state,current_revision,computed,now())
  on conflict(state_id) do update
    set revision=excluded.revision,rows=excluded.rows,updated_at=excluded.updated_at;
  return computed;
end $fn$;
revoke all on function fauxlore.state_resource_modifier_rows(integer) from public, anon, authenticated;

-- 9. Потребление в торговых зонах: те же доли корзины без деления на 10.
do $mig$
declare
  def text;
  old_formula text := $m$zp.population/10*(rc.r->>'consumption')::numeric$m$;
  new_formula text := $n$zp.population*(rc.r->>'consumption')::numeric$n$;
begin
  def := pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  if position(old_formula in def) > 0 then
    def := replace(def, old_formula, new_formula);
    execute def;
  elsif position(new_formula in def) = 0 then
    raise exception 'clear_trade_zones_after_budget consumption formula not found';
  end if;
end $mig$;

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-14','2026.12.14.5','Новая модель производства и потребления',
  'Выпуск ресурсов теперь зависит от числа жителей, доли ячеек по типу провинции и привычных множителей: развития, контроля, преступности, положения групп, принципов и особенностей земли. Число ячеек больше не уменьшает общий выпуск провинции — оно определяет только набор и доли товаров. Потребность считается по единой корзине на жителя, где основную долю занимает продовольствие, а редкие товары — малую. Дефицит теперь измеряется долей покрытия: товар дефицитный, если покрыто меньше половины потребности, и профицитный, если выпуск и ввоз покрывают её с полуторным запасом. Штрафы и бонусы стали плавными: при небольшой нехватке или избытке они слабее, а по редким товарам действуют мягче, чем по хлебу и лесу. Преступность уменьшает производство вполсилы, а её рост ограничен +3 п.п. за ход. Хозяйственные уклады: Работорговля +50% (было +100%), Крепостничество +35% (было +50%), Корсарство −10% (было −20%); у Гильдий и Адмиралтейства убран +10% к потреблению. Цены, торговля и договоры работают как прежде, но объёмы ресурсов в единицах стали больше.',
  'balance'
where not exists (select 1 from fauxlore.changelog_entries where title='Новая модель производства и потребления');

update fauxlore._settings
set value_json = to_jsonb((value_json#>>'{}')::bigint + 1)
where key = 'data_revision';
delete from fauxlore.state_resource_modifier_cache;
notify pgrst, 'reload schema';

commit;
