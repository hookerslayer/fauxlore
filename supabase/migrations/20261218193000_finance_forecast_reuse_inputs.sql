-- Финансовый прогноз уже получает налоги, торговый прогноз, военное содержание
-- и постоянные модификаторы из снимка projection. Переиспользуем готовые SQL-ответы
-- вместо повторного вызова тяжёлых state_tax_forecast/state_indicators.

create or replace function fauxlore.state_finance_forecast_prepared(
  target_state integer,
  tax_buckets_in jsonb,
  trade_summary_in jsonb,
  military_in jsonb,
  permanent_modifiers_in jsonb
)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $function$
declare
  estates text[] := array['Корона','Знать','Духовенство','Горожане','Крестьяне'];
  estate_name text;
  tax_buckets jsonb := '{}'::jsonb;
  trade_summary jsonb;
  zone_income_by_estate jsonb := '{}'::jsonb;
  adjusted_estate_income jsonb := '{}'::jsonb;
  current_balances jsonb := '{}'::jsonb;
  tax_value numeric;
  zone_value numeric;
  adjusted_value numeric;
  trade_gold_in numeric := 0;
  trade_gold_out numeric := 0;
  sponsor_garrison jsonb := '{}'::jsonb;
  militia_by_estate jsonb := '{}'::jsonb;
  army_by_estate jsonb := '{}'::jsonb;
  estate_budget jsonb := '{}'::jsonb;
  military jsonb := '{}'::jsonb;
  formation_upkeep numeric := 0;
  upkeep numeric := 0;
  port_upkeep numeric := 0;
  colony_upkeep numeric := 0;
  current_treasury numeric := 0;
  current_prestige numeric := 0;
  treasury_saldo numeric := 0;
  prestige_saldo numeric := 0;
  treasury_income_rows jsonb := '[]'::jsonb;
  treasury_expense_rows jsonb := '[]'::jsonb;
  prestige_income_rows jsonb := '[]'::jsonb;
  prestige_expense_rows jsonb := '[]'::jsonb;
  modifier jsonb;
  income numeric;
  expense numeric;
  modifier_value numeric;
begin
  if tax_buckets_in is null then
    select coalesce(jsonb_object_agg(f.estate, f.amount), '{}'::jsonb)
      into tax_buckets
    from fauxlore.state_tax_forecast(target_state) f;
  else
    tax_buckets := tax_buckets_in;
  end if;

  trade_summary := coalesce(trade_summary_in, fauxlore.state_trade_forecast_summary(target_state));
  zone_income_by_estate := coalesce(trade_summary->'zone_income_by_estate', '{}'::jsonb);
  adjusted_estate_income := coalesce(trade_summary->'adjusted_estate_income', '{}'::jsonb);

  select coalesce(floor(sum(case when a.from_state_id = target_state
      then coalesce((a.terms->>'to_gold')::numeric, 0)
      else coalesce((a.terms->>'from_gold')::numeric, 0) end)), 0),
    coalesce(floor(sum(case when a.from_state_id = target_state
      then coalesce((a.terms->>'from_gold')::numeric, 0)
      else coalesce((a.terms->>'to_gold')::numeric, 0) end)), 0)
  into trade_gold_in, trade_gold_out
  from fauxlore.trade_agreements a
  where a.status = 'accepted'
    and (a.from_state_id = target_state or a.to_state_id = target_state);

  select coalesce(jsonb_object_agg(t.estate, t.balance), '{}'::jsonb)
    into current_balances
  from fauxlore.state_treasuries t
  where t.state_id = target_state;

  select floor(coalesce(prestige, 0))
    into current_prestige
  from fauxlore.state_profiles
  where state_id = target_state;
  current_prestige := coalesce(current_prestige, 0);
  current_treasury := floor(coalesce((current_balances->>'Корона')::numeric, 0));

  military := coalesce(military_in, fauxlore.military_upkeep_summary(target_state), '{}'::jsonb);
  foreach estate_name in array estates loop
    sponsor_garrison := sponsor_garrison || jsonb_build_object(
      estate_name,
      floor(coalesce((military->'garrison_by_estate'->>estate_name)::numeric, 0))
    );
    militia_by_estate := militia_by_estate || jsonb_build_object(
      estate_name,
      floor(coalesce((military->'militia_by_estate'->>estate_name)::numeric, 0))
    );
  end loop;

  formation_upkeep := floor(
    coalesce((military->>'army')::numeric, 0)
    + coalesce((military->>'fleet')::numeric, 0)
    + coalesce((military->>'mercenaries')::numeric, 0)
  );
  upkeep := floor(
    formation_upkeep
    + coalesce((sponsor_garrison->>'Корона')::numeric, 0)
    + coalesce((militia_by_estate->>'Корона')::numeric, 0)
  );
  port_upkeep := floor(coalesce((military->>'ports')::numeric, 0));

  select coalesce(floor(sum(floor(2000 * fauxlore.state_cost_multiplier(target_state)))), 0)
    into colony_upkeep
  from fauxlore.colonization_missions m
  where m.state_id = target_state and m.status = 'active';

  foreach estate_name in array estates loop
    if estate_name = 'Корона' then
      army_by_estate := army_by_estate || jsonb_build_object(estate_name, upkeep);
    else
      army_by_estate := army_by_estate || jsonb_build_object(
        estate_name,
        floor(
          coalesce((sponsor_garrison->>estate_name)::numeric, 0)
          + coalesce((militia_by_estate->>estate_name)::numeric, 0)
        )
      );
    end if;

    tax_value := coalesce((tax_buckets->>estate_name)::numeric, 0);
    zone_value := coalesce((zone_income_by_estate->>estate_name)::numeric, 0);
    adjusted_value := coalesce((adjusted_estate_income->>estate_name)::numeric, 0);
    income := floor(
      tax_value + zone_value + adjusted_value
      + case when estate_name = 'Корона' then trade_gold_in else 0 end
    );
    if estate_name = 'Корона' then
      expense := floor(upkeep + port_upkeep + colony_upkeep + trade_gold_out);
    else
      expense := floor(
        coalesce((sponsor_garrison->>estate_name)::numeric, 0)
        + coalesce((militia_by_estate->>estate_name)::numeric, 0)
      );
    end if;
    estate_budget := estate_budget || jsonb_build_object(
      estate_name,
      jsonb_build_object('income', income, 'expense', expense, 'saldo', income - expense)
    );
  end loop;

  treasury_income_rows := jsonb_build_array(
    jsonb_build_array('Налоговые поступления', coalesce((tax_buckets->>'Корона')::numeric, 0)),
    jsonb_build_array('Внутренняя торговля · пошлина',
      coalesce((trade_summary->>'adjusted_internal_income')::numeric, 0)),
    jsonb_build_array('Торговые зоны', coalesce((zone_income_by_estate->>'Корона')::numeric, 0)),
    jsonb_build_array('Золото по договорам', trade_gold_in),
    jsonb_build_array('Прочие разовые поступления', 0)
  );
  treasury_expense_rows := jsonb_build_array(
    jsonb_build_array('Содержание армии и флота', upkeep),
    jsonb_build_array('Содержание портов', port_upkeep),
    jsonb_build_array('Содержание колоний', colony_upkeep),
    jsonb_build_array('Платежи по торговым договорам', trade_gold_out),
    jsonb_build_array('Погашение займов', 0),
    jsonb_build_array('Прочие разовые списания', 0)
  );

  for modifier in
    select value
    from jsonb_array_elements(coalesce(
      coalesce(permanent_modifiers_in, fauxlore.state_indicators(target_state)->'permanent_modifiers'),
      '[]'::jsonb))
      with ordinality as m(value, ord)
    where value->>'key' = 'prestige' and value->>'scope' = 'Государство'
    order by ord
  loop
    modifier_value := coalesce((modifier->>'value')::numeric, 0);
    if modifier_value > 0 then
      prestige_income_rows := prestige_income_rows || jsonb_build_array(jsonb_build_array(
        (modifier->>'effect') || ' · ' || (modifier->>'source'), floor(modifier_value)
      ));
    elsif modifier_value < 0 then
      prestige_expense_rows := prestige_expense_rows || jsonb_build_array(jsonb_build_array(
        (modifier->>'effect') || ' · ' || (modifier->>'source'), floor(-modifier_value)
      ));
    end if;
  end loop;
  prestige_income_rows := prestige_income_rows
    || jsonb_build_array(jsonb_build_array('Династический брак', 0));
  prestige_expense_rows := prestige_expense_rows
    || jsonb_build_array(jsonb_build_array('Изменение налоговой ставки', 0))
    || jsonb_build_array(jsonb_build_array('Местный брак', 0))
    || jsonb_build_array(jsonb_build_array('Торговые предложения', 0))
    || jsonb_build_array(jsonb_build_array('Назначение наследника', 0))
    || jsonb_build_array(jsonb_build_array('Прочие списания', 0));

  select floor(coalesce(sum((r->>1)::numeric), 0))
    into income
  from jsonb_array_elements(treasury_income_rows) r;
  select floor(coalesce(sum((r->>1)::numeric), 0))
    into expense
  from jsonb_array_elements(treasury_expense_rows) r;
  treasury_saldo := income - expense;

  select floor(coalesce(sum((r->>1)::numeric), 0))
    into income
  from jsonb_array_elements(prestige_income_rows) r;
  select floor(coalesce(sum((r->>1)::numeric), 0))
    into expense
  from jsonb_array_elements(prestige_expense_rows) r;
  prestige_saldo := income - expense;

  return jsonb_build_object(
    'trade_gold_in', trade_gold_in,
    'trade_gold_out', trade_gold_out,
    'sponsor_garrison', sponsor_garrison,
    'upkeep', upkeep,
    'army_by_estate', army_by_estate,
    'port_upkeep', port_upkeep,
    'colony_upkeep', colony_upkeep,
    'estate_budget', estate_budget,
    'current_balances', current_balances,
    'treasury_income_rows', treasury_income_rows,
    'treasury_expense_rows', treasury_expense_rows,
    'prestige_income_rows', prestige_income_rows,
    'prestige_expense_rows', prestige_expense_rows,
    'treasury_saldo', treasury_saldo,
    'prestige_saldo', prestige_saldo,
    'current_treasury', current_treasury,
    'current_prestige', current_prestige,
    'next_treasury', current_treasury + treasury_saldo,
    'next_prestige', current_prestige + prestige_saldo
  );
end;
$function$;

revoke all on function fauxlore.state_finance_forecast_prepared(
  integer,jsonb,jsonb,jsonb,jsonb) from public, anon, authenticated;

-- Канонический вход остаётся прежним: сам считает входы и вызывает подготовленную функцию.
create or replace function fauxlore.state_finance_forecast(target_state integer)
returns jsonb
language sql stable security definer set search_path to ''
as $function$
  select fauxlore.state_finance_forecast_prepared(
    target_state,
    (select coalesce(jsonb_object_agg(f.estate, f.amount), '{}'::jsonb)
       from fauxlore.state_tax_forecast(target_state) f),
    fauxlore.state_trade_forecast_summary(target_state),
    fauxlore.military_upkeep_summary(target_state),
    coalesce(fauxlore.state_indicators(target_state)->'permanent_modifiers', '[]'::jsonb)
  )
$function$;

create or replace function public.state_finance_forecast_prepared_api(
  target_state integer,
  tax_buckets jsonb,
  trade_summary jsonb,
  military jsonb,
  permanent_modifiers jsonb
)
returns jsonb
language sql stable security definer set search_path to ''
as $function$
  select fauxlore.state_finance_forecast_prepared(
    target_state,tax_buckets,trade_summary,military,permanent_modifiers)
$function$;

revoke all on function public.state_finance_forecast_prepared_api(
  integer,jsonb,jsonb,jsonb,jsonb) from public, anon, authenticated;
grant execute on function public.state_finance_forecast_prepared_api(
  integer,jsonb,jsonb,jsonb,jsonb) to fauxlore_rpc;
