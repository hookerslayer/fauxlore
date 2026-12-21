-- Проверка морского боя: корпуса, экипаж, потери населения, read-only отчёт.
-- Выполняется в транзакции с откатом; live-данные после теста не меняются.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  n1 fauxlore.military_formations;
  n2 fauxlore.military_formations;
  target fauxlore.provinces;
  other_id integer;
  b fauxlore.military_battles;
  v_battle bigint;
  v_war bigint;
  v_before bigint;
  v_after bigint;
  v_people bigint;
  v_hulls integer;
  v_rounds integer;
  v_prev text;
  rec record;
begin
  select f.* into n1 from fauxlore.military_formations f
  where f.active and f.domain='naval' and f.state_id is not null
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.id limit 1;
  if not found then raise exception 'Нет флотилии для морского теста'; end if;
  select f.* into n2 from fauxlore.military_formations f
  where f.active and f.domain='naval' and f.state_id is not null and f.state_id<>n1.state_id
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>0)
  order by f.id limit 1;
  if not found then raise exception 'Нет второй флотилии другого государства'; end if;
  select p.* into target from fauxlore.provinces p
  where p.kind='sea' and not exists(
    select 1 from fauxlore.military_formations f where f.active and f.province_id=p.id and f.domain='naval'
  ) order by p.id limit 1;
  if not found then raise exception 'Нет свободной морской провинции'; end if;
  select p.id into other_id from fauxlore.provinces p
    where p.kind='sea' and p.id<>target.id order by p.id limit 1;

  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_battles set status='cancelled',resolved_at=now()
    where status in ('pending','needs_admin');
  update fauxlore.military_wars set active=false where active;
  update fauxlore.military_formations set active=false
    where active and id not in (n1.id,n2.id);
  update fauxlore.military_orders set status='cancelled',reviewed_at=now()
    where formation_id in (n1.id,n2.id) and status='pending';
  delete from fauxlore.military_formation_units where formation_id in (n1.id,n2.id);
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select n1.id,u.id,40 from fauxlore.military_unit_catalog u where u.name='Когг' and u.state_id is null;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select n2.id,u.id,10 from fauxlore.military_unit_catalog u where u.name='Когг' and u.state_id is null;
  update fauxlore.military_formations set active=true,leader_id=null,transported_by=null,
    province_id=target.id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision where id=n1.id;
  update fauxlore.military_formations set active=true,leader_id=null,transported_by=null,
    province_id=other_id,position_x=(target.center->>0)::double precision,
    position_y=(target.center->>1)::double precision where id=n2.id;
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified,active)
    values(n1.state_id,n2.state_id,'Проверка морского сражения',true,true) returning id into v_war;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  update fauxlore.military_formations set province_id=target.id where id=n2.id;

  select * into b from fauxlore.military_battles
    where province_id=target.id and domain='naval' and status='pending' order by id desc limit 1;
  if not found then raise exception 'Морской бой не создан'; end if;
  v_battle:=b.id;
  if b.attacker_state_id<>n2.state_id or b.defender_state_id<>n1.state_id then
    raise exception 'Неверные стороны морского боя';
  end if;
  update fauxlore.military_battle_parameters set dice_pip_step=0,
    death_chance_win=0,death_chance_lose=0,death_chance_destroyed=0,death_chance_heavy_penalty=0
    where singleton;

  select coalesce(sum(population),0) into v_before from fauxlore.provinces;
  perform fauxlore.resolve_military_encounters((select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'resolved' or b.winner_state_id<>n1.state_id then
    raise exception 'Флот 40 коггов должен победить 10 коггов: %',row_to_json(b);
  end if;
  select count(*) into v_rounds from fauxlore.military_battle_rounds where battle_id=v_battle;
  if v_rounds<1 or v_rounds>12 then raise exception 'Некорректное число морских раундов: %',v_rounds; end if;
  if exists(select 1 from fauxlore.military_battle_rounds where battle_id=v_battle
            and (attacker_luck<>1 or defender_luck<>1)) then
    raise exception 'Морской кубик не записан';
  end if;
  select coalesce(sum((p.losses->>'people_lost')::integer),0),
         coalesce(sum((p.losses->>'hulls_lost')::integer),0)
    into v_people,v_hulls
  from fauxlore.military_battle_participants p
  where p.battle_id=v_battle and not p.passenger;
  if v_people<=0 or v_hulls<=0 then
    raise exception 'Морской бой не дал потерь экипажа/корпусов: %/%',v_people,v_hulls;
  end if;
  if exists(select 1 from fauxlore.military_battle_participants p where p.battle_id=v_battle
            and not p.passenger and ((p.losses->>'people_lost')::integer<>(p.losses->>'sailors_lost')::integer)) then
    raise exception 'Людские потери флота не равны потерям экипажа';
  end if;
  if exists(select 1 from fauxlore.military_battle_participants p where p.battle_id=v_battle
            and p.passenger) then
    raise exception 'Неожиданный десант в морском тесте без перевозки';
  end if;
  select coalesce(sum(population),0) into v_after from fauxlore.provinces;
  if v_before-v_after<>v_people then
    raise exception 'Население после морского боя списано на %, людские потери %',v_before-v_after,v_people;
  end if;
  select f.* into rec from fauxlore.military_formations f where f.id=n2.id;
  if rec.active then
    if coalesce(rec.crew_current,0)<=0 or not exists(select 1 from fauxlore.military_formation_units where formation_id=n2.id) then
      raise exception 'Уцелевший проигравший флот без экипажа или кораблей';
    end if;
  elsif coalesce(rec.crew_current,0)<>0 or exists(select 1 from fauxlore.military_formation_units where formation_id=n2.id) then
    raise exception 'Уничтоженный флот сохранил экипаж или корпуса';
  end if;
  if fauxlore.military_formation_in_pending_battle(n2.id) then
    raise exception 'Флот остался замороженным после морского боя';
  end if;
  raise notice 'Military naval battle checks passed: % rounds, % hull losses, % sailors lost',
    v_rounds,v_hulls,v_people;
end $check$;

rollback;
