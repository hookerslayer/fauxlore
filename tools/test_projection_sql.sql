-- Guard SQL-проекций политики и финансов после переноса из JS.
begin;

create temp table _projection_sql_check on commit drop as
select s.id,
  fauxlore.state_finance_forecast(s.id) f,
  fauxlore.state_indicators(s.id) ind,
  fauxlore.state_politics_projection(s.id) p
from fauxlore.map_categories s
where s.layer = 'states' and s.id in (1, 3);

do $check$
declare
  bad integer;
  def text;
begin
  def := pg_get_functiondef('fauxlore.state_finance_forecast(integer)'::regprocedure);
  if position('state_tax_forecast' in def) = 0
      or position('state_trade_forecast_summary' in def) = 0
      or position('military_upkeep_summary' in def) = 0 then
    raise exception 'state_finance_forecast больше не читает канонические SQL-источники';
  end if;

  def := pg_get_functiondef('fauxlore.state_politics_projection(integer)'::regprocedure);
  if position('state_indicators' in def) = 0
      or position('effective_estate_loyalties' in def) > 0 then
    raise exception 'state_politics_projection должен опираться на state_indicators';
  end if;

  select count(*) into bad
  from _projection_sql_check x
  where not (
    x.f ? 'trade_gold_in' and x.f ? 'trade_gold_out' and x.f ? 'sponsor_garrison'
    and x.f ? 'upkeep' and x.f ? 'army_by_estate' and x.f ? 'port_upkeep'
    and x.f ? 'colony_upkeep' and x.f ? 'estate_budget' and x.f ? 'current_balances'
    and x.f ? 'treasury_income_rows' and x.f ? 'treasury_expense_rows'
    and x.f ? 'prestige_income_rows' and x.f ? 'prestige_expense_rows'
    and x.f ? 'treasury_saldo' and x.f ? 'prestige_saldo'
    and x.f ? 'current_treasury' and x.f ? 'current_prestige' and x.f ? 'prestige_limit'
    and x.f ? 'next_treasury' and x.f ? 'next_prestige'
  );
  if bad > 0 then
    raise exception 'state_finance_forecast вернул неполный результат: % государств', bad;
  end if;

  select count(*) into bad
  from _projection_sql_check x
  where
    (x.f->>'next_treasury')::numeric
      <> (x.f->>'current_treasury')::numeric + (x.f->>'treasury_saldo')::numeric
    or (x.f->>'next_prestige')::numeric
      <> least((x.f->>'prestige_limit')::numeric,
        (x.f->>'current_prestige')::numeric + (x.f->>'prestige_saldo')::numeric)
    or (x.f->>'current_prestige')::numeric
      <> floor(fauxlore.state_prestige(x.id))
    or (x.f->>'prestige_limit')::integer
      <> fauxlore.state_prestige_limit(x.id)
    or (x.f->>'current_prestige')::numeric > (x.f->>'prestige_limit')::numeric
    or jsonb_array_length(x.f->'treasury_income_rows') <> 5
    or jsonb_array_length(x.f->'treasury_expense_rows') <> 6
    or (select count(*) from jsonb_each(x.f->'estate_budget') e) <> 5
    or exists (
      select 1 from jsonb_each(x.f->'estate_budget') e
      where (e.value->>'saldo')::numeric
        <> (e.value->>'income')::numeric - (e.value->>'expense')::numeric
    );
  if bad > 0 then
    raise exception 'state_finance_forecast нарушил арифметику прогноза: % государств', bad;
  end if;

  select count(*) into bad
  from _projection_sql_check x
  where
    (x.p->'derived'->>'stateStability')::numeric <> (x.ind->>'stability')::numeric
    or (x.p->'derived'->>'estateBlock')::numeric <> (x.ind->'stability_blocks'->>'estate')::numeric
    or (x.p->'derived'->'racialReligiousStability'->>'race')::numeric
      <> (x.ind->'stability_blocks'->>'race')::numeric
    or (x.p->'derived'->'racialReligiousStability'->>'religion')::numeric
      <> (x.ind->'stability_blocks'->>'religion')::numeric
    or (select count(*) from jsonb_each(x.p->'derived'->'estateModifierBreakdown') e) <> 4
    or (select count(*) from jsonb_each(x.p->'derived'->'estateInfluence') e) <> 4
    or (select count(*) from jsonb_each(x.p->'derived'->'estateLoyalty') e) <> 4
    or not (x.p->'system_effects' ? 'crimeTaxMultiplier')
    or not (x.p->'system_effects' ? 'peasantRawLoyalty');
  if bad > 0 then
    raise exception 'state_politics_projection не совпал с state_indicators: % государств', bad;
  end if;

  select count(*) into bad
  from _projection_sql_check x
  where exists (
    select 1
    from jsonb_array_elements(x.ind->'estate_loyalties') l
    where abs((x.p->'derived'->'estateLoyalty'->>(l->>'name'))::numeric
        - (l->>'effective_loyalty')::numeric) > 0.0000001
      or abs((x.p->'derived'->'estateInfluence'->>(l->>'name'))::numeric
        - (l->>'influence')::numeric) > 0.0000001
  );
  if bad > 0 then
    raise exception 'state_politics_projection разошёлся с estate_loyalties: % государств', bad;
  end if;

  if to_regprocedure(
      'fauxlore.state_finance_forecast_prepared(integer,jsonb,jsonb,jsonb,jsonb)') is null
      or to_regprocedure(
        'public.state_finance_forecast_prepared_api(integer,jsonb,jsonb,jsonb,jsonb)') is null then
    raise exception 'state_finance_forecast_prepared или его API-обёртка не созданы';
  end if;

  raise notice 'Projection SQL checks passed';
end $check$;

rollback;
