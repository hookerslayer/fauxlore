-- Проверка автоматического подтверждения приказов сухопутной армии.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_military_order_auto_approval.sql
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  chosen record;
  route_ids integer[];
  destination_x double precision;
  destination_y double precision;
  start_x double precision;
  start_y double precision;
  payload jsonb;
  preview jsonb;
  result jsonb;
  actual_province integer;
  actual_status text;
  actual_reviewed_by bigint;
  war_id bigint;
  foreign_state integer;
  saved_site fauxlore.garrison_sites;
  saved_owner integer;
  foreign_formation record;
  pending_formation record;
  pending_id bigint;
  moved_province integer;
begin
  -- Для выбора маршрута теста убираем возможные войны; условие войны
  -- отдельно проверяется ниже вставкой активной войны.
  update fauxlore.military_wars set active=false where active;

  select f.id formation_id,f.state_id,f.province_id start_id,
    n.value::integer dest_id,acct.auth_user_id,acct.id account_id,
    array[f.province_id,n.value::integer] route_ids
  into chosen
  from fauxlore.military_formations f
  join fauxlore.map_adjacency a on a.singleton
  cross join lateral jsonb_array_elements_text(
    coalesce(a.neighbors->f.province_id::text,'[]'::jsonb)
  ) n
  join fauxlore.provinces p on p.id=n.value::integer and p.kind='land'
  join fauxlore.account_states ast on ast.state_id=f.state_id and ast.layer='states'
  join fauxlore.accounts acct on acct.id=ast.account_id and acct.auth_user_id is not null
  where f.active and f.domain='land' and f.state_id is not null
    and fauxlore.military_order_auto_approvable(f.state_id,array[f.province_id,n.value::integer])
  order by f.id,n.value::integer limit 1;
  if not found then
    raise exception 'Не найден безопасный сухопутный маршрут для проверки автоподтверждения';
  end if;
  route_ids:=chosen.route_ids;

  select (center->>0)::double precision,(center->>1)::double precision
  into destination_x,destination_y
  from fauxlore.provinces where id=chosen.dest_id;
  select (center->>0)::double precision,(center->>1)::double precision
  into start_x,start_y
  from fauxlore.provinces where id=chosen.start_id;
  select id into foreign_state from fauxlore.map_categories
  where layer='states' and id<>chosen.state_id order by id limit 1;
  if foreign_state is null then raise exception 'Не найдено чужое государство для проверки'; end if;

  if not fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Базовый безопасный маршрут не считается автоматически подтверждаемым';
  end if;

  -- Активная война с любым государством блокирует автоподтверждение.
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified)
  values(chosen.state_id,foreign_state,'Проверка автоподтверждения',true) returning id into war_id;
  if fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Активная война не блокирует автоподтверждение';
  end if;
  delete from fauxlore.military_wars where id=war_id;

  -- Чужой форт или крепость на маршруте блокирует автоподтверждение.
  select * into saved_site from fauxlore.garrison_sites where province_id=chosen.dest_id;
  insert into fauxlore.garrison_sites(province_id,state_id,fort_level,wall_level,free_fort,free_wall,sponsor_estate)
  values(chosen.dest_id,foreign_state,1,0,false,false,'Корона')
  on conflict(province_id) do update set state_id=excluded.state_id,fort_level=excluded.fort_level;
  if fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Чужой форт не блокирует автоподтверждение';
  end if;
  if saved_site.province_id is null then
    delete from fauxlore.garrison_sites where province_id=chosen.dest_id;
  else
    update fauxlore.garrison_sites set state_id=saved_site.state_id,fort_level=saved_site.fort_level,
      wall_level=saved_site.wall_level,free_fort=saved_site.free_fort,free_wall=saved_site.free_wall,
      sponsor_estate=saved_site.sponsor_estate where province_id=chosen.dest_id;
  end if;

  -- Чужая армия в той же провинции блокирует автоподтверждение.
  select f.id,f.state_id,f.province_id,f.position_x,f.position_y into foreign_formation
  from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is distinct from chosen.state_id
    and f.id<>chosen.formation_id order by f.id limit 1;
  if foreign_formation.id is null then
    raise exception 'Не найдена чужая сухопутная армия для проверки';
  end if;
  update fauxlore.military_formations set province_id=chosen.dest_id where id=foreign_formation.id;
  if fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Чужая армия не блокирует автоподтверждение';
  end if;
  update fauxlore.military_formations set province_id=foreign_formation.province_id,
    position_x=foreign_formation.position_x,position_y=foreign_formation.position_y
  where id=foreign_formation.id;

  -- Приказ чужой армии, чей маршрут пересекает наш маршрут, блокирует автоподтверждение.
  select f.id,f.state_id into pending_formation
  from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null
    and f.state_id<>chosen.state_id
    and not exists(select 1 from fauxlore.military_orders o where o.formation_id=f.id and o.status='pending')
  order by f.id limit 1;
  if pending_formation.id is null then
    raise exception 'Не найдено формирование для проверки чужого приказа';
  end if;
  insert into fauxlore.military_orders(formation_id,state_id,route,destination_x,destination_y,
    travel_cost,issued_by)
  values(pending_formation.id,pending_formation.state_id,array[chosen.dest_id],0,0,0,chosen.account_id)
  returning id into pending_id;
  if fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Чужой приказ о передвижении не блокирует автоподтверждение';
  end if;
  delete from fauxlore.military_orders where id=pending_id;

  -- Чужая принадлежность провинции маршрута блокирует автоподтверждение.
  select category_id into saved_owner from fauxlore.province_values
  where province_id=chosen.dest_id and layer='states';
  if saved_owner is null then
    insert into fauxlore.province_values(province_id,layer,category_id)
    values(chosen.dest_id,'states',foreign_state);
  else
    update fauxlore.province_values set category_id=foreign_state
    where province_id=chosen.dest_id and layer='states';
  end if;
  if fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'Чужая провинция не блокирует автоподтверждение';
  end if;
  if saved_owner is null then
    delete from fauxlore.province_values where province_id=chosen.dest_id and layer='states';
  else
    update fauxlore.province_values set category_id=saved_owner
    where province_id=chosen.dest_id and layer='states';
  end if;

  if not fauxlore.military_order_auto_approvable(chosen.state_id,route_ids) then
    raise exception 'После снятия препятствий маршрут снова не считается безопасным';
  end if;

  -- Полный путь API: preview сообщает об автоматическом подтверждении,
  -- submit сразу исполняет приказ и помечает его approved.
  perform set_config('request.jwt.claim.sub',chosen.auth_user_id::text,true);
  payload:=jsonb_build_object('route',to_jsonb(route_ids),'x',destination_x,'y',destination_y);
  preview:=fauxlore.military_order_api('preview',chosen.formation_id,payload);
  if preview->>'auto_approve' is distinct from 'true' then
    raise exception 'Preview не сообщает об автоподтверждении: %',preview;
  end if;
  result:=fauxlore.military_order_api('submit',chosen.formation_id,payload);
  if result->>'status'<>'approved' or result->>'auto_approved' is distinct from 'true' then
    raise exception 'Приказ не подтверждён автоматически: %',result;
  end if;
  select province_id into actual_province from fauxlore.military_formations where id=chosen.formation_id;
  if actual_province<>chosen.dest_id then
    raise exception 'Формирование не перемещено сразу: % вместо %',actual_province,chosen.dest_id;
  end if;
  select status,reviewed_by into actual_status,actual_reviewed_by
  from fauxlore.military_orders where id=(result->>'id')::bigint;
  if actual_status<>'approved' or actual_reviewed_by<>chosen.account_id then
    raise exception 'Заказ не помечен подтверждённым: status %, reviewed_by %',actual_status,actual_reviewed_by;
  end if;

  -- Война снимает автоподтверждение: приказ остаётся pending и армия не двигается.
  delete from fauxlore.military_orders where id=(result->>'id')::bigint;
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified)
  values(chosen.state_id,foreign_state,'Проверка ручного подтверждения',true) returning id into war_id;
  payload:=jsonb_build_object('route',to_jsonb(array[chosen.dest_id,chosen.start_id]),'x',start_x,'y',start_y);
  result:=fauxlore.military_order_api('submit',chosen.formation_id,payload);
  if result->>'status'<>'pending' or result->>'auto_approved' is distinct from 'false' then
    raise exception 'При войне приказ должен остаться pending: %',result;
  end if;
  select province_id into moved_province from fauxlore.military_formations where id=chosen.formation_id;
  if moved_province<>chosen.dest_id then
    raise exception 'При войне армия переместилась без решения администратора';
  end if;

  raise notice 'Military order auto-approval checks passed';
end $check$;

rollback;
