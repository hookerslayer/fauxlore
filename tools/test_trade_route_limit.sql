-- Лимит торгового маршрута должен учитывать постоянные модификаторы, включая
-- модификаторы профицита/дефицита ресурсов (например, Соли), и отдаваться API.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_trade_route_limit.sql
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  salt_state integer;
  salt_owner_account bigint;
  salt_owner_uid uuid;
  expected_land integer;
  expected_sea integer;
  bad integer;
  get_result jsonb;
  state_row jsonb;
  origin_id integer;
  destination_id integer;
  destination_state integer;
  sea_id integer;
  ids integer[];
  got_error text;
  result jsonb;
  i integer;
begin
  -- 1. Помощник лимита — единый источник формулы для земли и моря.
  select count(*) into bad
  from fauxlore.map_categories s
  where s.layer='states'
    and (
      fauxlore.state_trade_route_limit(s.id,false) <>
        10+floor(fauxlore.state_permanent_modifier_total(s.id,array['land_trade_range'],null,null))::integer
      or fauxlore.state_trade_route_limit(s.id,true) <>
        10+floor(fauxlore.state_permanent_modifier_total(s.id,array['sea_trade_range'],null,null))::integer
    );
  if bad>0 then raise exception 'Лимит маршрута расходится с суммой постоянных модификаторов у % государств', bad; end if;

  -- 2. Государство с профицитом Соли: положительные строки both для земли и моря
  --    должны попадать в постоянные модификаторы и увеличивать лимит маршрута.
  select s.id into salt_state
  from fauxlore.map_categories s
  where s.layer='states'
    and exists(select 1 from jsonb_array_elements(fauxlore.state_resource_modifier_rows(s.id)) m
      where m->>'source_kind'='resource' and m->>'source'='Соль'
        and m->>'key'='land_trade_range' and (m->>'value')::numeric>0)
    and exists(select 1 from jsonb_array_elements(fauxlore.state_resource_modifier_rows(s.id)) m
      where m->>'source_kind'='resource' and m->>'source'='Соль'
        and m->>'key'='sea_trade_range' and (m->>'value')::numeric>0)
    and fauxlore.state_trade_route_limit(s.id,false) between 3 and 19
    and fauxlore.state_trade_route_limit(s.id,true) between 3 and 19
  order by s.id limit 1;
  if salt_state is null then raise exception 'Не найдено государство с положительными модификаторами Соли к лимиту маршрута'; end if;

  if not exists(select 1 from jsonb_array_elements(fauxlore.state_permanent_modifiers(salt_state)) m
    where m->>'source_kind'='resource' and m->>'source'='Соль'
      and m->>'key'='land_trade_range' and (m->>'value')::numeric>0)
    or not exists(select 1 from jsonb_array_elements(fauxlore.state_permanent_modifiers(salt_state)) m
    where m->>'source_kind'='resource' and m->>'source'='Соль'
      and m->>'key'='sea_trade_range' and (m->>'value')::numeric>0)
  then
    raise exception 'Модификаторы Соли к лимиту маршрута не дошли до постоянных модификаторов государства %', salt_state;
  end if;

  expected_land:=fauxlore.state_trade_route_limit(salt_state,false);
  expected_sea:=fauxlore.state_trade_route_limit(salt_state,true);
  if expected_land<=10 and expected_sea<=10 then
    raise exception 'Лимит маршрута государства % не увеличился от Соли: земля %, море %', salt_state, expected_land, expected_sea;
  end if;

  -- 3. GET my/trade-agreements отдаёт интерфейсу оба серверных лимита.
  select ast.account_id,a.auth_user_id into salt_owner_account,salt_owner_uid
  from fauxlore.account_states ast join fauxlore.accounts a on a.id=ast.account_id
  where ast.layer='states' and ast.state_id=salt_state and a.auth_user_id is not null
  order by ast.account_id limit 1;
  if salt_owner_uid is null then
    raise exception 'У государства % нет владельца с привязанным аккаунтом', salt_state;
  end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',salt_owner_uid)::text,true);

  get_result:=fauxlore.trade_api('my/trade-agreements','GET','{}'::jsonb,null);
  select e into state_row
  from jsonb_array_elements(coalesce(get_result->'states','[]'::jsonb)) e
  where (e->>'id')::integer=salt_state;
  if state_row is null then raise exception 'GET my/trade-agreements не вернул государство %', salt_state; end if;
  if coalesce((state_row->>'land_trade_limit')::integer,-1)<>expected_land
    or coalesce((state_row->>'sea_trade_limit')::integer,-1)<>expected_sea then
    raise exception 'GET my/trade-agreements вернул лимиты %/%, ожидалось %/%',
      state_row->>'land_trade_limit',state_row->>'sea_trade_limit',expected_land,expected_sea;
  end if;

  -- 4. Живой trade_api: маршрут длиннее лимита отклоняется, ровно по лимиту — нет.
  select p.id into origin_id
  from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
  where v.category_id=salt_state and p.kind='land' and (p.has_capital_marker or p.has_city_marker)
  order by p.id limit 1;
  if origin_id is null then raise exception 'У государства % нет города для маршрута', salt_state; end if;

  select p.id,v.category_id into destination_id,destination_state
  from fauxlore.provinces p join fauxlore.province_values v on v.province_id=p.id and v.layer='states'
  where p.kind='land' and (p.has_capital_marker or p.has_city_marker)
    and v.category_id<>salt_state
    and not exists(select 1 from fauxlore.account_states ast
      where ast.account_id=salt_owner_account and ast.layer='states' and ast.state_id=v.category_id)
  order by p.id limit 1;
  if destination_id is null then raise exception 'Не найден город другого государства для проверки маршрута'; end if;

  select p.id into sea_id from fauxlore.provinces p where p.kind='sea' order by p.id limit 1;
  if sea_id is null then raise exception 'На карте нет морской провинции'; end if;

  -- Сухопутный маршрут ровно на лимите не должен упираться в дистанцию.
  ids:=array[origin_id];
  for i in 1..expected_land-2 loop ids:=ids||(900000+i); end loop;
  ids:=ids||destination_id;
  got_error:=null;
  begin
    result:=fauxlore.trade_api('my/trade-agreements/preview-route','POST',jsonb_build_object(
      'from_state_id',salt_state,'to_state_id',destination_state,
      'from_city_province_id',origin_id,'to_city_province_id',destination_id,
      'route_province_ids',to_jsonb(ids),'from_goods','[]'::jsonb,'to_goods','[]'::jsonb,
      'from_gold',1,'to_gold',0),gen_random_uuid());
  exception when others then got_error:=sqlerrm; end;
  if got_error like 'Превышена торговая дистанция%' then
    raise exception 'Сухопутный маршрут длиной % (лимит %) отклонён по дистанции: %', expected_land, expected_land, got_error;
  end if;
  if got_error is null then raise exception 'Ожидалась ошибка проверки провинций, а не успешный предпросмотр'; end if;

  ids:=ids||(901000);
  got_error:=null;
  begin
    result:=fauxlore.trade_api('my/trade-agreements/preview-route','POST',jsonb_build_object(
      'from_state_id',salt_state,'to_state_id',destination_state,
      'from_city_province_id',origin_id,'to_city_province_id',destination_id,
      'route_province_ids',to_jsonb(ids),'from_goods','[]'::jsonb,'to_goods','[]'::jsonb,
      'from_gold',1,'to_gold',0),gen_random_uuid());
  exception when others then got_error:=sqlerrm; end;
  if got_error is distinct from 'Превышена торговая дистанция государства ('||expected_land||' пров.)' then
    raise exception 'Сухопутный маршрут длиной % (лимит %) дал ошибку: %', expected_land+1, expected_land, coalesce(got_error,'<успех>');
  end if;

  -- Маршрут с морем использует морской лимит государства.
  ids:=array[origin_id,sea_id];
  for i in 1..expected_sea-3 loop ids:=ids||(910000+i); end loop;
  ids:=ids||destination_id;
  got_error:=null;
  begin
    result:=fauxlore.trade_api('my/trade-agreements/preview-route','POST',jsonb_build_object(
      'from_state_id',salt_state,'to_state_id',destination_state,
      'from_city_province_id',origin_id,'to_city_province_id',destination_id,
      'route_province_ids',to_jsonb(ids),'from_goods','[]'::jsonb,'to_goods','[]'::jsonb,
      'from_gold',1,'to_gold',0),gen_random_uuid());
  exception when others then got_error:=sqlerrm; end;
  if got_error like 'Превышена торговая дистанция%' then
    raise exception 'Морской маршрут длиной % (лимит %) отклонён по дистанции: %', expected_sea, expected_sea, got_error;
  end if;

  ids:=ids||(911000);
  got_error:=null;
  begin
    result:=fauxlore.trade_api('my/trade-agreements/preview-route','POST',jsonb_build_object(
      'from_state_id',salt_state,'to_state_id',destination_state,
      'from_city_province_id',origin_id,'to_city_province_id',destination_id,
      'route_province_ids',to_jsonb(ids),'from_goods','[]'::jsonb,'to_goods','[]'::jsonb,
      'from_gold',1,'to_gold',0),gen_random_uuid());
  exception when others then got_error:=sqlerrm; end;
  if got_error is distinct from 'Превышена торговая дистанция государства ('||expected_sea||' пров.)' then
    raise exception 'Морской маршрут длиной % (лимит %) дал ошибку: %', expected_sea+1, expected_sea, coalesce(got_error,'<успех>');
  end if;

  raise notice 'Trade route limit checks passed (state %, land %, sea %)', salt_state, expected_land, expected_sea;
end $check$;

rollback;
