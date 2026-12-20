-- Проверка Истощения, цен ×3, журнала, прогнозов и флотского порога.
-- Выполняется в транзакции с откатом.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  v numeric;
  vn integer;
  n integer;
  cal fauxlore.game_calendar;
  f fauxlore.military_formations;
  ev fauxlore.military_exhaustion_events;
  pop_before bigint;
  pop_after bigint;
  losses_sum bigint;
  i integer;
  r integer;
  admin_uid uuid;
  j jsonb;
begin
  -- 1. Базовые цены ×3 и множители не изменены.
  select hire_cost into v from fauxlore.military_unit_catalog where id=1;
  if v<>60 then raise exception 'Копейщик: цена найма % вместо 60',v; end if;
  select upkeep into v from fauxlore.military_unit_catalog where id=1;
  if v<>6 then raise exception 'Копейщик: содержание % вместо 6',v; end if;
  select upkeep into v from fauxlore.military_unit_catalog where id=19;
  if v<>144 then raise exception 'Рыцарь: содержание % вместо 144',v; end if;
  select hire_price into vn from (
    select floor(u.hire_cost*fauxlore.military_unit_cost_factor(3,u.id,'hire'))::integer hire_price
    from fauxlore.military_unit_catalog u where u.id=1
  ) q;
  if vn<>149 then raise exception 'Эффективная цена копейщика Лоранта % вместо 149',vn; end if;

  -- 2. Полный экипаж существующих флотов инициализирован.
  select crew_current into vn from fauxlore.military_formations where id=72;
  if vn<>770 then raise exception 'Экипаж La Flotte du Roi Louis % вместо 770',vn; end if;
  select * into f from fauxlore.military_formations where id=72;
  if fauxlore.military_fleet_supply_base(72)<>270 then raise exception 'Снабжение галерного французского флота не 270'; end if;
  if fauxlore.military_land_supply_base(40)<>720 then raise exception 'Базовое снабжение Первого Легиона не 720'; end if;

  -- 3. Территория: своя безопасна, ничейная населённая облагается, вражеская даёт +10.
  if (select exhausted from fauxlore.military_exhaustion_geography(10,3009,'land')) then
    raise exception 'Своя провинция ошибочно облагается';
  end if;
  if not (select exhausted from fauxlore.military_exhaustion_geography(10,2442,'land')) then
    raise exception 'Ничейная населённая провинция не облагается';
  end if;
  insert into fauxlore.military_wars(attacker_id,defender_id,casus_belli,justified,active)
    values(10,3,'Проверка Истощения',true,true);
  select geography into v from fauxlore.military_exhaustion_geography(10,3333,'land');
  if v<>60 then raise exception 'География вражеской Кларвали % вместо 60',v; end if;
  if fauxlore.military_states_at_war(3,10) is not true then raise exception 'Война не видна geography'; end if;

  -- 4. Прогноз по всем сухопутным провинциям и маршруту.
  select count(*),count(*) filter(where loss_percent>0),max(loss_percent) into n,vn,r
    from fauxlore.military_exhaustion_preview_land(40);
  if n<>4596 or vn=0 or r>10 then raise exception 'Некорректный прогноз по провинциям: %/%/%',n,vn,r; end if;
  select loss_percent::integer into vn from fauxlore.military_exhaustion_preview_land(40) where province_id=3333;
  if vn<>10 then raise exception 'Первый Легион во вражеской Кларвале: % вместо 10',vn; end if;
  j:=fauxlore.military_march_exhaustion_for_route(15,'land',array[584,581,599,632,677,756,780,806,850],17);
  if round((j->>'loss_percent')::numeric,2)<>4.91 then raise exception 'Марш Эльсканда №35: %',j; end if;

  -- 5. Автоматическое истощение при смене хода.
  select * into cal from fauxlore.game_calendar where singleton;
  select coalesce(sum(population),0) into pop_before from fauxlore.provinces;
  perform fauxlore.resolve_military_attrition(cal.year,cal.turn);
  select * into ev from fauxlore.military_exhaustion_events
    where formation_id=70 and kind='stationary' and year=cal.year and turn=cal.turn;
  if not found then raise exception 'Нет события истощения Лейбштандарта'; end if;
  -- 30 географии + (550-500)=50 снабжения = 80 -> 8%; 8% от 550 = 44 ровно.
  if ev.eligible_before<>550 or ev.eligible_lost<>44 or ev.loss_percent<>8 or ev.supply_exhaustion<>50 then
    raise exception 'Неверный расчёт Лейбштандарта: %',row_to_json(ev);
  end if;
  if position('снабжения' in ev.cause)=0 then raise exception 'Причина не упоминает снабжение: %',ev.cause; end if;
  select coalesce(sum(total_loss),0) into losses_sum from fauxlore.military_exhaustion_events
    where kind='stationary' and year=cal.year and turn=cal.turn and state_id is not null;
  select coalesce(sum(population),0) into pop_after from fauxlore.provinces;
  if pop_before-pop_after<>losses_sum then raise exception 'Население списано на %, потери людей %',pop_before-pop_after,losses_sum; end if;
  -- Своя армия в своей провинции не получила события.
  if exists(select 1 from fauxlore.military_exhaustion_events where formation_id=40 and kind='stationary') then
    raise exception 'Первый Легион в своей земле ошибочно истощён';
  end if;
  -- Все флоты стоят в портах.
  if exists(select 1 from fauxlore.military_exhaustion_events e join fauxlore.military_formations ff on ff.id=e.formation_id
            where ff.domain='naval' and e.kind='stationary') then
    raise exception 'Флот в порту ошибочно получил потери';
  end if;

  -- 6. Марш начисляется при переходе приказа в approved, один раз.
  update fauxlore.military_orders set status='approved' where id=43;
  select coalesce(sum(population),0) into pop_before from fauxlore.provinces;
  update fauxlore.military_orders set status='pending' where id=43;
  update fauxlore.military_orders set status='approved' where id=43;
  select * into ev from fauxlore.military_exhaustion_events
    where formation_id=28 and kind='march' and order_id=43;
  if not found then raise exception 'Триггер марша не создал событие'; end if;
  if ev.loss_percent<=0 or ev.total_loss<=0 then raise exception 'Нулевые потери марша: %',row_to_json(ev); end if;
  select coalesce(sum(population),0) into pop_after from fauxlore.provinces;
  if pop_before-pop_after<>ev.total_loss then raise exception 'Население после марша списано неверно'; end if;

  -- 7. Флот: одновременные потери экипажа и десанта, порог 70%, гибель остатка.
  perform setseed(0.42);
  update fauxlore.military_formations set province_id=3 where id=77; -- выбранное открытое море
  update fauxlore.military_formations set transported_by=77 where id=40;
  for i in 1..12 loop
    select * into f from fauxlore.military_formations where id=77;
    r:=fauxlore.military_apply_naval_exhaustion_step(f,10,'stationary','Проверка моря',1468,200+i,null);
  end loop;
  select * into f from fauxlore.military_formations where id=77;
  if f.active or f.crew_current<>0 then raise exception 'Флот не затонул после 12 шагов по 10%%: %',row_to_json(f); end if;
  if (select active from fauxlore.military_formations where id=40) then raise exception 'Десант не погиб вместе с флотом'; end if;
  if exists(select 1 from fauxlore.military_formation_units where formation_id in (40,77)) then raise exception 'Остались части у затонувшего флота или десанта'; end if;
  select * into ev from fauxlore.military_exhaustion_events where formation_id=77 and ships_lost=2 order by id desc limit 1;
  if not found or ev.sailors_lost<=0 or ev.ships_lost<>2 then raise exception 'Нет события гибели двух галер'; end if;
  select * into ev from fauxlore.military_exhaustion_events where formation_id=40 and cause like 'Корабль затонул%';
  if not found or ev.total_loss<=0 then raise exception 'Гибель десанта не записана или total_loss=0: %',row_to_json(ev); end if;
  -- Обычные события десанта и корабля идут с одинаковым процентом.
  if (select count(distinct loss_percent) from fauxlore.military_exhaustion_events
      where formation_id in (40,77) and ships_lost=0 and cause not like '%затонул%' and year=1468 and turn between 200 and 212 and kind='stationary')<>1 then
    raise exception 'Матросы и десант получили разные проценты';
  end if;

  -- 8. API истории доступен владельцу/администратору и возвращает записи.
  select auth_user_id into admin_uid from fauxlore.accounts where role='admin' and auth_user_id is not null order by id limit 1;
  if admin_uid is not null then
    perform set_config('request.jwt.claim.sub',admin_uid::text,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_uid,'role','authenticated')::text,true);
    j:=public.military_exhaustion_api('history',70,'{}'::jsonb);
    if jsonb_array_length(j->'rows')<1 then raise exception 'API истории пуст: %',j; end if;
    j:=public.military_exhaustion_api('formation_preview',40,'{}'::jsonb);
    if jsonb_array_length(j->'losses')<>4596 then raise exception 'API прогноза вернул не все провинции'; end if;
  end if;
end
$check$;
rollback;
