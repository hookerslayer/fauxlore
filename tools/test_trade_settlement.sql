-- Договоры: импорт в прогнозе — ожидаемые поставки, а исполнение договора
-- не должно вычитать его собственный согласованный объём из стартового излишка.
-- Сценарий: два договора по 40% излишка подряд должны быть исполнены полностью.
-- Раньше trade_resource_surplus возвращал остаток уже после вычета всех
-- договоров и доли «Остаётся, %», поэтому первый договор получал лишь
-- min(requested, surplus - requested). Скрипт работает в транзакции с откатом.
begin;

do $check$
declare
  cal_year integer; cal_turn integer;
  sample_state integer; partner_state integer; sample_resource text;
  stock numeric; q1 numeric; q2 numeric; a1 bigint; a2 bigint;
  from_prov integer; to_prov integer; creator bigint;
  sent1 numeric; sent2 numeric; got numeric; forecast_import numeric;
begin
  select year,turn into cal_year,cal_turn from fauxlore.game_calendar where singleton;

  -- Изолируем сценарий: временно отменяем все действующие договоры (откат в конце).
  update fauxlore.trade_agreements set status='cancelled' where status='accepted';

  select s.id,f.resource_name,f.settlement_surplus into sample_state,sample_resource,stock
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_resource_forecast(s.id) f
  where s.layer='states' and f.settlement_surplus>=100
  order by s.id,f.resource_name limit 1;
  if sample_state is null then
    raise exception 'Нет ресурса с достаточным излишком для проверки договора';
  end if;

  select id into partner_state from fauxlore.map_categories
    where layer='states' and id<>sample_state order by id limit 1;
  select id into from_prov from fauxlore.provinces order by id limit 1;
  select id into to_prov from fauxlore.provinces where id<>from_prov order by id limit 1;
  select id into creator from fauxlore.accounts order by id limit 1;

  insert into fauxlore.state_resource_trade_policies(state_id,resource_name,keep_percent)
  values(sample_state,sample_resource,100)
  on conflict(state_id,resource_name) do update
    set keep_percent=excluded.keep_percent,updated_at=now();

  q1:=floor(stock*0.4*100)/100;
  q2:=q1;
  if q1<=0 then raise exception 'Нулевой объём проверочного договора'; end if;

  insert into fauxlore.trade_agreements(from_state_id,to_state_id,from_city_province_id,to_city_province_id,
    route_province_ids,terms,status,proposal_cost,created_by,created_year,created_turn,accepted_year,accepted_turn)
  values(sample_state,partner_state,from_prov,to_prov,array[from_prov,to_prov],
    jsonb_build_object('from_goods',jsonb_build_array(jsonb_build_object('name',sample_resource,'quantity',q1)),
      'to_goods','[]'::jsonb,'from_gold',0,'to_gold',0),
    'accepted',0,creator,cal_year,cal_turn,cal_year,cal_turn) returning id into a1;
  insert into fauxlore.trade_agreements(from_state_id,to_state_id,from_city_province_id,to_city_province_id,
    route_province_ids,terms,status,proposal_cost,created_by,created_year,created_turn,accepted_year,accepted_turn)
  values(sample_state,partner_state,from_prov,to_prov,array[from_prov,to_prov],
    jsonb_build_object('from_goods',jsonb_build_array(jsonb_build_object('name',sample_resource,'quantity',q2)),
      'to_goods','[]'::jsonb,'from_gold',0,'to_gold',0),
    'accepted',0,creator,cal_year,cal_turn,cal_year,cal_turn) returning id into a2;

  -- Прогноз импорта получателя сразу видит ожидаемые поставки по договорам.
  select contract_import into forecast_import
  from fauxlore.state_trade_forecast(partner_state)
  where resource_name=sample_resource;
  if forecast_import<>q1+q2 then
    raise exception 'Прогноз импорта % не равен ожидаемым поставкам % по договорам',
      forecast_import,q1+q2;
  end if;

  -- Запускаем только расчёт договоров: временная таблица с тем же NEW, что у
  -- turn_economy_reports, и триггер settlement на будущий расчётный ход.
  create temporary table pg_temp.trade_report_probe(year integer,turn integer) on commit drop;
  create trigger trade_settlement_probe after insert on pg_temp.trade_report_probe
    for each row execute function fauxlore.settle_trade_contracts_after_budget();
  insert into pg_temp.trade_report_probe values(cal_year+1000,1);

  select sent into sent1 from fauxlore.trade_settlements
  where agreement_id=a1 and year=cal_year+1000 and turn=1
    and direction='forward' and item_kind='resource' and item_name=sample_resource;
  select sent into sent2 from fauxlore.trade_settlements
  where agreement_id=a2 and year=cal_year+1000 and turn=1
    and direction='forward' and item_kind='resource' and item_name=sample_resource;
  if sent1 is distinct from q1 or sent2 is distinct from q2 then
    raise exception 'Договор %/% в % (%): отправлено % и % вместо согласованных % и %',
      sample_state,partner_state,sample_resource,stock,sent1,sent2,q1,q2;
  end if;

  select coalesce(sum(received),0) into got from fauxlore.trade_settlements
  where agreement_id in (a1,a2) and year=cal_year+1000 and turn=1 and item_kind='resource';
  if got<>q1+q2 then
    raise exception 'Получатель % получил % вместо %',partner_state,got,q1+q2;
  end if;

  raise notice 'Trade settlement probe passed: state % resource %, surplus %, sent % + %, received %',
    sample_state,sample_resource,stock,sent1,sent2,got;
end $check$;

rollback;
