\set ON_ERROR_STOP on
begin;

do $check$
declare
  fA1 fauxlore.military_formations;
  fA2 fauxlore.military_formations;
  fB fauxlore.military_formations;
  fN fauxlore.military_formations;
  target fauxlore.provinces;
  v_state_a integer;
  v_other integer;
  v_safe integer;
  v_war bigint;
  v_battle bigint;
  b fauxlore.military_battles;
  v_prev text;
  v_admin uuid;
  v_player uuid;
  j jsonb;
  v_rounds integer;
  v_before bigint;
  v_after bigint;
  v_loss bigint;
begin
  select f.state_id into v_state_a
  from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  group by f.state_id having count(*)>=2 order by f.state_id limit 1;
  if v_state_a is null then raise exception 'Нет государства с двумя армиями'; end if;
  select f.* into fA1 from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id=v_state_a
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.id limit 1;
  select f.* into fA2 from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id=v_state_a and f.id<>fA1.id
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.id limit 1;
  select f.* into fB from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null and f.state_id<>v_state_a
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.state_id,f.id limit 1;
  select f.* into fN from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is null
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.id limit 1;
  if fA1.id is null or fA2.id is null or fB.id is null or fN.id is null then
    raise exception 'Неполный fixture: % % % %',fA1.id,fA2.id,fB.id,fN.id;
  end if;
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
  if not found then raise exception 'Нет свободной провинции'; end if;
  select p.id into v_other from fauxlore.provinces p where p.kind='land' and p.id<>target.id order by p.id limit 1;
  select n.value::integer into v_safe from fauxlore.map_adjacency a
    cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->target.id::text,'[]'::jsonb)) n(value)
    join fauxlore.provinces p on p.id=n.value::integer and p.kind='land'
    where a.singleton order by p.id limit 1;

  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battles set status='cancelled',resolved_at=now() where status in ('pending','needs_admin');
  update fauxlore.military_wars set active=false where active;
  update fauxlore.military_formations set active=false
    where active and id not in (fA1.id,fA2.id,fB.id,fN.id);
  update fauxlore.military_orders set status='cancelled',reviewed_at=now()
    where formation_id in (fA1.id,fA2.id,fB.id,fN.id) and status='pending';
  insert into fauxlore.province_values(province_id,layer,category_id)
    values(v_safe,'states',fB.state_id)
    on conflict (province_id,layer) do update set category_id=excluded.category_id;
  delete from fauxlore.military_formation_units where formation_id in (fA1.id,fA2.id,fB.id,fN.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select x.id,u.id,300 from (select fA1.id id union all select fA2.id union all select fB.id union all select fN.id) x
    cross join fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  update fauxlore.military_formations set active=true,leader_id=null,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision
    where id in (fA1.id,fA2.id,fB.id,fN.id);
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified,active)
    values(v_state_a,fB.state_id,'Проверка трёх сторон',true,true) returning id into v_war;
  update fauxlore.military_formations set province_id=v_other where id in (fA2.id,fB.id,fN.id);
  perform set_config('fauxlore.battle_internal',v_prev,true);

  -- A + neutral уже в провинции; затем приходит B => существующий бой становится needs_admin.
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_formations set province_id=target.id where id=fN.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  raise notice 'after fN: pending battles in target: %, participants: %, fB pending? %',
    (select count(*) from fauxlore.military_battles where province_id=target.id and status in ('pending','needs_admin')),
    (select jsonb_agg(jsonb_build_object('f',formation_id,'s',side,'st',state_id)) from fauxlore.military_battle_participants where battle_id in (select id from fauxlore.military_battles where province_id=target.id and status in ('pending','needs_admin'))),
    fauxlore.military_formation_in_pending_battle(fB.id);
  update fauxlore.military_formations set province_id=target.id where id=fB.id;
  select * into b from fauxlore.military_battles
    where province_id=target.id and domain='land' and status in ('pending','needs_admin')
    order by id desc limit 1;
  if not found then raise exception 'Бой не создан'; end if;
  v_battle:=b.id;
  raise notice 'created battle % status % attacker % defender %',v_battle,b.status,b.attacker_state_id,b.defender_state_id;
  if b.status<>'needs_admin' then raise exception 'Ожидался needs_admin, получен %',b.status; end if;

  select auth_user_id into v_admin from fauxlore.accounts where role='admin' and auth_user_id is not null order by id limit 1;
  select auth_user_id into v_player from fauxlore.accounts where role<>'admin' and auth_user_id is not null order by id limit 1;
  -- Игрок не может ни назначать стороны, ни досрочно рассчитывать needs_admin.
  perform set_config('request.jwt.claim.sub',v_player::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_player,'role','authenticated')::text,true);
  begin
    perform public.military_battle_admin_api('assign_sides',v_battle,
      '{"assignments":[{"state_id":null,"side":"attacker"},{"state_id":null,"side":"defender"}]}'::jsonb);
    raise exception 'Игроку удалось назначить стороны сражения';
  exception when sqlstate '42501' then null;
  end;
  begin
    perform public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
    raise exception 'Игроку удалось рассчитать needs_admin';
  exception when sqlstate '42501' then null;
  end;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
  begin
    perform public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
    raise exception 'needs_admin удалось рассчитать без назначения сторон';
  exception when sqlstate '55000' then null;
  end;
  begin
    perform public.military_battle_admin_api('assign_sides',v_battle,'{"assignments":[]}'::jsonb);
    raise exception 'Пустое распределение сторон принято';
  exception when sqlstate '22023' then null;
  end;
  begin
    perform public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',jsonb_build_array(
      jsonb_build_object('state_id',fA1.state_id,'side','attacker'),
      jsonb_build_object('state_id',fB.state_id,'side','attacker'),
      jsonb_build_object('state_id',null,'side','attacker'))));
    raise exception 'Распределение без защитника принято';
  exception when sqlstate '22023' then null;
  end;
  begin
    perform public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',jsonb_build_array(
      jsonb_build_object('state_id',fA1.state_id,'side','attacker'),
      jsonb_build_object('state_id',fB.state_id,'side','defender'),
      jsonb_build_object('state_id',null,'side','fourth'))));
    raise exception 'Неизвестная сторона принята';
  exception when sqlstate '22023' then null;
  end;
  begin
    perform public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',jsonb_build_array(
      jsonb_build_object('state_id',fA1.state_id,'side','attacker'),
      jsonb_build_object('state_id',fB.state_id,'side','defender'),
      jsonb_build_object('state_id',null,'side','third'),
      jsonb_build_object('state_id',987654321,'side','third'))));
    raise exception 'Чужая группа в распределении принята';
  exception when sqlstate '22023' then null;
  end;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'needs_admin'
     or (select count(*) from fauxlore.military_battle_participants where battle_id=v_battle)<>2 then
    raise exception 'Отклонённые назначения изменили бой: % / %',b.status,
      (select count(*) from fauxlore.military_battle_participants where battle_id=v_battle);
  end if;
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  raise notice 'admin groups: %', j->'admin_groups';
  if jsonb_array_length(coalesce(j->'admin_groups','[]'::jsonb))<>3 then
    raise exception 'В admin_groups не 3 группы: %',j->'admin_groups';
  end if;
  declare
    v_assign jsonb;
  begin
    select jsonb_agg(jsonb_build_object(
      'state_id',g->'state_id','side',case
        when g->>'state_id' is null then 'third'
        when (g->>'state_id')::integer=v_state_a then 'attacker'
        else 'defender' end))
    into v_assign
    from jsonb_array_elements(j->'admin_groups') g;
    raise notice 'assign: %',v_assign;
    j:=public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',v_assign));
    raise notice 'assign result: %',j;
  end;
  select * into b from fauxlore.military_battles where id=v_battle;
  raise notice 'after assign status %, participants %',b.status,(select jsonb_agg(jsonb_build_object('f',formation_id,'s',side,'st',state_id)) from fauxlore.military_battle_participants where battle_id=v_battle);
  if b.status<>'pending' then raise exception 'После assign_sides ожидался pending, получен %',b.status; end if;
  if (select count(distinct side) from fauxlore.military_battle_participants where battle_id=v_battle)<>3 then
    raise exception 'Нет трёх сторон после assign_sides';
  end if;

  -- Вторая армия A приходит как подкрепление в трёхсторонний бой.
  update fauxlore.military_formations set province_id=target.id where id=fA2.id;
  select * into b from fauxlore.military_battles where id=v_battle;
  raise notice 'after reinforcement status %, participants %',b.status,
    (select jsonb_agg(jsonb_build_object('f',formation_id,'s',side,'st',state_id)) from fauxlore.military_battle_participants where battle_id=v_battle);
  if b.status<>'pending' then raise exception 'Подкрепление сломало статус: %',b.status; end if;
  if (select side from fauxlore.military_battle_participants where battle_id=v_battle and formation_id=fA2.id)<>'attacker' then
    raise exception 'Подкрепление A не попало на сторону attacker';
  end if;

  -- Перераспределение в два лагеря: B и нейтралы на одной стороне.
  j:=public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',jsonb_build_array(
    jsonb_build_object('state_id',fA1.state_id,'side','attacker'),
    jsonb_build_object('state_id',fB.state_id,'side','defender'),
    jsonb_build_object('state_id',null,'side','defender'))));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'pending' then raise exception 'Коалиция: статус %',b.status; end if;
  if (select count(distinct side) from fauxlore.military_battle_participants where battle_id=v_battle)<>2 then
    raise exception 'Коалиция должна дать две стороны';
  end if;
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if j->>'third_state_name' is not null then raise exception 'Третья сторона осталась после коалиции: %',j->'third_state_name'; end if;
  perform fauxlore.military_battle_sync_contacts(target.id,'land',null,null);
  if (select status from fauxlore.military_battles where id=v_battle)<>'pending' then
    raise exception 'Синхронизация контактов сломала коалиционный бой';
  end if;
  -- Возврат к трём сторонам: A, B, нейтралы отдельно.
  j:=public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',jsonb_build_array(
    jsonb_build_object('state_id',fA1.state_id,'side','attacker'),
    jsonb_build_object('state_id',fB.state_id,'side','defender'),
    jsonb_build_object('state_id',null,'side','third'))));
  if (select status from fauxlore.military_battles where id=v_battle)<>'pending' then
    raise exception 'Повторное назначение трёх сторон не удалось';
  end if;
  if (select count(distinct side) from fauxlore.military_battle_participants where battle_id=v_battle)<>3 then
    raise exception 'После возврата к трём сторонам не три стороны';
  end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);

  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":1,"defender_power_coefficient":1,"third_power_coefficient":1.5}'::jsonb);
  if (j->>'third_power_coefficient')::numeric<>1.5 then
    raise exception 'Не удалось задать коэффициент третьей стороны: %',j;
  end if;
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if (j->>'third_power_coefficient')::numeric<>1.5 then
    raise exception 'Отчёт не отдаёт коэффициент третьей стороны: %',j;
  end if;
  perform public.military_battle_admin_api('set_coefficients',v_battle,
    '{"third_power_coefficient":1}'::jsonb);

  update fauxlore.military_battle_parameters set dice_pip_step=0,
    death_chance_win=0,death_chance_lose=0,death_chance_destroyed=0,death_chance_heavy_penalty=0
    where singleton;
  j:=public.military_battle_admin_api('set_coefficients',v_battle,
    '{"attacker_power_coefficient":1,"defender_power_coefficient":1,"third_power_coefficient":1}'::jsonb);
  raise notice 'coeff %',j;

  select coalesce(sum(population),0) into v_before from fauxlore.provinces;
  perform fauxlore.resolve_military_encounters(
    (select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  raise notice 'resolved: status %, winner_side %, winner_state %',b.status,b.winner_side,b.winner_state_id;
  select count(*) into v_rounds from fauxlore.military_battle_rounds where battle_id=v_battle;
  raise notice 'rounds %, retreats %',v_rounds,
    (select jsonb_agg(jsonb_build_object('s',side,'p',province_id)) from fauxlore.military_battle_retreats where battle_id=v_battle);
  raise notice 'round1 sides %',(select sides from fauxlore.military_battle_rounds where battle_id=v_battle and round_no=1);
  raise notice 'report %',public.military_battle_report_api('report',v_battle,'{}'::jsonb)->'retreats';
  if b.status<>'resolved' then raise exception 'Трёхсторонний бой не рассчитан'; end if;
  if (select count(*) from fauxlore.military_battle_rounds where battle_id=v_battle and not (sides ? 'attacker' and sides ? 'defender'))>0 then
    raise exception 'Не все раунды содержат attacker/defender';
  end if;
  if not exists(select 1 from fauxlore.military_battle_rounds where battle_id=v_battle and sides ? 'third') then
    raise exception 'В раундах нет третьей стороны';
  end if;
  if b.winner_side<>'attacker' or b.winner_state_id<>fA1.state_id then
    raise exception 'Ожидалась победа атакующего с двумя армиями: % / %',b.winner_side,b.winner_state_id;
  end if;
  if (select count(*) from fauxlore.military_battle_retreats where battle_id=v_battle)<>2
     or exists(select 1 from fauxlore.military_battle_retreats where battle_id=v_battle and side='attacker') then
    raise exception 'Отступления должны быть у двух проигравших сторон';
  end if;
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if j->>'winner_side'<>'attacker' or jsonb_array_length(j->'retreats')<>2
     or jsonb_array_length(j->'rounds')<>v_rounds then
    raise exception 'Итоговый отчёт трёхстороннего боя неполон: %',j;
  end if;
  if (j->'rounds'->0->'sides'->'third') is null
     or (j->'rounds'->0->'sides'->'attacker'->>'power')::numeric
        <>(j->'rounds'->0->>'attacker_power')::numeric
     or (j->'rounds'->0->'sides'->'defender'->>'power')::numeric
        <>(j->'rounds'->0->>'defender_power')::numeric then
    raise exception 'Сохранённые силы раунда не совпадают с sides';
  end if;
  if abs(((j->'rounds'->0->'sides'->'attacker'->>'share')::numeric
      +(j->'rounds'->0->'sides'->'defender'->>'share')::numeric
      +(j->'rounds'->0->'sides'->'third'->>'share')::numeric)-1)>0.000001 then
    raise exception 'Доли сторон в раунде не складываются в единицу';
  end if;
  select coalesce(sum((p.losses->>'people_lost')::bigint),0) into v_loss
    from fauxlore.military_battle_participants p
    where p.battle_id=v_battle and p.state_id<>0;
  select coalesce(sum(population),0) into v_after from fauxlore.provinces;
  if v_before-v_after<>v_loss or not b.population_loss_applied then
    raise exception 'Население списано на %, людские потери государств %',v_before-v_after,v_loss;
  end if;
  raise notice 'Multi-side battle checks passed';
end $check$;

do $check$
declare
  f1 fauxlore.military_formations;
  f2 fauxlore.military_formations;
  f3 fauxlore.military_formations;
  target fauxlore.provinces;
  v_other integer;
  v_safe integer;
  v_war bigint;
  v_battle bigint;
  b fauxlore.military_battles;
  v_prev text;
  v_admin uuid;
  v_third_user uuid;
  j jsonb;
  v_assign jsonb;
begin
  select f.* into f1 from fauxlore.military_formations f
  where f.domain='land' and f.state_id is not null
  order by f.state_id,f.id limit 1;
  select f.* into f2 from fauxlore.military_formations f
  where f.domain='land' and f.state_id is not null and f.state_id<>f1.state_id
  order by f.state_id,f.id limit 1;
  select f.* into f3 from fauxlore.military_formations f
  where f.domain='land' and f.state_id is not null and f.state_id not in (f1.state_id,f2.state_id)
    and exists(select 1 from fauxlore.account_states ast
      join fauxlore.accounts a on a.id=ast.account_id
      where ast.state_id=f.state_id and a.auth_user_id is not null and a.role<>'admin')
  order by f.state_id,f.id limit 1;
  if f1.state_id=f2.state_id or f1.state_id=f3.state_id or f2.state_id=f3.state_id then
    raise exception 'fixture states mismatch';
  end if;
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
  select p.id into v_other from fauxlore.provinces p where p.kind='land' and p.id<>target.id order by p.id desc limit 1;
  select n.value::integer into v_safe from fauxlore.map_adjacency a
    cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->target.id::text,'[]'::jsonb)) n(value)
    join fauxlore.provinces p on p.id=n.value::integer and p.kind='land'
    where a.singleton order by p.id limit 1;
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battles set status='cancelled',resolved_at=now() where status in ('pending','needs_admin');
  update fauxlore.military_wars set active=false where active;
  update fauxlore.military_formations set active=false where active and id not in (f1.id,f2.id,f3.id);
  update fauxlore.military_orders set status='cancelled',reviewed_at=now()
    where formation_id in (f1.id,f2.id,f3.id) and status='pending';
  insert into fauxlore.province_values(province_id,layer,category_id) values(v_safe,'states',f2.state_id)
    on conflict (province_id,layer) do update set category_id=excluded.category_id;
  delete from fauxlore.military_formation_units where formation_id in (f1.id,f2.id,f3.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select x.id,u.id,300 from (select f1.id id union all select f2.id union all select f3.id) x
    cross join fauxlore.military_unit_catalog u where u.name='Копейщик' and u.state_id is null;
  update fauxlore.military_formations set active=true,leader_id=null,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision
    where id in (f1.id,f2.id,f3.id);
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified,active) values
    (f1.state_id,f2.state_id,'Проверка трёх государств',true,true),
    (f1.state_id,f3.state_id,'Проверка трёх государств',true,true),
    (f2.state_id,f3.state_id,'Проверка трёх государств',true,true);
  update fauxlore.military_formations set province_id=v_other where id=f3.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  update fauxlore.military_formations set province_id=target.id where id=f3.id;
  select * into b from fauxlore.military_battles
    where province_id=target.id and domain='land' and status in ('pending','needs_admin') order by id desc limit 1;
  if not found or b.status<>'needs_admin' then raise exception 'Ожидался needs_admin для трёх государств: %',b.status; end if;
  v_battle:=b.id;
  if (select count(distinct state_id) from fauxlore.military_battle_participants where battle_id=v_battle)<>2 then
    raise exception 'В стартовой записи needs_admin должно быть два лагеря';
  end if;
  select auth_user_id into v_admin from fauxlore.accounts where role='admin' and auth_user_id is not null order by id limit 1;
  select a.auth_user_id into v_third_user from fauxlore.accounts a
    join fauxlore.account_states ast on ast.account_id=a.id
    where a.auth_user_id is not null and a.role<>'admin' and ast.state_id=f3.state_id order by a.id limit 1;
  if v_third_user is null then raise exception 'Нет аккаунта третьего государства'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if jsonb_array_length(coalesce(j->'admin_groups','[]'::jsonb))<>3 then raise exception 'admin_groups %',j->'admin_groups'; end if;
  select jsonb_agg(jsonb_build_object('state_id',g->'state_id','side',case
    when (g->>'state_id')::integer=f1.state_id then 'attacker'
    when (g->>'state_id')::integer=f2.state_id then 'defender'
    else 'third' end)) into v_assign from jsonb_array_elements(j->'admin_groups') g;
  j:=public.military_battle_admin_api('assign_sides',v_battle,jsonb_build_object('assignments',v_assign));
  raise notice 'assign third state: %',j;
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'pending' then raise exception 'Ожидался pending после назначения сторон: %',b.status; end if;
  if (select side from fauxlore.military_battle_participants where battle_id=v_battle and state_id=f3.state_id limit 1)<>'third' then
    raise exception 'Третье государство не на стороне third';
  end if;
  perform set_config('request.jwt.claim.sub',v_third_user::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_third_user,'role','authenticated')::text,true);
  j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
  if j->>'third_state_id'<>f3.state_id::text or j->>'third_state_name' is null then
    raise exception 'Отчёт не отдаёт третью сторону: %',j;
  end if;
  if j->>'winner_side' is not null then raise exception 'У незавершённого боя есть winner_side'; end if;
  j:=public.military_battle_report_api('list',null,jsonb_build_object('state_id',f3.state_id));
  if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle
    and x->>'own_side'='third' and x->>'status'='pending') then
    raise exception 'Список третьего государства не содержит бой: %',j;
  end if;
  j:=public.military_battle_state_api(f3.state_id);
  if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle) then
    raise exception 'state_api третьего государства не содержит бой: %',j;
  end if;
  j:=public.military_battle_map_api();
  if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle
    and x->>'third_state_id'=f3.state_id::text and x->>'third_state_name' is not null
    and x->>'winner_side' is null
    and exists(select 1 from jsonb_array_elements_text(x->'participant_formation_ids') xid where xid.value::bigint=f3.id)) then
    raise exception 'map_api не отдаёт третью сторону: %',j;
  end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
  update fauxlore.military_battle_parameters set dice_pip_step=0,
    death_chance_win=0,death_chance_lose=0,death_chance_destroyed=0,death_chance_heavy_penalty=0 where singleton;
  j:=public.military_battle_admin_api('resolve',v_battle,'{}'::jsonb);
  select * into b from fauxlore.military_battles where id=v_battle;
  raise notice 'third state resolved winner_side % winner_state % retreats %',b.winner_side,b.winner_state_id,
    (select jsonb_agg(jsonb_build_object('s',side,'p',province_id)) from fauxlore.military_battle_retreats where battle_id=v_battle);
  if b.status<>'resolved' or b.winner_side is null then raise exception 'Трёхсторонний бой государств не завершён'; end if;
  j:=public.military_battle_report_api('list',null,jsonb_build_object('state_id',f3.state_id));
  if not exists(select 1 from jsonb_array_elements(j->'battles') x where (x->>'id')::bigint=v_battle
    and x->>'status'='resolved' and x->>'outcome' in ('victory','defeat')) then
    raise exception 'Итог списка для третьего государства неверен: %',j;
  end if;
  if (select count(*) from fauxlore.military_battle_retreats where battle_id=v_battle)<>2 then
    raise exception 'Должно быть два отступления у проигравших сторон';
  end if;
  raise notice 'Third-state battle checks passed';
end $check$;

rollback;
