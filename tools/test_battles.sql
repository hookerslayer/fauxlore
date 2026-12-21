-- Проверка серверного ядра автоматических сражений.
-- Выполняется в транзакции с откатом; live-данные после теста не меняются.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  f1 fauxlore.military_formations;
  f2 fauxlore.military_formations;
  target fauxlore.provinces;
  b fauxlore.military_battles;
  prm fauxlore.military_battle_parameters;
  v_war bigint;
  v_battle bigint;
  v_rounds integer;
  v_winner integer;
  v_admin uuid;
  v_leader bigint;
  v_other integer;
  v_safe integer;
  v_before bigint;
  v_after bigint;
  v_people bigint;
  v_notif_account integer;
  v_int1 integer;
  v_int2 integer;
  j jsonb;
  r record;
  v_prev text;
  v_roll1 smallint;
  v_roll2 smallint;
  v_cal_year integer;
  v_cal_turn integer;
begin
  -- 1. Профили, взаимодействия, артиллерия и территория.
  select count(*) into v_int1
  from fauxlore.military_unit_combat_profiles cp
  join fauxlore.military_unit_catalog u on u.id=cp.unit_id
  where u.name in ('Копейщик','Пикинёр') and cp.anti_cavalry_bonus=0.10;
  if v_int1<>2 then raise exception 'У пикинёров/копейщиков нет антикавалерийского бонуса'; end if;
  if (select multiplier from fauxlore.military_unit_matchups
      where attacker_archetype='cavalry' and defender_archetype='melee_infantry')<>0.75 then
    raise exception 'Кавалерия не штрафуется против строя';
  end if;
  if (select multiplier from fauxlore.military_unit_matchups
      where attacker_archetype='missile_infantry' and defender_archetype='melee_infantry')<>1.20 then
    raise exception 'Стрелки не сильнее против плотной пехоты';
  end if;
  select count(*) into v_int1 from fauxlore.military_unit_combat_profiles cp
    join fauxlore.military_unit_catalog u on u.id=cp.unit_id
    where u.name in ('Кулеврина','Лафетное орудие','Бомбарда') and cp.power>0
      and cp.archetype='field_artillery';
  if v_int1<>3 then raise exception 'Полевая артиллерия не имеет полевого вклада'; end if;
  select count(*) into v_int1 from fauxlore.military_unit_combat_profiles cp
    join fauxlore.military_unit_catalog u on u.id=cp.unit_id
    where u.name in ('Требушет','Таран','Осадная башня') and cp.power=0 and cp.archetype='siege_train';
  if v_int1<>3 then raise exception 'Осадные машины ошибочно участвуют в полевом вкладе'; end if;
  if (fauxlore.military_battle_local_terrain_multiplier('forest','plains','cavalry')<>0.75) then
    raise exception 'Лес не штрафует кавалерию на 25%%';
  end if;
  if (fauxlore.military_battle_local_terrain_multiplier('marsh','plains','field_artillery')<>0.70) then
    raise exception 'Болото не штрафует артиллерию на 30%%';
  end if;

  -- 2. Параметры и кубик по умолчанию.
  select * into prm from fauxlore.military_battle_parameters where singleton;
  if prm.max_rounds<>12 or prm.dice_pip_step<>0.02 or prm.death_chance_win<>0.005
     or prm.death_chance_lose<>0.02 or prm.death_chance_destroyed<>0.20 then
    raise exception 'Базовые параметры сражения не совпадают с ожидаемыми: %',row_to_json(prm);
  end if;
  if fauxlore.military_battle_round_luck(1::smallint)<>0.95
     or fauxlore.military_battle_round_luck(6::smallint)<>1.05
     or fauxlore.military_battle_round_luck(4::smallint)<>1.01 then
    raise exception 'Множитель d6 рассчитан неверно';
  end if;
  if (select avg(fauxlore.military_battle_round_luck(d::smallint)) from generate_series(1,6) d)<>1.0 then
    raise exception 'Среднее множителя d6 не равно 1';
  end if;
  v_roll1:=fauxlore.military_battle_roll_d6(987654,3,'attacker');
  v_roll2:=fauxlore.military_battle_roll_d6(987654,3,'attacker');
  if v_roll1<>v_roll2 or v_roll1 not between 1 and 6 then
    raise exception 'Seeded d6 не воспроизводится или вне диапазона';
  end if;

  -- 3. Изолированная пара армий разных государств для боевого сценария.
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
    values(f1.state_id,f2.state_id,'Проверка сражения',true,true) returning id into v_war;
  update fauxlore.military_formations set province_id=v_other where id=f2.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);

  -- 4. Соприкосновение создаётся триггером; f2 пришло последним => атакующий.
  update fauxlore.military_formations set province_id=target.id where id=f2.id;
  select * into b from fauxlore.military_battles
    where province_id=target.id and domain='land' and status in ('pending','needs_admin')
    order by id desc limit 1;
  if not found or b.status<>'pending' then raise exception 'Триггер не создал ожидающий бой'; end if;
  v_battle:=b.id;
  if b.attacker_state_id<>f2.state_id or b.defender_state_id<>f1.state_id then
    raise exception 'Неверные стороны боя: %/%',b.attacker_state_id,b.defender_state_id;
  end if;
  if (select count(*) from fauxlore.military_battle_participants p where p.battle_id=v_battle)<>2 then
    raise exception 'В бою не две стороны-участницы';
  end if;
  if not fauxlore.military_formation_in_pending_battle(f1.id) then
    raise exception 'Участник боя не распознан guard-функцией';
  end if;
  select auth_user_id into v_admin from fauxlore.accounts
    where role='admin' and auth_user_id is not null order by id limit 1;
  if v_admin is not null then
    perform set_config('request.jwt.claim.sub',v_admin::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
    j:=public.military_battle_state_api(f1.state_id);
    if not exists(
      select 1 from jsonb_array_elements(j->'battles') x
      where (x->>'id')::bigint=v_battle and x->>'status'='pending'
        and exists(select 1 from jsonb_array_elements_text(x->'participant_formation_ids') fid
          where fid.value::bigint=f1.id)
    ) then
      raise exception 'Государственный API боёв не содержит активный бой своего формирования: %',j;
    end if;
    j:=public.military_battle_state_api((
      select state_id from fauxlore.state_profiles
      where state_id not in (f1.state_id,f2.state_id) order by state_id limit 1
    ));
    if exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle) then
      raise exception 'Государственный API боёв вернул чужой бой: %',j;
    end if;
  end if;

  -- 5. Заморозка: движение и изменение состава отклоняются.
  begin
    update fauxlore.military_formations set province_id=target.id where id=f1.id;
    raise exception 'Замороженное формирование удалось обновить';
  exception when sqlstate '55000' then null;
  end;
  begin
    update fauxlore.military_formation_units set quantity=quantity-1
      where formation_id=f1.id and unit_id=(select id from fauxlore.military_unit_catalog where name='Копейщик' and state_id is null);
    raise exception 'Замороженный состав удалось изменить';
  exception when sqlstate '55000' then null;
  end;

  -- 6. Бой 300 против 300 на равнине без командиров и без случайного шага:
  -- после 12 раундов равенство, защитник побеждает, потери по 117.
  update fauxlore.military_battle_parameters set dice_pip_step=0,
    death_chance_win=0,death_chance_lose=0,death_chance_destroyed=0,death_chance_heavy_penalty=0
    where singleton;
  select coalesce(sum(population),0) into v_before from fauxlore.provinces;
  perform fauxlore.resolve_military_encounters((select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'resolved' or b.winner_state_id<>f1.state_id then
    raise exception 'Равный бой 300/300 должен выиграть защитник: %',row_to_json(b);
  end if;
  select count(*) into v_rounds from fauxlore.military_battle_rounds where battle_id=v_battle;
  if v_rounds<>12 then raise exception 'Ожидалось 12 раундов, получено %',v_rounds; end if;
  if exists(select 1 from fauxlore.military_battle_rounds where battle_id=v_battle
            and (attacker_luck<>1 or defender_luck<>1 or attacker_die not between 1 and 6
                 or defender_die not between 1 and 6)) then
    raise exception 'Кубик/множитель раунда записаны неверно';
  end if;
  select (p.losses->>'people_lost')::integer into v_int1
    from fauxlore.military_battle_participants p where p.battle_id=v_battle and p.formation_id=f1.id;
  select (p.losses->>'people_lost')::integer into v_int2
    from fauxlore.military_battle_participants p where p.battle_id=v_battle and p.formation_id=f2.id;
  if v_int1<>117 or v_int2<>117 then raise exception 'Ожидались потери 117/117, получено %/%',v_int1,v_int2; end if;
  select coalesce(sum(population),0) into v_after from fauxlore.provinces;
  if v_before-v_after<>v_int1+v_int2 then
    raise exception 'Население списано на %, боевые людские потери %',v_before-v_after,v_int1+v_int2;
  end if;
  if (select province_id from fauxlore.military_formations where id=f1.id)<>target.id then
    raise exception 'Победитель не остался в провинции боя';
  end if;
  if (select province_id from fauxlore.military_formations where id=f2.id)=target.id then
    raise exception 'Проигравший не отступил';
  end if;

  -- 7. Read-only API отчёта, списка и единой истории потерь.
  select auth_user_id into v_admin from fauxlore.accounts
    where role='admin' and auth_user_id is not null order by id limit 1;
  if v_admin is not null then
    perform set_config('request.jwt.claim.sub',v_admin::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
    j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
    if j->>'status'<>'resolved' or j->>'winner_side'<>'defender'
       or j->>'retreat_province_id' is null or coalesce(j->>'retreat_province_name','')=''
       or jsonb_array_length(j->'rounds')<>12 or jsonb_array_length(j->'participants')<>2 then
      raise exception 'API отчёта вернул неполный результат: %',j;
    end if;
    j:=public.military_battle_map_api();
    if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle
                  and x->>'province_id'=target.id::text and x->>'status'='resolved') then
      raise exception 'API значков карты не содержит свежий завершённый бой: %',j;
    end if;
    select id into v_notif_account from fauxlore.accounts where auth_user_id=v_admin;
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer,target_battle_id)
      values(v_notif_account,'battle_test','Тестовый бой','Проверка перехода',array[target.id],'military',v_battle);
    j:=fauxlore.registration_api('notifications','GET','{}'::jsonb,null);
    if not exists(select 1 from jsonb_array_elements(j) x where (x->>'target_battle_id')::bigint=v_battle) then
      raise exception 'Уведомления не отдают target_battle_id для перехода в бой';
    end if;
    j:=public.military_battle_report_api('list',null,jsonb_build_object('state_id',f2.state_id));
    if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle
                  and x->>'outcome'='defeat') then
      raise exception 'API списка не содержит бой государства: %',j;
    end if;
    -- Завершённый значок остаётся на один ход после расчёта, а запись в
    -- списке сражений не зависит от срока показа значка.
    select year,turn into v_cal_year,v_cal_turn from fauxlore.game_calendar where singleton;
    perform set_config('session_replication_role','replica',true);
    update fauxlore.game_calendar set year=v_cal_year+1,turn=v_cal_turn+1 where singleton;
    j:=public.military_battle_map_api();
    if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle) then
      raise exception 'Значок завершённого боя исчез раньше следующей смены хода: %',j;
    end if;
    update fauxlore.game_calendar set year=v_cal_year+2,turn=v_cal_turn+2 where singleton;
    j:=public.military_battle_map_api();
    if exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle) then
      raise exception 'Завершённый значок остался на карте после следующей смены хода: %',j;
    end if;
    j:=public.military_battle_report_api('list',null,jsonb_build_object('state_id',f2.state_id));
    if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle) then
      raise exception 'Запись сражения исчезла из списка вместе со значком: %',j;
    end if;
    update fauxlore.game_calendar set year=v_cal_year,turn=v_cal_turn where singleton;
    perform set_config('session_replication_role','origin',true);
    j:=public.military_loss_history_api('history',f2.id,'{}'::jsonb);
    if not exists(select 1 from jsonb_array_elements(j->'rows') x
                  where x->>'source'='battle' and (x->>'battle_id')::bigint=v_battle
                    and (x->>'people_lost')::integer=117) then
      raise exception 'Единая история не содержит боевую строку: %',j;
    end if;
  end if;

  -- 8. Командир 2+2 меняет исход близкого боя; при нулевом риске он жив.
  perform set_config('fauxlore.battle_internal','1',true);
  insert into fauxlore.military_leaders(state_id,name,domain,estate,skills)
    values(f2.state_id,'Тестовый генерал','land','Знать',
      '{"Огонь":2,"Натиск":2,"Маневренность":0,"Инженерные познания":0}'::jsonb)
    returning id into v_leader;
  update fauxlore.military_battle_parameters set death_chance_win=0,death_chance_lose=0,
    death_chance_destroyed=0,death_chance_heavy_penalty=0,dice_pip_step=0 where singleton;
  delete from fauxlore.military_formation_units where formation_id in (f1.id,f2.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f1.id,u.id,300 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f2.id,u.id,300 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  update fauxlore.military_formations set active=true,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision,leader_id=null where id=f1.id;
  update fauxlore.military_formations set active=true,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision,leader_id=v_leader where id=f2.id;
  update fauxlore.military_formations set province_id=v_other where id=f2.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  update fauxlore.military_formations set province_id=target.id where id=f2.id;
  select id into v_battle from fauxlore.military_battles
    where province_id=target.id and domain='land' and status='pending' order by id desc limit 1;
  if v_battle is null then raise exception 'Второй бой с командиром не создан'; end if;
  select coalesce(sum(population),0) into v_before from fauxlore.provinces;
  perform fauxlore.resolve_military_encounters((select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.winner_state_id<>f2.state_id then raise exception 'Генерал 2+2 не принёс победы в равном бою'; end if;
  if (select status from fauxlore.military_leaders where id=v_leader)<>'active' then
    raise exception 'Командир погиб при нулевой вероятности';
  end if;
  select coalesce(sum((p.losses->>'people_lost')::integer),0) into v_people
    from fauxlore.military_battle_participants p where p.battle_id=v_battle;
  select coalesce(sum(population),0) into v_after from fauxlore.provinces;
  if v_before-v_after<>v_people then raise exception 'Население после боя с командиром списано неверно'; end if;

  -- 9. Гарантированный бросок гибели: командир гибнет, формирование освобождается.
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battle_parameters set death_chance_win=1,death_chance_lose=1,
    death_chance_destroyed=1,death_chance_heavy_penalty=1,dice_pip_step=0 where singleton;
  delete from fauxlore.military_formation_units where formation_id in (f1.id,f2.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f1.id,u.id,100 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f2.id,u.id,300 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  update fauxlore.military_formations set active=true,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision,leader_id=null where id=f1.id;
  update fauxlore.military_formations set active=true,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision,leader_id=v_leader where id=f2.id;
  update fauxlore.military_formations set province_id=v_other where id=f2.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  update fauxlore.military_formations set province_id=target.id where id=f2.id;
  select id into v_battle from fauxlore.military_battles
    where province_id=target.id and domain='land' and status='pending' order by id desc limit 1;
  if v_battle is null then raise exception 'Третий бой для проверки гибели командира не создан'; end if;
  perform fauxlore.resolve_military_encounters((select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.winner_state_id<>f2.state_id then raise exception 'Сильный отряд 300 против 100 не выиграл'; end if;
  if (select status from fauxlore.military_leaders where id=v_leader)<>'dead' then
    raise exception 'Гарантированный риск не убил командира';
  end if;
  if coalesce((select leader_id from fauxlore.military_formations where id=f2.id),0)<>0 then
    raise exception 'Погибший командир остался назначенным';
  end if;
  if (select commander_fate from fauxlore.military_battle_participants
      where battle_id=v_battle and formation_id=f2.id)<>'dead' then
    raise exception 'Судьба командира не записана в бой';
  end if;
  if (select count(*) from fauxlore.military_battle_participants
      where battle_id=v_battle and formation_id=f2.id and commander_death_chance=1
        and commander_death_roll>=0 and commander_death_roll<1)<>1 then
    raise exception 'Бросок гибели командира не залогирован';
  end if;

  -- 10. Взаимодействия реально участвуют в расчёте: 100 кавалеристов
  -- проигрывают равному числу копейщиков на равнине из-за матрицы и бонуса против конницы.
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battle_parameters set death_chance_win=0,death_chance_lose=0,
    death_chance_destroyed=0,death_chance_heavy_penalty=0,dice_pip_step=0 where singleton;
  delete from fauxlore.military_formation_units where formation_id in (f1.id,f2.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f1.id,u.id,100 from fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select f2.id,u.id,100 from fauxlore.military_unit_catalog u where u.name='Всадник' and u.state_id is null;
  update fauxlore.military_formations set active=true,transported_by=null,leader_id=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision where id=f1.id;
  update fauxlore.military_formations set active=true,transported_by=null,leader_id=null,
    province_id=v_other,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision where id=f2.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  update fauxlore.military_formations set province_id=target.id where id=f2.id;
  select id into v_battle from fauxlore.military_battles
    where province_id=target.id and domain='land' and status='pending' order by id desc limit 1;
  if v_battle is null then raise exception 'Бой для проверки контр-юнитов не создан'; end if;
  perform fauxlore.resolve_military_encounters((select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.winner_state_id<>f1.state_id then
    raise exception 'Матрица взаимодействий не сработала: кавалерия победила строй копейщиков';
  end if;

  -- 11. Права на новые read-only API.
  if has_function_privilege('anon','public.military_battle_report_api(text,bigint,jsonb)','execute')
     or has_function_privilege('anon','public.military_loss_history_api(text,bigint,jsonb)','execute')
     or has_function_privilege('anon','public.military_battle_map_api()','execute')
     or has_function_privilege('anon','public.military_battle_state_api(integer)','execute') then
    raise exception 'Новые API доступны анониму';
  end if;
  if not has_function_privilege('authenticated','public.military_battle_report_api(text,bigint,jsonb)','execute')
     or not has_function_privilege('authenticated','public.military_loss_history_api(text,bigint,jsonb)','execute')
     or not has_function_privilege('authenticated','public.military_battle_map_api()','execute')
     or not has_function_privilege('authenticated','public.military_battle_state_api(integer)','execute') then
    raise exception 'Новые API недоступны авторизованному пользователю';
  end if;
  raise notice 'Military battle server checks passed';
end $check$;

rollback;
