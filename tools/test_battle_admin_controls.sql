-- Проверка административного управления сражениями: доп. коэффициенты перевеса
-- сторон (0,1..2, по умолчанию 1), досрочный расчёт администратором и списание
-- людских потерь тем же механизмом, что и в конце хода. Всё в транзакции с откатом.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  f1 fauxlore.military_formations;
  f2 fauxlore.military_formations;
  target fauxlore.provinces;
  b fauxlore.military_battles;
  v_war bigint;
  v_battle bigint;
  v_admin uuid;
  v_player uuid;
  v_other integer;
  v_safe integer;
  v_prev text;
  v_before bigint;
  v_after bigint;
  v_after_second bigint;
  v_rounds integer;
  v_loss integer;
  j jsonb;
begin
  select f.* into f1 from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
  order by f.id limit 1;
  if not found then raise exception 'Нет сухопутного формирования для теста'; end if;
  select f.* into f2 from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null and f.state_id<>f1.state_id
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
  order by f.id limit 1;
  if not found then raise exception 'Нет второго государства для теста'; end if;
  select p.* into target from fauxlore.provinces p
  where p.kind='land' and p.landform='none' and p.relief='plains'
    and not exists(select 1 from fauxlore.military_formations f where f.active and f.province_id=p.id)
    and exists(
      select 1 from fauxlore.map_adjacency a
      cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->p.id::text,'[]'::jsonb)) n(value)
      join fauxlore.provinces lp on lp.id=n.value::integer and lp.kind='land'
      where a.singleton
    )
  order by p.id limit 1;
  if not found then raise exception 'Не найдена свободная равнинная провинция для теста'; end if;
  select p.id into v_other from fauxlore.provinces p
    where p.kind='land' and p.id<>target.id order by p.id limit 1;
  select n.value::integer into v_safe
    from fauxlore.map_adjacency a
    cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->target.id::text,'[]'::jsonb)) n(value)
    join fauxlore.provinces p on p.id=n.value::integer and p.kind='land'
    where a.singleton order by p.id limit 1;
  if v_safe is null then raise exception 'Нет соседней земли для проверки отступления'; end if;

  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battles set status='cancelled',resolved_at=now()
    where status in ('pending','needs_admin');
  update fauxlore.military_wars set active=false where active;
  update fauxlore.military_formations set active=false
    where active and id not in (f1.id,f2.id);
  update fauxlore.military_orders set status='cancelled',reviewed_at=now()
    where formation_id in (f1.id,f2.id) and status='pending';
  insert into fauxlore.province_values(province_id,layer,category_id)
    values(v_safe,'states',f2.state_id)
    on conflict (province_id,layer) do update set category_id=excluded.category_id;
  delete from fauxlore.military_formation_units where formation_id in (f1.id,f2.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f1.id,u.id,300 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f2.id,u.id,300 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  update fauxlore.military_formations set active=true,leader_id=null,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision
    where id in (f1.id,f2.id);
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified,active)
    values(f1.state_id,f2.state_id,'Проверка управления сражением',true,true) returning id into v_war;
  update fauxlore.military_formations set province_id=v_other where id=f2.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);

  -- Контакт создаёт ожидающий бой: f2 пришло последним, значит оно атакующий.
  update fauxlore.military_formations set province_id=target.id where id=f2.id;
  select * into b from fauxlore.military_battles
    where province_id=target.id and domain='land' and status in ('pending','needs_admin')
    order by id desc limit 1;
  if not found or b.status<>'pending' then raise exception 'Триггер не создал ожидающий бой'; end if;
  v_battle:=b.id;
  if b.attacker_state_id<>f2.state_id or b.defender_state_id<>f1.state_id then
    raise exception 'Неверные стороны боя: %/%',b.attacker_state_id,b.defender_state_id;
  end if;
  if b.attacker_power_coefficient<>1 or b.defender_power_coefficient<>1 then
    raise exception 'Коэффициенты по умолчанию должны быть равны 1: %/%',
      b.attacker_power_coefficient,b.defender_power_coefficient;
  end if;

  select auth_user_id into v_admin from fauxlore.accounts
    where role='admin' and auth_user_id is not null order by id limit 1;
  select auth_user_id into v_player from fauxlore.accounts
    where role<>'admin' and auth_user_id is not null order by id limit 1;
  if v_admin is null or v_player is null then raise exception 'Нет тестовых аккаунтов'; end if;

  -- Отчёт по умолчанию отдаёт единичные коэффициенты.
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>1
     or (j->>'defender_power_coefficient')::numeric<>1 then
    raise exception 'Отчёт не показывает коэффициенты по умолчанию: %',j;
  end if;

  -- Игроку административные действия недоступны.
  perform set_config('request.jwt.claim.sub',v_player::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_player,'role','authenticated')::text,true);
  begin
    perform public.military_battle_admin_api('set_coefficients',v_battle,
      '{"attacker_power_coefficient":2}'::jsonb);
    raise exception 'Игроку удалось изменить коэффициент перевеса';
  exception when sqlstate '42501' then null;
  end;
  begin
    perform public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
    raise exception 'Игроку удалось досрочно рассчитать сражение';
  exception when sqlstate '42501' then null;
  end;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'pending' or b.attacker_power_coefficient<>1 then
    raise exception 'Действия игрока изменили сражение';
  end if;

  -- Администратор задаёт коэффициент каждой стороне.
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":2,"defender_power_coefficient":0.5}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>2
     or (j->>'defender_power_coefficient')::numeric<>0.5 then
    raise exception 'Администратор не установил коэффициенты: %',j;
  end if;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.attacker_power_coefficient<>2 or b.defender_power_coefficient<>0.5 then
    raise exception 'Коэффициенты не сохранились в бою: %/%',
      b.attacker_power_coefficient,b.defender_power_coefficient;
  end if;
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>2
     or (j->>'defender_power_coefficient')::numeric<>0.5 then
    raise exception 'Отчёт не отдаёт установленные коэффициенты: %',j;
  end if;

  -- Пустое/нулевое значение означает коэффициент 1; отсутствующее поле сохраняет прежнее.
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":null}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>1
     or (j->>'defender_power_coefficient')::numeric<>0.5 then
    raise exception 'Сброс коэффициента в 1 сработал неверно: %',j;
  end if;
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":"","defender_power_coefficient":" "}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>1
     or (j->>'defender_power_coefficient')::numeric<>1 then
    raise exception 'Пустое поле должно считаться коэффициентом 1: %',j;
  end if;
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":"0.1","defender_power_coefficient":"2"}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>0.1
     or (j->>'defender_power_coefficient')::numeric<>2 then
    raise exception 'Границы 0,1 и 2 должны приниматься: %',j;
  end if;

  -- Значения вне диапазона и нечисловые значения отклоняются без изменения боя.
  foreach j in array array[
    '{"attacker_power_coefficient":0.09}'::jsonb,
    '{"defender_power_coefficient":2.01}'::jsonb,
    '{"attacker_power_coefficient":"abc"}'::jsonb,
    '{"defender_power_coefficient":true}'::jsonb
  ] loop
    begin
      perform public.military_battle_admin_api('set_coefficients',v_battle,j);
      raise exception 'Недопустимый коэффициент принят: %',j;
    exception when sqlstate '22023' then null;
    end;
  end loop;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.attacker_power_coefficient<>0.1 or b.defender_power_coefficient<>2 then
    raise exception 'Отклонённые значения изменили коэффициенты: %/%',
      b.attacker_power_coefficient,b.defender_power_coefficient;
  end if;

  -- Равный бой 300/300 без случайного шага: по умолчанию побеждает защитник,
  -- а дополнительный коэффициент атакующего 2 меняет исход.
  update fauxlore.military_battle_parameters set dice_pip_step=0,
    death_chance_win=0,death_chance_lose=0,death_chance_destroyed=0,death_chance_heavy_penalty=0
    where singleton;
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":2,"defender_power_coefficient":1}'::jsonb);
  if (j->>'attacker_power_coefficient')::numeric<>2 then
    raise exception 'Не удалось задать коэффициенты перед расчётом: %',j;
  end if;
  select coalesce(sum(population),0) into v_before from fauxlore.provinces;
  j:=public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
  if coalesce((j->>'ok')::boolean,false) is not true or j->>'status'<>'resolved' then
    raise exception 'Администратор не завершил расчёт сражения: %',j;
  end if;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'resolved' then raise exception 'Сражение не стало завершённым'; end if;
  if not b.population_loss_applied then
    raise exception 'Досрочный расчёт не применил людские потери к населению';
  end if;
  if b.resolved_year is null or b.resolved_turn is null then
    raise exception 'Досрочный расчёт не сохранил год/ход расчёта';
  end if;
  if b.winner_state_id<>f2.state_id then
    raise exception 'С коэффициентом атакующего 2 должен победить атакующий, победитель: %',
      b.winner_state_id;
  end if;
  select count(*) into v_rounds from fauxlore.military_battle_rounds where battle_id=v_battle;
  if v_rounds<1 then raise exception 'Досрочный расчёт не записал раунды'; end if;
  select coalesce(sum((p.losses->>'people_lost')::integer),0) into v_loss
    from fauxlore.military_battle_participants p where p.battle_id=v_battle;
  select coalesce(sum(population),0) into v_after from fauxlore.provinces;
  if v_before-v_after<>v_loss then
    raise exception 'Досрочный расчёт списал население на %, а людские потери %',v_before-v_after,v_loss;
  end if;

  -- Завершённый бой нельзя повторно рассчитать или менять его коэффициенты.
  begin
    perform public.military_battle_admin_api('set_coefficients',v_battle,
      '{"attacker_power_coefficient":1.5}'::jsonb);
    raise exception 'Удалось изменить коэффициент завершённого боя';
  exception when sqlstate '55000' then null;
  end;
  begin
    perform public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
    raise exception 'Удалось повторно рассчитать завершённый бой';
  exception when sqlstate '55000' then null;
  end;
  if (select attacker_power_coefficient from fauxlore.military_battles where id=v_battle)<>2 then
    raise exception 'Отклонённое изменение затронуло коэффициент завершённого боя';
  end if;

  -- Закрытие хода не списывает население за уже учтённый досрочный бой второй раз.
  perform fauxlore.resolve_military_encounters(
    (select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select coalesce(sum(population),0) into v_after_second from fauxlore.provinces;
  if v_after_second<>v_after then
    raise exception 'Закрытие хода списало население за досрочно рассчитанный бой ещё раз: % -> %',
      v_after,v_after_second;
  end if;

  if has_function_privilege('anon','public.military_battle_admin_api(text,bigint,jsonb)','execute') then
    raise exception 'Административный API сражений доступен анониму';
  end if;
  if not has_function_privilege('authenticated','public.military_battle_admin_api(text,bigint,jsonb)','execute') then
    raise exception 'Административный API сражений недоступен авторизованному пользователю';
  end if;
  raise notice 'Battle admin controls checks passed';
end $check$;

rollback;
