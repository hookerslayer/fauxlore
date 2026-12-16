-- Проверка механики перегруза лимита развития и потолка контроля.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_development_control.sql
-- Скрипт работает в транзакции и завершается откатом, данные не меняются.
begin;

do $check$
declare
  cfg jsonb;
  target_state integer;
  sample_province integer;
  sample_state integer;
  sample_class text;
  base_cap numeric;
  ratio numeric;
  expected numeric;
  actual numeric;
  current_value numeric;
  effective_value numeric;
  protected_province integer;
  protected_state integer;
  town_province integer;
  town_state integer;
  town_neighbor integer;
  town_neighbor_state integer;
  load_expected numeric;
  before_tax numeric;
  after_tax numeric;
  before_rec numeric;
  after_rec numeric;
begin
  select config into cfg from fauxlore.economy_parameters where singleton;
  if cfg->'stateEffects' ? 'overloadCorruptionPerRatio' or cfg->'stateEffects' ? 'overloadCorruptionCapPP' then
    raise exception 'Коэффициенты перегруза коррупции всё ещё находятся в конфигурации';
  end if;
  if (fauxlore.corruption_step(999999,1,0.5,cfg)->>'corruption_overload_step_pp')::numeric<>0 then
    raise exception 'Перегруз всё ещё добавляет коррупцию';
  end if;
  if (fauxlore.corruption_step(999999,1,0.4,cfg)->>'corruption_step_pp')::numeric<>1 then
    raise exception 'Вклад стабильности в коррупцию сломан';
  end if;

  -- Взвешенная нагрузка и периферийная провинция в одном государстве.
  with graph as (select neighbors from fauxlore.map_adjacency where singleton),
  owned as (
    select p.id,p.province_class,v.category_id as state_id
    from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
    where p.kind='land'
  ),
  peripheral as (
    select o.id,o.state_id
    from owned o
    where o.province_class not in ('Столица','Город','Городок')
      and not exists(
        select 1 from graph g
        cross join lateral jsonb_array_elements_text(g.neighbors->o.id::text) n(value)
        join owned q on q.id=n.value::integer and q.state_id=o.state_id
        where q.province_class in ('Столица','Город')
      )
  )
  select o.state_id,o.id,fauxlore.state_development_overload_ratio(o.state_id,false)
  into target_state,sample_province,ratio
  from peripheral o
  order by fauxlore.state_development_overload_ratio(o.state_id,false) desc,o.state_id,o.id
  limit 1;

  if target_state is null then raise exception 'Не найдено государство с периферийной провинцией'; end if;

  select coalesce(sum(greatest(0,coalesce(p.development,0))*coalesce(r.dev_limit_weight,1)),0)
  into load_expected
  from fauxlore.provinces p
  join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
  left join fauxlore.province_type_rules r on r.province_type=p.province_class
  where p.kind='land';
  if fauxlore.state_development_load(target_state)<>load_expected then
    raise exception 'Взвешенная нагрузка не совпадает с расчётом по типам: % <> %',
      fauxlore.state_development_load(target_state),load_expected;
  end if;

  if ratio=0 then
    update fauxlore.state_profiles set development_limit=0 where state_id=target_state;
    ratio:=fauxlore.state_development_overload_ratio(target_state,false);
  end if;
  if ratio<=0 then raise exception 'Не удалось получить перегруз для государства %',target_state; end if;

  select p.province_class,coalesce(r.control_cap,100)
  into sample_class,base_cap
  from fauxlore.provinces p left join fauxlore.province_type_rules r on r.province_type=p.province_class
  where p.id=sample_province;
  expected:=base_cap*greatest(0.25,1::numeric/(1+ratio));
  actual:=fauxlore.province_control_cap(sample_province,null);
  if abs(actual-expected)>0.0001 then
    raise exception 'Потолок периферийной провинции % неверен: % <> % (база %, r=%)',
      sample_province,actual,expected,base_cap,ratio;
  end if;
  select (item->>'control_cap')::numeric into actual
  from jsonb_array_elements(fauxlore.map_payload_unfiltered()->'provinces') item
  where (item->>'id')::integer=sample_province;
  if abs(actual-expected)>0.0001 then
    raise exception 'Потолок периферийной провинции % в карте не совпадает с сервером: % <> %',
      sample_province,actual,expected;
  end if;
  current_value:=fauxlore.province_current_control(sample_province,null);
  effective_value:=fauxlore.effective_province_control(sample_province,null);
  if abs(effective_value-least(current_value,actual))>0.0001 then
    raise exception 'Действующий контроль не равен минимуму текущего и потолка';
  end if;

  -- Городок защищает только себя.
  select p.id,v.category_id into town_province,town_state
  from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
  where p.kind='land' and p.province_class='Городок'
  order by p.id limit 1;
  if town_province is not null then
    update fauxlore.state_profiles set development_limit=0 where state_id=town_state;
    select coalesce(r.control_cap,100) into base_cap
    from fauxlore.provinces p left join fauxlore.province_type_rules r on r.province_type=p.province_class
    where p.id=town_province;
    actual:=fauxlore.province_control_cap(town_province,null);
    if abs(actual-base_cap)>0.0001 then
      raise exception 'Городок % потерял потолок контроля: % <> %',town_province,actual,base_cap;
    end if;
  end if;

  -- Столица и Город защищают соседние сухопутные земли своего государства.
  with graph as (select neighbors from fauxlore.map_adjacency where singleton),
  owned as (
    select p.id,p.province_class,v.category_id as state_id
    from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
    where p.kind='land'
  )
  select o.id,o.state_id into protected_province,protected_state
  from owned o
  where o.province_class not in ('Столица','Город','Городок')
    and exists(
      select 1 from graph g
      cross join lateral jsonb_array_elements_text(g.neighbors->o.id::text) n(value)
      join owned q on q.id=n.value::integer and q.state_id=o.state_id
      where q.province_class in ('Столица','Город')
    )
  order by o.id limit 1;
  if protected_province is not null then
    update fauxlore.state_profiles set development_limit=0 where state_id=protected_state;
    select coalesce(r.control_cap,100) into base_cap
    from fauxlore.provinces p left join fauxlore.province_type_rules r on r.province_type=p.province_class
    where p.id=protected_province;
    actual:=fauxlore.province_control_cap(protected_province,null);
    if abs(actual-base_cap)>0.0001 then
      raise exception 'Столица/Город не защитили соседнюю провинцию %: % <> %',protected_province,actual,base_cap;
    end if;
  end if;

  -- Поселение рядом только с Городком не считается защищённым.
  with graph as (select neighbors from fauxlore.map_adjacency where singleton),
  owned as (
    select p.id,p.province_class,v.category_id as state_id
    from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
    where p.kind='land'
  )
  select o.id,o.state_id into town_neighbor,town_neighbor_state
  from owned o
  where o.province_class not in ('Столица','Город','Городок')
    and not exists(
      select 1 from graph g
      cross join lateral jsonb_array_elements_text(g.neighbors->o.id::text) n(value)
      join owned q on q.id=n.value::integer and q.state_id=o.state_id
      where q.province_class in ('Столица','Город')
    )
    and exists(
      select 1 from graph g
      cross join lateral jsonb_array_elements_text(g.neighbors->o.id::text) n(value)
      join owned q on q.id=n.value::integer and q.state_id=o.state_id
      where q.province_class='Городок'
    )
  order by o.id limit 1;
  if town_neighbor is not null then
    update fauxlore.state_profiles set development_limit=0 where state_id=town_neighbor_state;
    select coalesce(r.control_cap,100) into base_cap
    from fauxlore.provinces p left join fauxlore.province_type_rules r on r.province_type=p.province_class
    where p.id=town_neighbor;
    ratio:=fauxlore.state_development_overload_ratio(town_neighbor_state,false);
    expected:=base_cap*greatest(0.25,1::numeric/(1+ratio));
    actual:=fauxlore.province_control_cap(town_neighbor,null);
    if abs(actual-expected)>0.0001 then
      raise exception 'Городок ошибочно защищает соседа %: % <> %',town_neighbor,actual,expected;
    end if;
  end if;

  -- Потолок контроля должен влиять и на налоги, и на рекрутов.
  update fauxlore.state_profiles set development_limit=0 where state_id=target_state;
  select coalesce(sum(amount),0) into before_tax from fauxlore.state_tax_forecast(target_state);
  before_rec:=(fauxlore.state_recruitment(target_state)->>'recruit_limit')::numeric;
  update fauxlore.state_profiles set development_limit=1000000 where state_id=target_state;
  select coalesce(sum(amount),0) into after_tax from fauxlore.state_tax_forecast(target_state);
  after_rec:=(fauxlore.state_recruitment(target_state)->>'recruit_limit')::numeric;
  if after_tax<=before_tax then
    raise exception 'Потолок контроля не влияет на налоги: % <> %',before_tax,after_tax;
  end if;
  if after_rec<=before_rec then
    raise exception 'Потолок контроля не влияет на лимит рекрутов: % <> %',before_rec,after_rec;
  end if;

  raise notice 'Development control checks passed: state %, province %, r=%, tax % -> %, recruits % -> %',
    target_state,sample_province,ratio,before_tax,after_tax,before_rec,after_rec;
end $check$;

rollback;
