-- Нейтральные полевые армии враждебны армиям государств и автоматически
-- вступают в сражение. Проверка выполняется в транзакции с откатом.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  sf fauxlore.military_formations;
  b fauxlore.military_battles;
  v_admin uuid;
  v_prev text;
  v_province integer;
  v_neutral bigint;
  v_battle bigint;
  j jsonb;
begin
  select f.* into sf
  from fauxlore.military_formations f
  where f.active and f.domain='land' and f.state_id is not null and f.transported_by is null
    and not fauxlore.military_formation_in_pending_battle(f.id)
    and exists(
      select 1 from fauxlore.military_formation_units fu
      join fauxlore.military_unit_combat_profiles cp on cp.unit_id=fu.unit_id
      where fu.formation_id=f.id and fu.quantity>=50 and cp.power>0
    )
    and not exists(
      select 1 from fauxlore.military_battles mb
      where mb.province_id=f.province_id and mb.domain='land'
        and mb.status in ('pending','needs_admin')
    )
  order by f.id desc limit 1;
  if not found then raise exception 'Нет свободного сухопутного формирования государства для теста нейтрального боя'; end if;
  v_province:=sf.province_id;
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  update fauxlore.military_formations set active=false
    where active and province_id=v_province and domain='land' and id<>sf.id;
  insert into fauxlore.military_formations(state_id,name,domain,province_id,position_x,position_y)
    values(null,'Тестовый нейтральный отряд','land',v_province,sf.position_x+0.2,sf.position_y+0.2)
    returning id into v_neutral;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_neutral,u.id,1 from fauxlore.military_unit_catalog u
    where u.name='Копейщик' and u.state_id is null and u.active
    order by u.version desc limit 1;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  perform fauxlore.military_battle_sync_contacts(v_province,'land',0,null);
  select * into b from fauxlore.military_battles
    where province_id=v_province and domain='land' and status='pending'
    order by id desc limit 1;
  if not found then raise exception 'Встреча нейтральной армии с армией государства не создала бой'; end if;
  v_battle:=b.id;
  if b.attacker_state_id is not null or b.defender_state_id<>sf.state_id then
    raise exception 'Неверные стороны нейтрального боя: %/%',b.attacker_state_id,b.defender_state_id;
  end if;
  if (select p.side from fauxlore.military_battle_participants p where p.battle_id=b.id and p.formation_id=v_neutral)<>'attacker' then
    raise exception 'Нейтральный отряд не стал атакующей стороной';
  end if;
  if (select p.side from fauxlore.military_battle_participants p where p.battle_id=b.id and p.formation_id=sf.id)<>'defender' then
    raise exception 'Армия государства не стала защитником в своём бою с нейтралами';
  end if;
  if (select p.state_id from fauxlore.military_battle_participants p where p.battle_id=b.id and p.formation_id=v_neutral)<>0
     or (select p.state_name from fauxlore.military_battle_participants p where p.battle_id=b.id and p.formation_id=v_neutral)<>'Нейтральные силы' then
    raise exception 'Нейтральный участник записан без отдельной стороны';
  end if;
  if not fauxlore.military_formation_in_pending_battle(v_neutral)
     or not fauxlore.military_formation_in_pending_battle(sf.id) then
    raise exception 'Участники нейтрального боя не заморожены';
  end if;

  select auth_user_id into v_admin from fauxlore.accounts
    where role='admin' and auth_user_id is not null order by id limit 1;
  if v_admin is not null then
    perform set_config('request.jwt.claim.sub',v_admin::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',v_admin,'role','authenticated')::text,true);
    j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
    if j->>'attacker_state_id' is not null or j->>'attacker_state_name'<>'Нейтральные силы'
       or j->>'defender_state_id'<>sf.state_id::text then
      raise exception 'Отчёт не называет нейтральную сторону: %',j;
    end if;
    j:=public.military_battle_report_api('list',null,jsonb_build_object('state_id',sf.state_id));
    if not exists(select 1 from jsonb_array_elements(j->'battles') x
                  where (x->>'id')::bigint=v_battle and x->>'opponent_name'='Нейтральные силы') then
      raise exception 'Список боёв государства не показывает противника «Нейтральные силы»: %',j;
    end if;
  end if;

  perform fauxlore.resolve_military_encounters(
    (select year from fauxlore.game_calendar where singleton),
    (select turn from fauxlore.game_calendar where singleton));
  select * into b from fauxlore.military_battles where id=v_battle;
  if b.status<>'resolved' or b.winner_state_id<>sf.state_id then
    raise exception 'Нейтральный бой не рассчитан автоматически: %',row_to_json(b);
  end if;
  if (select p.state_id from fauxlore.military_battle_participants p
      where p.battle_id=b.id and p.formation_id=v_neutral)<>0 then
    raise exception 'Итоговая строка нейтрального участника потеряла сторону 0';
  end if;
  if v_admin is not null then
    j:=public.military_battle_report_api('report',v_battle,'{}'::jsonb);
    if j->>'winner_side'<>'defender' or j->>'attacker_state_name'<>'Нейтральные силы' then
      raise exception 'Итоговый отчёт неверно определяет сторону нейтралов: %',j;
    end if;
  end if;
  raise notice 'Neutral battle contact checks passed';
end $check$;

rollback;
