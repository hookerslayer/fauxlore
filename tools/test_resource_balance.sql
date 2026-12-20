-- Проверка механики профицита и дефицита ресурсов.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_resource_balance.sql
-- Скрипт работает в транзакции и завершается откатом, данные не меняются.
begin;

do $check$
declare
  effects integer;
  journal_turn record;
  example_state integer;
  statuses integer;
  bad_status integer;
  base_count integer;
  full_count integer;
  resource_count integer;
  clean_state integer;
  clean_count integer;
  limit_base integer;
  limit_modifier numeric;
  limit_effective integer;
  trade_year integer;
  before_amount numeric;
  after_amount numeric;
  old_net numeric;
  latest record;
  keep_value numeric;
  before_available numeric;
  after_available numeric;
  before_surplus numeric;
  after_surplus numeric;
  old_zone_imports numeric;
  old_contract_imports numeric;
  old_imports numeric;
  expected_available numeric;
begin
  select count(*) into effects from fauxlore.resource_balance_effects;
  if effects<60 then raise exception 'Слишком мало эффектов ресурсов: %',effects; end if;

  select year,turn into journal_turn from fauxlore.trade_state_resource_turns
    order by year desc,turn desc limit 1;
  if journal_turn is null then raise exception 'Нет журнала торговых ресурсов'; end if;

  select state_id into example_state from fauxlore.trade_state_resource_turns
    where year=journal_turn.year and turn=journal_turn.turn
    group by state_id having count(*)>3 order by state_id limit 1;

  select count(*) into statuses from fauxlore.state_resource_balances(example_state);
  if statuses=0 then raise exception 'Нет статусов ресурсов для государства %',example_state; end if;

  select count(*) into bad_status
  from fauxlore.state_resource_balances(example_state) b
  join fauxlore.state_resource_consumption(example_state,true) c using(resource_name)
  where (b.status='deficit' and (c.consumption<=0 or b.amount>=-c.consumption/2))
     or (b.status='surplus' and (c.consumption<=0 or b.amount<c.consumption/2))
     or (b.status='normal' and c.consumption>0 and (b.amount<-c.consumption/2 or b.amount>=c.consumption/2));
  if bad_status>0 then raise exception 'Порог статуса нарушен у % строк',bad_status; end if;

  select count(*) into full_count from jsonb_array_elements(fauxlore.state_permanent_modifiers(example_state));
  select count(*) into base_count from jsonb_array_elements(fauxlore.state_permanent_modifiers_base(example_state));
  if full_count<base_count then raise exception 'Потеряны базовые модификаторы: % < %',full_count,base_count; end if;

  select count(*) into resource_count from jsonb_array_elements(fauxlore.state_permanent_modifiers(example_state))
    where value->>'source_kind'='resource';
  if resource_count>0 and full_count<>base_count+resource_count then
    raise exception 'Неверная сумма модификаторов: % <> % + %',full_count,base_count,resource_count;
  end if;

  -- Фактический ввоз прошлого расчётного хода входит в баланс и в стартовый
  -- излишек исполнения договоров; фактический ввоз из торговой зоны входит
  -- ещё и в прогноз доступности. Ожидаемый ввоз по действующим договорам
  -- берётся из самих договоров, а не из журнала прошлого хода.
  select r.* into latest
  from fauxlore.trade_state_resource_turns r
  where r.state_id=1 and r.resource_name='Зерно'
    and (r.year,r.turn)=(journal_turn.year,journal_turn.turn);
  if latest.year is null then
    raise exception 'Для проверки торговли нет строки Зерна государства 1';
  end if;
  old_net:=coalesce(latest.contract_import,0)+coalesce(latest.zone_import,0)
    -coalesce(latest.contract_export,0)-coalesce(latest.zone_export,0);
  old_imports:=coalesce(latest.contract_import,0)+coalesce(latest.zone_import,0);
  old_zone_imports:=coalesce(latest.zone_import,0);
  old_contract_imports:=coalesce(latest.contract_import,0);
  select coalesce((select keep_percent from fauxlore.state_resource_trade_policies
    where state_id=1 and resource_name='Зерно'),100) into keep_value;
  select b.amount into before_amount from fauxlore.state_resource_balances(1) b where b.resource_name='Зерно';
  select f.available into before_available from fauxlore.state_resource_forecast(1) f where f.resource_name='Зерно';
  select f.settlement_surplus into before_surplus from fauxlore.state_resource_forecast(1) f where f.resource_name='Зерно';
  trade_year:=journal_turn.year+1000;
  insert into fauxlore.trade_state_resource_turns
    (year,turn,state_id,resource_name,production,consumption,contract_import,contract_export,
     zone_import,zone_export,base_price,dynamic_price,internal_quantity,turnover,duty_income)
  values(trade_year,1,1,'Зерно',0,0,old_contract_imports+100000,latest.contract_export,old_zone_imports+100000,latest.zone_export,
    latest.base_price,latest.dynamic_price,0,0,0)
  on conflict do nothing;
  select b.amount into after_amount from fauxlore.state_resource_balances(1) b where b.resource_name='Зерно';
  if after_amount<>before_amount+200000 then
    raise exception 'Баланс не учитывает фактический ввоз: % -> % (старый поток %)',before_amount,after_amount,old_net;
  end if;
  select f.available into after_available from fauxlore.state_resource_forecast(1) f where f.resource_name='Зерно';
  if before_available>0 then
    expected_available:=before_available+100000*keep_value/100;
    if after_available<>expected_available then
      raise exception 'Доступность не учитывает фактический ввоз из зоны: % -> % (ожидалось %)',
        before_available,after_available,expected_available;
    end if;
  end if;
  select f.settlement_surplus into after_surplus from fauxlore.state_resource_forecast(1) f where f.resource_name='Зерно';
  if before_surplus>0 and after_surplus<>before_surplus+200000 then
    raise exception 'Стартовый излишек договоров не учитывает фактический ввоз: % -> %',
      before_surplus,after_surplus;
  end if;
  delete from fauxlore.trade_state_resource_turns where year=trade_year and state_id=1;
  select b.amount into after_amount from fauxlore.state_resource_balances(1) b where b.resource_name='Зерно';
  if after_amount<>before_amount then raise exception 'Удаление пробного потока не восстановило баланс'; end if;
  select f.available into after_available from fauxlore.state_resource_forecast(1) f where f.resource_name='Зерно';
  if after_available<>before_available then raise exception 'Удаление пробного потока не восстановило доступность'; end if;

  -- Государство без журнала не имеет торговых потоков, но его текущие
  -- ресурсные статусы и модификаторы считаются по собственному производству.
  select sp.state_id into clean_state from fauxlore.state_profiles sp
    where not exists(select 1 from fauxlore.trade_state_resource_turns r where r.state_id=sp.state_id) limit 1;
  if clean_state is not null then
    select count(*) into clean_count from fauxlore.state_trade_flows(clean_state);
    if clean_count>0 then raise exception 'У государства без журнала есть торговые потоки: %',clean_count; end if;
    select count(*) into clean_count from fauxlore.state_resource_balances(clean_state);
    if clean_count<>19 then raise exception 'У государства без журнала неполный баланс: %',clean_count; end if;
  end if;

  if position('construction_cost' in pg_get_functiondef('public.garrison_api(text,integer,integer,jsonb)'::regprocedure))=0 then
    raise exception 'Стоимость строительства не учитывает модификатор'; end if;
  if position('construction_cost' in pg_get_functiondef('fauxlore.military_start_port_construction(integer,jsonb)'::regprocedure))=0 then
    raise exception 'Стоимость порта не учитывает модификатор'; end if;
  if position('colonization_cost' in pg_get_functiondef('fauxlore.colonization_api(text,integer,jsonb)'::regprocedure))=0 then
    raise exception 'Стоимость колонизации не учитывает модификатор'; end if;
  if position('key_estate_loyalty' in pg_get_functiondef('fauxlore.effective_estate_loyalties(integer)'::regprocedure))=0 then
    raise exception 'Лояльность ключевых сословий не учитывает модификатор'; end if;

  -- Действующий лимит развития = база + модификаторы, и оба значения отдаются API.
  select (fauxlore.state_indicators(example_state)->>'development_limit_base')::integer,
    (fauxlore.state_indicators(example_state)->>'development_limit_modifier')::numeric,
    (fauxlore.state_indicators(example_state)->>'development_limit')::integer
    into limit_base,limit_modifier,limit_effective;
  if limit_base is null or limit_modifier is null or limit_effective is null then
    raise exception 'API не отдаёт базовый и действующий лимит развития'; end if;
  if limit_effective<>greatest(0,(limit_base+limit_modifier)::integer) then
    raise exception 'Лимит развития не равен базе с модификаторами: % <> % + %',limit_effective,limit_base,limit_modifier; end if;
  if limit_modifier<>fauxlore.state_permanent_modifier_total(example_state,array['development_limit_flat'],null,null) then
    raise exception 'Модификатор лимита развития не совпадает с суммой модификаторов'; end if;

  raise notice 'Resource balance modifiers: % effects, state %, % statuses, % resource modifiers',
    effects,example_state,statuses,resource_count;
end $check$;

rollback;
