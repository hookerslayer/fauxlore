-- Guardrails for the single-source contract.
begin;
do $check$
declare bad integer; def text;
begin
  def:=pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  if position('state_resource_forecast' in def)=0 then
    raise exception 'trade_resource_surplus no longer delegates to state_resource_forecast';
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

  raise notice 'Single-source resource contract passed';
end $check$;
rollback;
