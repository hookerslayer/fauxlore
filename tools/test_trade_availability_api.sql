-- Доступные для торгового договора ресурсы должны совпадать с единым
-- прогнозом ресурсов и считаться одним вызовом state_resource_forecast.
-- Раньше API вызывал trade_resource_surplus для каждого ресурса отдельно,
-- не успевал ответить до таймаута, и форма показывала «Доступно: 0».
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_trade_availability_api.sql
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  target_state integer;
  target_uid uuid;
  definition text;
  api_result jsonb;
  bad integer;
  missing integer;
begin
  definition:=pg_get_functiondef('fauxlore.trade_availability_api(text,text,jsonb,uuid)'::regprocedure);
  if position('state_resource_forecast' in definition)=0 then
    raise exception 'trade_availability_api не использует единый state_resource_forecast';
  end if;
  if position('trade_resource_surplus' in definition)>0 then
    raise exception 'trade_availability_api снова вызывает trade_resource_surplus на каждый ресурс';
  end if;
  if position('materialized' in lower(definition))=0 then
    raise exception 'trade_availability_api не фиксирует один расчёт state_resource_forecast';
  end if;

  select sp.state_id,a.auth_user_id into target_state,target_uid
  from fauxlore.state_profiles sp
  join fauxlore.account_states ast on ast.state_id=sp.state_id and ast.layer='states'
  join fauxlore.accounts a on a.id=ast.account_id
  where a.auth_user_id is not null
  order by
    (exists(select 1 from fauxlore.state_resource_trade_policies p
      where p.state_id=sp.state_id and p.keep_percent between 1 and 99)) desc,
    sp.state_id
  limit 1;
  if target_state is null then
    raise exception 'Нет государства с владельцем для проверки trade_availability_api';
  end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',target_uid)::text,true);

  api_result:=fauxlore.trade_availability_api('my/trade-availability/'||target_state,'GET','{}'::jsonb,null);
  if (api_result->>'state_id')::integer<>target_state then
    raise exception 'trade_availability_api вернул чужое государство % вместо %',api_result->>'state_id',target_state;
  end if;

  with expected as (
    select r->>'name' name,greatest(0,coalesce(f.available,0)) available
    from fauxlore.economy_parameters ep
    cross join lateral jsonb_array_elements(ep.config->'resources') r
    left join fauxlore.state_resource_forecast(target_state) f on f.resource_name=r->>'name'
    where ep.singleton and coalesce((r->>'showInProduction')::boolean,true)
  ), got as (
    select e->>'name' name,(e->>'available')::numeric available
    from jsonb_array_elements(coalesce(api_result->'resources','[]'::jsonb)) e
  )
  select count(*) filter (
      where e.name is null or g.name is null or e.available<>g.available
    ),
    count(*) filter (where g.name is null)
  into bad,missing
  from expected e full join got g on g.name=e.name;
  if bad>0 then
    raise exception 'Доступные ресурсы trade_availability_api разошлись с state_resource_forecast: %, нет ресурсов: %',bad,missing;
  end if;

  if not exists(select 1 from jsonb_array_elements(api_result->'resources') e where (e->>'available')::numeric>0) then
    raise exception 'trade_availability_api не вернул ни одного положительного остатка для государства %',target_state;
  end if;

  raise notice 'Trade availability API contract passed for state %',target_state;
end $check$;

rollback;
