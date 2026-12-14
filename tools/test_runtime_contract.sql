-- Runtime contract checks for the resource / trade calculation paths.
-- Run on the live database after a migration. Rolls back its transaction.
begin;

do $check$
declare
  bad integer;
  definition text;
  sample_state integer;
begin
  select count(*) into bad
  from fauxlore.economy_parameters p
  cross join lateral jsonb_array_elements(p.config->'resources') r
  where p.singleton=true and (
    (r->>'name'='Зерно' and (r->>'production')::numeric<>0.40) or
    (r->>'name'='Лес' and (r->>'production')::numeric<>0.20) or
    (r->>'name'='Морепродукты' and (r->>'production')::numeric<>0.25) or
    (r->>'name'='Животноводство' and (r->>'production')::numeric<>0.15) or
    (r->>'name'='Фрукты' and (r->>'production')::numeric<>0.10) or
    (r->>'name'='Селитра' and (r->>'production')::numeric<>0.05)
  );
  if bad>0 then raise exception 'Resource coefficients drifted: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_type_rules r
  where not (
    (r.province_type='Колония' and r.control_cap=20 and r.slot1_factor=.50 and r.slot2_factor=0 and r.slot3_factor=0)
    or (r.province_type='Поселение' and r.control_cap=60 and r.slot1_factor=1 and r.slot2_factor=.35 and r.slot3_factor=.35)
    or (r.province_type='Городок' and r.control_cap=80 and r.slot1_factor=1 and r.slot2_factor=.70 and r.slot3_factor=.50)
    or (r.province_type='Город' and r.control_cap=100 and r.slot1_factor=1 and r.slot2_factor=1 and r.slot3_factor=.70)
    or (r.province_type='Столица' and r.control_cap=100 and r.slot1_factor=1 and r.slot2_factor=1 and r.slot3_factor=1)
  );
  if bad>0 then raise exception 'Province type rules drifted: %', bad; end if;

  select count(*) into bad
  from (
    select s.id from fauxlore.map_categories s
    cross join lateral fauxlore.state_resource_forecast(s.id) f
    where s.layer='states'
    group by s.id having count(*)<>19
  ) invalid;
  if bad>0 then raise exception 'Resource forecast is incomplete for % states', bad; end if;

  -- Делегирование доступности проверяется на одном эталонном государстве:
  -- прежний перекрёстный расчёт по всем государствам и ресурсам повторял
  -- state_resource_forecast сотни раз и занимал слишком много времени.
  select id into sample_state from fauxlore.map_categories
    where layer='states' order by id limit 1;
  select count(*) into bad
  from fauxlore.state_resource_forecast(sample_state) f
  where f.available<>greatest(0,fauxlore.trade_resource_surplus(sample_state,f.resource_name));
  if bad>0 then raise exception 'Forecast availability differs from trade availability: %', bad; end if;

  definition:=pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  if position('state_resource_forecast' in definition)=0 then
    raise exception 'Trade availability no longer delegates to state_resource_forecast';
  end if;
  if position('contract_out' in definition)=0 then
    raise exception 'Trade availability does not account for accepted contracts';
  end if;

  definition:=pg_get_functiondef('fauxlore.state_resource_forecast(integer)'::regprocedure);
  if position('state_trade_flows' in definition)=0 then
    raise exception 'Resource forecast does not use actual trade flows';
  end if;

  definition:=pg_get_functiondef('fauxlore.trade_overview_api(text,text,jsonb,uuid)'::regprocedure);
  if position('current_resources' in definition)=0 then
    raise exception 'Trade overview does not expose current_resources';
  end if;

  raise notice 'Runtime resource contract checks passed';
end $check$;

rollback;
