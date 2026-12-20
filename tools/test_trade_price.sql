-- Guard динамической цены торговли: trade_dynamic_price, trade_step_price,
-- trade_resource_elasticity и их потребители в SQL-прогнозах.
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  bad integer;
  def text;
begin
  if abs(fauxlore.trade_dynamic_price(100, 1, 200, 100) - 200) > 0.0001 then
    raise exception 'trade_dynamic_price: ожидалось 200';
  end if;
  if abs(fauxlore.trade_dynamic_price(100, 1, 0, 100) - 20) > 0.0001 then
    raise exception 'trade_dynamic_price: не работает нижняя граница 0.2';
  end if;
  if abs(fauxlore.trade_dynamic_price(100, 1, 1000, 100) - 500) > 0.0001 then
    raise exception 'trade_dynamic_price: не работает верхняя граница 5';
  end if;
  if fauxlore.trade_dynamic_price(0, 1, 10, 10) <> 0 then
    raise exception 'trade_dynamic_price: нулевая база должна давать 0';
  end if;

  if abs(fauxlore.trade_step_price(100, 1, 200, 100, 100) - 110) > 0.0001 then
    raise exception 'trade_step_price: шаг вверх должен ограничиваться 10%%';
  end if;
  if abs(fauxlore.trade_step_price(100, 1, 200, 100, 0) - 110) > 0.0001 then
    raise exception 'trade_step_price: нулевая предыдущая цена заменяется базой';
  end if;
  if abs(fauxlore.trade_step_price(100, 1, 1000, 100, 100) - 110) > 0.0001 then
    raise exception 'trade_step_price: шаг к высокой цели не должен превышать 10%%';
  end if;
  if abs(fauxlore.trade_step_price(100, 1, 0, 100, 100) - 90) > 0.0001 then
    raise exception 'trade_step_price: шаг вниз должен ограничиваться 10%%';
  end if;

  if abs(fauxlore.trade_resource_elasticity('Зерно') - 0.4) > 0.000001 then
    raise exception 'trade_resource_elasticity: неверная эластичность Зерна';
  end if;
  if abs(fauxlore.trade_resource_elasticity('Эфемера') - 4.5) > 0.000001 then
    raise exception 'trade_resource_elasticity: неверная эластичность Эфемеры';
  end if;
  if fauxlore.trade_resource_elasticity('Неизвестный ресурс') <> 0 then
    raise exception 'trade_resource_elasticity: неизвестный ресурс должен давать 0';
  end if;

  def := pg_get_functiondef('fauxlore.state_trade_forecast(integer)'::regprocedure);
  if position('trade_step_price' in def) = 0 or position('trade_resource_elasticity' in def) = 0 then
    raise exception 'state_trade_forecast больше не использует общую формулу цены';
  end if;
  def := pg_get_functiondef('fauxlore.trade_zone_forecast()'::regprocedure);
  if position('trade_step_price' in def) = 0 or position('trade_resource_elasticity' in def) = 0 then
    raise exception 'trade_zone_forecast больше не использует общую формулу цены';
  end if;
  def := pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  if position('trade_step_price' in def) = 0 then
    raise exception 'finish_trade_value_turn больше не использует trade_step_price';
  end if;
  def := pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  if position('trade_step_price' in def) = 0 then
    raise exception 'clear_trade_zones_after_budget больше не использует trade_step_price';
  end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  where s.layer = 'states' and f.base_price > 0
    and (f.dynamic_price < f.base_price * 0.2 - 0.0001
      or f.dynamic_price > f.base_price * 5 + 0.0001
      or f.price_trend not in ('up', 'down', 'stable'));
  if bad > 0 then
    raise exception 'state_trade_forecast: цена вышла за границы 0.2–5 или неверный тренд: %', bad;
  end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  cross join lateral (
    select coalesce((
      select nullif(t.dynamic_price, 0)
      from fauxlore.trade_state_resource_turns t
      where t.state_id = s.id and t.resource_name = f.resource_name
      order by t.year desc, t.turn desc
      limit 1), f.base_price) previous_price
  ) p
  where s.layer = 'states' and f.base_price > 0
    and abs(f.dynamic_price - p.previous_price) > p.previous_price * 0.1 + 0.0001;
  if bad > 0 then
    raise exception 'state_trade_forecast: цена изменилась больше чем на 10%% за шаг: %', bad;
  end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_trade_forecast(s.id) f
  cross join lateral (
    select coalesce((
      select nullif(t.dynamic_price, 0)
      from fauxlore.trade_state_resource_turns t
      where t.state_id = s.id and t.resource_name = f.resource_name
      order by t.year desc, t.turn desc
      limit 1), f.base_price) previous_price
  ) p
  where s.layer = 'states' and f.base_price > 0
    and f.price_trend <> case when f.dynamic_price > p.previous_price then 'up'
      when f.dynamic_price < p.previous_price then 'down' else 'stable' end;
  if bad > 0 then
    raise exception 'state_trade_forecast: тренд не соответствует предыдущей цене: %', bad;
  end if;

  select count(*) into bad
  from fauxlore.trade_zone_forecast() z
  cross join lateral jsonb_array_elements(z.resources) r
  cross join lateral (
    select coalesce(nullif((
      select t.dynamic_price
      from fauxlore.trade_zone_resource_turns t
      where t.zone_id = z.zone_id and t.resource_name = r->>'resource_name'
      order by t.year desc, t.turn desc
      limit 1), 0), (r->>'base_price')::numeric) previous_price
  ) p
  where abs((r->>'dynamic_price')::numeric -
      fauxlore.trade_step_price((r->>'base_price')::numeric,
        fauxlore.trade_resource_elasticity(r->>'resource_name'),
        (r->>'demand')::numeric,
        (r->>'local_supply')::numeric,
        p.previous_price)) > 0.0001;
  if bad > 0 then
    raise exception 'trade_zone_forecast: dynamic_price не совпал с trade_step_price: %', bad;
  end if;

  raise notice 'Dynamic trade price checks passed';
end $check$;

rollback;
