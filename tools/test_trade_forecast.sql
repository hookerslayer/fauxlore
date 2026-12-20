-- Единый SQL-прогноз внутренней торговли: полнота, формула баланса,
-- доля keep_percent, плановый импорт по действующим договорам и отсутствие
-- JS-дубля (статическая часть — в mjs-тесте).
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  bad integer;
  sample_state integer;
  sample_resource text;
  v_available numeric;
  v_zone_export numeric;
  v_balance numeric;
  summary jsonb;
  duty_sum numeric;
  turnover_sum numeric;
begin
  select count(*) into bad
  from (select s.id from fauxlore.map_categories s
        cross join lateral fauxlore.state_trade_forecast(s.id) f
        where s.layer='states' group by s.id having count(*)<>19) q;
  if bad>0 then raise exception 'Торговый прогноз неполный у % государств',bad; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer='states'
    and abs(f.balance-round(f.production-f.consumption+f.contract_import+f.zone_import-f.contract_export-f.zone_export,6))>0.01;
  if bad>0 then raise exception 'Баланс не совпадает с производством, потреблением, импортом и экспортом: %',bad; end if;

  select count(*) into bad
  from (select coalesce(sum(f.contract_import),0) imp,coalesce(sum(f.contract_export),0) exp
        from fauxlore.map_categories s
        cross join lateral fauxlore.state_trade_forecast(s.id) f
        where s.layer='states') totals
  where abs(imp-exp)>0.01;
  if bad>0 then raise exception 'Плановый импорт по договорам не совпадает с плановым экспортом'; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer='states' and f.available>0 and abs(f.balance-f.available)>0.01;
  if bad>0 then raise exception 'Положительный баланс не совпадает с доступным остатком: %',bad; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer='states' and f.keep_percent>=100 and f.zone_export<>0;
  if bad>0 then raise exception 'При 100%% удержания остаётся экспорт в зону: %',bad; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer='states' and f.keep_percent<=0 and f.available<>0;
  if bad>0 then raise exception 'При 0%% удержания осталось доступно: %',bad; end if;

  select s.id,f.resource_name into sample_state,sample_resource
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer='states' and f.available>0
  order by s.id,f.resource_name limit 1;
  if sample_state is null then raise exception 'Нет ресурса с положительным доступным остатком для проверки'; end if;

  insert into fauxlore.state_resource_trade_policies(state_id,resource_name,keep_percent)
  values(sample_state,sample_resource,100)
  on conflict(state_id,resource_name) do update set keep_percent=excluded.keep_percent,updated_at=now();
  select f.available,f.zone_export,f.balance into v_available,v_zone_export,v_balance
  from fauxlore.state_trade_forecast(sample_state) f where f.resource_name=sample_resource;
  if v_zone_export<>0 or v_available<=0 or abs(v_balance-v_available)>0.01 then
    raise exception 'При 100%% удержания %/%: доступно %, экспорт %, баланс %',
      sample_state,sample_resource,v_available,v_zone_export,v_balance;
  end if;

  update fauxlore.state_resource_trade_policies set keep_percent=0,updated_at=now()
  where state_id=sample_state and resource_name=sample_resource;
  select f.available,f.zone_export,f.balance into v_available,v_zone_export,v_balance
  from fauxlore.state_trade_forecast(sample_state) f where f.resource_name=sample_resource;
  if v_available<>0 or v_zone_export<=0 or abs(v_balance)>0.01 then
    raise exception 'При 0%% удержания %/%: доступно %, экспорт %, баланс %',
      sample_state,sample_resource,v_available,v_zone_export,v_balance;
  end if;

  if (select count(*) from fauxlore.trade_zone_forecast())<>5 then
    raise exception 'Прогноз торговых зон вернул не все зоны';
  end if;

  summary:=fauxlore.state_trade_forecast_summary(sample_state);
  if not (summary ? 'resources' and summary ? 'zones' and summary ? 'internal_income'
    and summary ? 'estate_income_by_name' and summary ? 'adjusted_estate_income'
    and summary ? 'adjusted_internal_income' and summary ? 'market_income'
    and summary ? 'zone_income_by_estate') then
    raise exception 'Сводка торгового прогноза неполная';
  end if;
  select coalesce(sum(duty_income),0),coalesce(sum(turnover),0) into duty_sum,turnover_sum
  from fauxlore.state_trade_forecast(sample_state);
  if (summary->>'internal_income')::numeric<>duty_sum or (summary->>'total_turnover')::numeric<>turnover_sum then
    raise exception 'Сводка не совпадает с суммой строк прогноза';
  end if;

  raise notice 'Unified trade forecast checks passed (state %)',sample_state;
end $check$;

rollback;
