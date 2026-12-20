-- Guardrails for the single-source contract.
begin;
do $check$
declare bad integer; def text;
begin
  def:=pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  if position('state_resource_forecast' in def)=0 then
    raise exception 'trade_resource_surplus no longer delegates to state_resource_forecast';
  end if;

  def:=pg_get_functiondef('fauxlore.trade_settlement_surplus(integer,text)'::regprocedure);
  if position('state_resource_forecast' in def)=0 then
    raise exception 'trade_settlement_surplus no longer delegates to state_resource_forecast';
  end if;

  def:=pg_get_functiondef('fauxlore.settle_trade_contracts_after_budget()'::regprocedure);
  if position('trade_settlement_surplus' in def)=0 or position('trade_resource_surplus(' in def)>0 then
    raise exception 'Contract settlement must use the gross settlement surplus, not the post-contract availability';
  end if;

  def:=pg_get_functiondef('fauxlore.state_trade_forecast(integer)'::regprocedure);
  if position('sf.contract_import' in def)=0 or position('sf.contract_export' in def)=0
      or position('trade_agreements' in def)>0 then
    raise exception 'Trade forecast must read planned contract flows from state_resource_forecast';
  end if;

  def:=pg_get_functiondef('fauxlore.state_resource_forecast(integer)'::regprocedure);
  if position('scheduled_in' in def)=0 or position('settlement_surplus' in def)=0 then
    raise exception 'Resource forecast lost planned contract imports or settlement surplus';
  end if;

  select count(*) into bad
  from (select id from fauxlore.map_categories where layer='states' order by id limit 1) s
  cross join lateral fauxlore.state_resource_forecast(s.id) f
  where f.available<>greatest(0,fauxlore.trade_resource_surplus(s.id,f.resource_name));
  if bad>0 then raise exception 'Forecast and availability diverged: %',bad; end if;

  select count(*) into bad
  from information_schema.columns
  where table_schema='fauxlore' and table_name='state_resource_trade_policies';
  if bad=0 then raise exception 'Trade share policy table is missing'; end if;

  def:=pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  if position('state_resource_trade_policies' in def)=0 then
    raise exception 'Zone settlement ignores keep_percent';
  end if;

  def:=pg_get_functiondef('fauxlore.report_food_security_after_turn()'::regprocedure);
  if position('trade_state_resource_turns' in def)=0 or position('province_slot_output' in def)>0 then
    raise exception 'Food report still recomputes production';
  end if;

  def:=pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  if position('state_resource_forecast' in def)=0 or position('province_slot_output' in def)>0 then
    raise exception 'Trade value turn still recomputes production';
  end if;

  def:=pg_get_functiondef('fauxlore.state_tax_forecast_api(text,text,jsonb,uuid)'::regprocedure);
  if position('state_tax_forecast' in def)=0 or position('buckets' in def)=0 or position('total' in def)=0 then
    raise exception 'Tax forecast API does not return ready SQL buckets/total';
  end if;

  def:=pg_get_functiondef('fauxlore.estate_tax_rates_api(text,text,jsonb,uuid)'::regprocedure);
  if position('permanent_prestige_action_cost' in def)=0
      or position('rate_change_cost' in def)=0 or position('status_change_cost' in def)=0 then
    raise exception 'Estate tax rates API does not return SQL prestige costs';
  end if;

  raise notice 'Single-source resource contract passed';
end $check$;
rollback;
