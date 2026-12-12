-- 2026.12.12: остановка осад.
-- Текущие активные и штурмовые осады отменяются, выделенные резервы
-- возвращаются атакующему. Новые осады игрокам запрещены до снятия флага
-- sieges_locked; администратор может начинать осады по-прежнему.

alter table fauxlore.siege_campaigns drop constraint if exists siege_campaigns_status_check;
alter table fauxlore.siege_campaigns add constraint siege_campaigns_status_check
  check (status = any (array['active','assault','captured','repelled','cancelled']));

CREATE OR REPLACE FUNCTION fauxlore.siege_api(path text, method text, body jsonb, request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor fauxlore.accounts; state_ids integer[]; target_state integer; siege_id_value bigint; campaign fauxlore.siege_campaigns;
  month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; cost_prestige numeric; engine_bonus integer; weather_attack numeric; weather_defense numeric; weather_attack_loss numeric; weather_defense_loss numeric; cost_gold numeric; action_roll integer; event_roll integer; morale_roll integer; attack_delta numeric; defense_delta numeric;
  attack_loss numeric; defense_loss numeric; attack_supply_delta numeric; defense_supply_delta numeric; province_key integer;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';

  if path='my/sieges/lock' and method='GET' then
    return jsonb_build_object('locked',coalesce((select (value_json#>>'{}')::boolean from fauxlore._settings where key='sieges_locked'),false));
  end if;

  if path='my/sieges' and method='GET' then
    return coalesce((select jsonb_agg(fauxlore.siege_snapshot(c.id) order by c.id)
      from fauxlore.siege_campaigns c where c.status in ('active','assault')
        and (c.attacker_state_id=any(state_ids) or c.defender_state_id=any(state_ids) or actor.role='admin')),'[]'::jsonb);
  end if;

  if path='my/sieges' and method='POST' then
    province_key:=coalesce((body->>'province_id')::integer,0);
    if province_key<=0 or not exists(select 1 from fauxlore.provinces where id=province_key and kind='land') then
      raise sqlstate '22023' using message='Провинция не найдена'; end if;
    target_state:=coalesce((body->>'attacker_state_id')::integer,(state_ids)[1]);
    if actor.role<>'admin' and not target_state=any(state_ids) then raise sqlstate '42501' using message='Нет доступа'; end if;
    if actor.role<>'admin' and coalesce((select (value_json#>>'{}')::boolean from fauxlore._settings where key='sieges_locked'),false) then
      raise sqlstate '22023' using message='Осады временно отключены администратором';
    end if;
    if exists(select 1 from fauxlore.siege_campaigns where province_id=province_key and status in ('active','assault')) then
      raise sqlstate '22023' using message='Осада уже идёт'; end if;
    insert into fauxlore.siege_campaigns(province_id,marker_id,attacker_state_id,defender_state_id,attacker_formation_ids,defender_units,fort_level,start_year,start_turn)
    values(province_key,(body->>'marker_id')::bigint,target_state,(body->>'defender_state_id')::integer,
      coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(coalesce(body->'formation_ids','[]'::jsonb)) x),'{}'::bigint[]),
      coalesce(body->'defender_units','[]'::jsonb),
      coalesce((select fort_level from fauxlore.garrison_sites where province_id=province_key),0),
      (select (value_json->>'year')::integer from fauxlore._settings where key='calendar'),
      (select (value_json->>'turn')::integer from fauxlore._settings where key='calendar'))
    returning id into siege_id_value;
    update fauxlore.siege_campaigns c set start_month=coalesce(nullif((body->>'start_month')::smallint,0),1),
      climate=coalesce((select mc.name from fauxlore.province_values pv join fauxlore.map_categories mc on mc.layer='climate' and mc.id=pv.category_id
        where pv.province_id=province_key and pv.layer='climate'),'Умеренный')
      where c.id=siege_id_value;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,1,'system','create','Осада началась');
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^my/sieges/[0-9]+$' and method='GET' then
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if actor.role<>'admin' and not (campaign.attacker_state_id=any(state_ids) or campaign.defender_state_id=any(state_ids)) then
      raise sqlstate '42501' using message='Нет доступа'; end if;
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^my/sieges/[0-9]+/action$' and method='POST' then
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
    if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;
    if actor.role<>'admin' and body->>'side'='attacker' and not campaign.attacker_state_id=any(state_ids) then
      raise sqlstate '42501' using message='Нет доступа к стороне атакующего'; end if;
    if actor.role<>'admin' and body->>'side'='defender' then
      if campaign.defender_state_id is null or not campaign.defender_state_id=any(state_ids) then
        raise sqlstate '42501' using message='Нет доступа к стороне защитника'; end if;
    end if;
    if body->>'side'='attacker' and coalesce(body->>'action','') not in ('Укрепить лагерь','Закопать ров','Пробить брешь','Выбить ворота','Начать подкоп','Зажечь стены','Отравить источники воды','Ограбить местных','Выжигание окрестностей','Децимация','Заразить крепость','Санитарные меры','Починить осадные орудия','Расплавить стену фаерболами') then
      raise sqlstate '22023' using message='Недопустимое действие атакующего'; end if;
    if body->>'side'='defender' and coalesce(body->>'action','') not in ('Совершить вылазку','Ночная вылазка','Контрподкоп','Усилить оборону') then
      raise sqlstate '22023' using message='Недопустимое действие защитника'; end if;
    if body->>'side'='attacker' and campaign.attacker_actions_left<=0 then raise sqlstate '22023' using message='Действия атакующего на этот месяц исчерпаны'; end if;
    if body->>'side'='defender' and campaign.defender_actions_left<=0 then raise sqlstate '22023' using message='Действия защитника на этот месяц исчерпаны'; end if;
    if body->>'side'='attacker' and body->>'action'='Пробить брешь'
        and not exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind in ('trebuchet','culverin','bombard') and e.quantity>0) then
      raise sqlstate '22023' using message='Для пробития бреши нужны осадные орудия';
    end if;
    if body->>'side'='attacker' and body->>'action'='Выбить ворота'
        and not exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind='ram' and e.quantity>0) then
      raise sqlstate '22023' using message='Для выбивания ворот нужен таран';
    end if;
    select c.prestige,c.gold into cost_prestige,cost_gold from fauxlore.siege_action_cost(body->>'action',campaign.fort_level) c;
    if cost_prestige>campaign.reserved_prestige-campaign.spent_prestige then raise sqlstate '22023' using message='Недостаточно ОП в резерве осады'; end if;
    if cost_gold>campaign.reserved_gold-campaign.spent_gold then raise sqlstate '22023' using message='Недостаточно золота в резерве осады'; end if;
    update fauxlore.siege_campaigns set spent_prestige=spent_prestige+cost_prestige,spent_gold=spent_gold+cost_gold,updated_at=now() where id=siege_id_value;
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,attacker_action,defender_action)
      values(siege_id_value,campaign.siege_year,campaign.month_index,case when body->>'side'='attacker' then body->>'action' end,
        case when body->>'side'='defender' then body->>'action' end)
      on conflict(siege_id,siege_year,month_index) do update set
        attacker_action=coalesce(excluded.attacker_action,fauxlore.siege_months.attacker_action),
        defender_action=coalesce(excluded.defender_action,fauxlore.siege_months.defender_action);
    update fauxlore.siege_months set
      attacker_actions=case when body->>'side'='attacker' then attacker_actions||jsonb_build_array(body->>'action') else attacker_actions end,
      defender_actions=case when body->>'side'='defender' then defender_actions||jsonb_build_array(body->>'action') else defender_actions end
      where siege_id=siege_id_value and siege_year=campaign.siege_year and month_index=campaign.month_index;
    insert into fauxlore.siege_actions(siege_id,siege_year,month_index,side,action,payload)
      values(siege_id_value,campaign.siege_year,campaign.month_index,body->>'side',body->>'action',body);
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,campaign.month_index,actor.role,body->>'side','Действие: '||coalesce(body->>'action','—'),body);
    if body->>'side'='attacker' and body->>'action'='Пробить брешь' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+fauxlore.siege_breach_bonus(siege_id_value) > fauxlore.siege_breach_threshold(siege_id_value) then update fauxlore.siege_campaigns set breaches=least(3,breaches+1),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь пробита: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь не пробита: '||action_roll);
        if action_roll<=10 then
          update fauxlore.siege_equipment set quantity=greatest(0,quantity-1),damaged=damaged+1
            where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in ('trebuchet','culverin','bombard') and quantity>0 limit 1);
          insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие разрушено при выстреле');
        end if;
      end if;
    elsif body->>'side'='attacker' and body->>'action'='Выбить ворота' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>50 then update fauxlore.siege_campaigns set gates_broken=true,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота выбиты: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота устояли: '||action_roll);
        if action_roll<=10 then
          update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='ram' and quantity>0;
          insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Таран сломан при выбивании ворот');
        end if;
      end if;
    elsif body->>'side'='defender' and body->>'action'='Совершить вылазку' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+campaign.sortie_bonus>=90 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)),updated_at=now() where id=siege_id_value;
        update fauxlore.siege_equipment set quantity=greatest(0,quantity-1),damaged=damaged+1
          where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in ('trebuchet','culverin','bombard') and quantity>0 limit 1);
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
          values(siege_id_value,campaign.month_index,actor.role,'equipment','Вылазка повредила осадное орудие');
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка крайне успешна: '||action_roll);
      elsif action_roll+campaign.sortie_bonus>=80 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка удачна: '||action_roll);
      elsif action_roll+campaign.sortie_bonus>=50 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*5)::integer)),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка успешна: '||action_roll);
      else
        update fauxlore.siege_campaigns set defense_morale=greatest(0,defense_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка отбита: '||action_roll);
      end if;
    elsif body->>'side'='attacker' and body->>'action'='Начать подкоп' then
      update fauxlore.siege_campaigns set undermine_target=2+fort_level,undermine_progress=0,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Подкоп начат');
    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      if campaign.fort_level>2 then raise sqlstate '22023' using message='Поджог доступен для форта и крепостей 1–2 уровня'; end if;
      action_roll:=1+floor(random()*100)::integer;
      update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer-1)),updated_at=now() where id=siege_id_value;
      if action_roll>90 then update fauxlore.siege_campaigns set breaches=least(3,breaches+2),defense_morale=greatest(0,defense_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Стены подожжены: две бреши');
      elsif action_roll>50 then update fauxlore.siege_campaigns set breaches=least(3,breaches+1),defense_morale=greatest(0,defense_morale-3),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Стены подожжены: брешь');
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Поджог не удался'); end if;
    elsif body->>'side'='attacker' and body->>'action'='Отравить источники воды' then
      if not exists(select 1 from fauxlore.province_values pv join fauxlore.map_categories mc on mc.id=pv.category_id
        where pv.province_id=campaign.province_id and mc.layer='river' and mc.name='Река') then
        raise sqlstate '22023' using message='Для отравления воды нужна река'; end if;
      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-5),attack_supply=greatest(0,attack_supply-1),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'water','Источники воды отравлены');
    elsif body->>'side'='defender' and body->>'action'='Ночная вылазка' then
      action_roll:=1+floor(random()*100)::integer;
      update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3),
        defense_morale=case when action_roll<70 then greatest(0,defense_morale-2) else defense_morale end,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie',case when action_roll>=70 then 'Ночная вылазка удачна: снабжение атаки -3' else 'Ночная вылазка: потери 2% БД защиты' end);
    elsif body->>'side'='defender' and body->>'action'='Контрподкоп' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+campaign.counter_progress>=90 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0,counter_progress=0,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп успешен');
      else update fauxlore.siege_campaigns set counter_progress=counter_progress+5,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп не удался: '||action_roll||', накопление +5'); end if;
    elsif body->>'side'='defender' and body->>'action'='Усилить оборону' then
      update fauxlore.siege_campaigns set defense_morale=least(100,defense_morale+5),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'defense','Оборона усилена: БД +5');
    elsif body->>'side'='attacker' and body->>'action'='Укрепить лагерь' then
      update fauxlore.siege_campaigns set attack_morale=least(100,attack_morale+5),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'camp','Лагерь укреплён: БД +5');
    elsif body->>'side'='attacker' and body->>'action'='Закопать ров' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+campaign.ditch_progress>=85 then
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch','Ров закопан: '||action_roll);
      else
        update fauxlore.siege_campaigns set ditch_progress=ditch_progress+10,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch','Ров не закопан: '||action_roll||', накопление +10');
      end if;
      update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*4)::integer-1)),
        defense_morale=greatest(0,defense_morale-(1+floor(random()*2)::integer-1)),updated_at=now() where id=siege_id_value;
    elsif body->>'side'='attacker' and body->>'action'='Ограбить местных' then
      if campaign.burned then raise sqlstate '22023' using message='После выжигания окрестностей грабёж невозможен'; end if;
      if campaign.loot_count>=2 then raise sqlstate '22023' using message='Грабёж уже использован дважды'; end if;
      action_roll:=1+floor(random()*15)::integer;
      update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer)),loot_count=loot_count+1,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'forage','Фуражировка: снабжение +'||action_roll);
    elsif body->>'side'='attacker' and body->>'action'='Выжигание окрестностей' then
      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),burned=true,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');
    elsif body->>'side'='attacker' and body->>'action'='Децимация' then
      if campaign.attack_morale>=40 then raise sqlstate '22023' using message='Децимация доступна только при БД атаки ниже 40%'; end if;
      update fauxlore.siege_campaigns set attack_morale=least(100,attack_morale+15),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'decimation','Децимация: БД атаки +15');
    elsif body->>'side'='attacker' and body->>'action'='Заразить крепость' then
      if not exists(select 1 from fauxlore.siege_equipment where siege_id=siege_id_value and kind='trebuchet' and quantity>0) then
        raise sqlstate '22023' using message='Для заражения нужен требушет'; end if;
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>50 then
        update fauxlore.siege_campaigns set defense_infected=true,defense_supply=greatest(0,defense_supply-10),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Крепость заражена');
      elsif action_roll<10 then
        update fauxlore.siege_campaigns set attack_infected=true,attack_supply=greatest(0,attack_supply-10),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Лагерь заражён');
      else
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Заражение не удалось: '||action_roll);
      end if;
    elsif body->>'side'='attacker' and body->>'action'='Санитарные меры' then
      update fauxlore.siege_campaigns set attack_infected=false,attack_morale=greatest(0,attack_morale-3),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Санитарные меры: заражение снято');
    elsif body->>'side'='attacker' and body->>'action'='Починить осадные орудия' then
      if not exists(select 1 from fauxlore.siege_equipment where siege_id=siege_id_value and damaged>0) then
        raise sqlstate '22023' using message='Нет повреждённых орудий'; end if;
      update fauxlore.siege_equipment set quantity=quantity+1,damaged=damaged-1
        where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and damaged>0 limit 1);
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие починено');
    elsif body->>'side'='attacker' and body->>'action'='Расплавить стену фаерболами' then
      if campaign.mage_disabled then raise sqlstate '22023' using message='Маги уже поражены магической болезнью'; end if;
      if campaign.fireball_year=campaign.siege_year and campaign.fireball_count>=3 then
        raise sqlstate '22023' using message='Фаерболы уже использованы трижды в этом году'; end if;
      update fauxlore.siege_campaigns set fireball_year=campaign.siege_year,
        fireball_count=case when fireball_year=campaign.siege_year then fireball_count+1 else 1 end,updated_at=now()
        where id=siege_id_value;
      select coalesce(sum(u.quantity*case when c.name='Чистокровный маг' then 5 when c.name='Чаромаг' then 1 else 0 end),0)::integer
        into engine_bonus
        from fauxlore.military_formations f join fauxlore.military_formation_units u on u.formation_id=f.id
        join fauxlore.military_unit_catalog c on c.id=u.unit_id
        where f.id=any(campaign.attacker_formation_ids) and f.active;
      if engine_bonus=0 then raise sqlstate '22023' using message='Нужны чистокровные маги или чаромаги'; end if;
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+engine_bonus>=90 then
        update fauxlore.siege_campaigns set breaches=least(3,breaches+1),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Стена расплавлена: брешь');
      elsif action_roll<=10 then
        update fauxlore.siege_campaigns set mage_disabled=true where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Маги пострадали от магической болезни');
      else
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Фаерболы не расплавили стену: '||action_roll);
      end if;
    end if;
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^admin/sieges/[0-9]+/approve$' and method='POST' then
    if actor.role<>'admin' then raise sqlstate '42501' using message='Только судья'; end if;
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
    select * into month_row from fauxlore.siege_months where siege_id=siege_id_value and month_index=campaign.month_index for update;
    if found and month_row.judge_approved then raise sqlstate '22023' using message='Ход уже утверждён'; end if;
    approved_year:=campaign.siege_year; approved_month:=campaign.month_index;
    event_roll:=1+floor(random()*25)::integer;
    morale_roll:=1+floor(random()*100)::integer;
    attack_delta:=case when morale_roll<=10 then -15 when morale_roll<=20 then -10 when morale_roll<=30 then -5
      when morale_roll<=40 then -3 when morale_roll<=60 then 0 when morale_roll<=70 then 0 when morale_roll<=80 then 3
      when morale_roll<=90 then 5 else 10 end;
    defense_delta:=case when morale_roll<=10 then 10 when morale_roll<=20 then 5 when morale_roll<=30 then 3
      when morale_roll<=60 then 0 when morale_roll<=70 then -3 when morale_roll<=90 then -10 else -10 end;
    attack_loss:=0; defense_loss:=0; select s.attack_cost,s.defense_cost into attack_supply_delta,defense_supply_delta from fauxlore.siege_supply_cost(campaign.province_id) s;
    select coalesce(w.attacker_morale_delta,0),coalesce(w.defender_morale_delta,0),coalesce(w.attack_loss,0),coalesce(w.defense_loss,0)
      into weather_attack,weather_defense,weather_attack_loss,weather_defense_loss
      from fauxlore.siege_weather w
      where w.climate=campaign.climate and w.month_number=((campaign.start_month+approved_month-2)%12)+1;
    attack_delta:=attack_delta+coalesce(weather_attack,0); defense_delta:=defense_delta+coalesce(weather_defense,0);
    attack_loss:=attack_loss+coalesce(weather_attack_loss,0); defense_loss:=defense_loss+coalesce(weather_defense_loss,0);
    attack_loss:=attack_loss+case campaign.attack_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;
    defense_loss:=defense_loss+case campaign.defense_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;
    if campaign.attack_infected then attack_loss:=attack_loss+1; end if;
    if campaign.defense_infected then defense_loss:=defense_loss+1; end if;
    if event_roll=2 then attack_delta:=attack_delta-8; defense_delta:=defense_delta-4; end if;
    if event_roll=4 then defense_supply_delta:=defense_supply_delta+5; end if;
    if event_roll=6 then attack_supply_delta:=attack_supply_delta+5; end if;
    if event_roll=22 then attack_loss:=5; end if;
    if event_roll=24 then defense_loss:=5; end if;
    if event_roll=8 then attack_delta:=attack_delta+5; end if;
    if event_roll=10 then defense_delta:=defense_delta+5; end if;
    if event_roll=12 then attack_delta:=attack_delta-10; end if;
    if event_roll=14 then attack_delta:=attack_delta+10; end if;
    if event_roll=16 then
      action_roll:=1+floor(random()*4)::integer;
      if action_roll=1 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)) where id=siege_id_value;
      elsif action_roll=2 then update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3) where id=siege_id_value;
      elsif action_roll=3 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0 where id=siege_id_value;
      else update fauxlore.siege_campaigns set defense_morale=least(100,defense_morale+5) where id=siege_id_value; end if;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event','Страшный сон коменданта: случайное действие '||action_roll);
    elsif event_roll in (18,20,25) then
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event',
          case event_roll when 18 then 'Защитники могут совершить 2 действия' when 20 then 'Атакующие могут совершить 2 действия' else 'Ничего не произошло' end);
    end if;
    update fauxlore.siege_campaigns set
      attack_morale=greatest(0,least(100,attack_morale+attack_delta-attack_loss)),
      defense_morale=greatest(0,least(100,defense_morale+defense_delta-defense_loss)),
      attack_supply=greatest(0,attack_supply-attack_supply_delta),defense_supply=greatest(0,defense_supply-defense_supply_delta),
      attacker_actions_left=case when event_roll=8 then 0 when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=10 then 0 when event_roll=18 then 2 else 1 end,
      sortie_bonus=case when event_roll=8 then 20 else 0 end,assault_bonus=case when event_roll=10 then 15 else 0 end,
      month_index=case when month_index<12 then month_index+1 else 1 end,siege_year=case when month_index=12 then siege_year+1 else siege_year end,
      status=case when defense_morale+defense_delta-defense_loss<20 then 'captured'
        when attack_morale+attack_delta-attack_loss<30 then 'repelled' else status end,
      updated_at=now()
    where id=siege_id_value returning * into campaign;
    if campaign.undermine_target>0 then
      update fauxlore.siege_campaigns set undermine_progress=undermine_progress+1,updated_at=now()
        where id=siege_id_value returning * into campaign;
      if campaign.undermine_progress>=campaign.undermine_target then
        update fauxlore.siege_campaigns set breaches=least(3,breaches+1),undermine_target=0,undermine_progress=0,updated_at=now()
          where id=siege_id_value returning * into campaign;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
          values(siege_id_value,approved_month,actor.role,'undermine','Подкоп завершён: брешь');
      end if;
    end if;
    perform fauxlore.siege_apply_supply_penalty(siege_id_value);
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll,morale_roll,attack_loss,defense_loss,judge_approved,details)
      values(siege_id_value,approved_year,approved_month,event_roll,morale_roll,attack_loss,defense_loss,true,
        jsonb_build_object('attack_delta',attack_delta,'defense_delta',defense_delta,'attack_supply_delta',attack_supply_delta,'defense_supply_delta',defense_supply_delta))
      on conflict(siege_id,siege_year,month_index) do update set event_roll=excluded.event_roll,morale_roll=excluded.morale_roll,
        attack_loss=excluded.attack_loss,defense_loss=excluded.defense_loss,judge_approved=true,details=excluded.details;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,approved_month,'judge','month','Ход утверждён: событие '||event_roll||', БД '||morale_roll,
        jsonb_build_object('event_roll',event_roll,'morale_roll',morale_roll,'attack_delta',attack_delta,'defense_delta',defense_delta));
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  raise sqlstate 'P0002' using message='Метод API не найден';
end $function$;

do $cancel$
declare camp record;
begin
  for camp in select * from fauxlore.siege_campaigns where status in ('active','assault') for update loop
    if camp.reserved_prestige>0 then
      update fauxlore.state_profiles set prestige=prestige+camp.reserved_prestige where state_id=camp.attacker_state_id;
    end if;
    if camp.reserved_gold>0 then
      update fauxlore.state_treasuries set balance=balance+camp.reserved_gold,updated_at=now()
        where state_id=camp.attacker_state_id and estate='Корона';
    end if;
    update fauxlore.siege_campaigns set status='cancelled',updated_at=now() where id=camp.id;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(camp.id,camp.month_index,'admin','cancelled',
        'Осада отменена администратором; возвращено '||camp.reserved_prestige||' ОП и '||camp.reserved_gold||' G',
        jsonb_build_object('prestige',camp.reserved_prestige,'gold',camp.reserved_gold));
  end loop;
  insert into fauxlore._settings(key,value_json) values('sieges_locked',to_jsonb(true))
    on conflict(key) do update set value_json=excluded.value_json;
end $cancel$;

do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Осады приостановлены') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-12','2026.12.12.5','Осады приостановлены',
      'Текущие осады отменены, выделенные на них резервы возвращены. Новые осады игрокам временно недоступны; администратор может начинать их по-прежнему.','mechanics');
  end if;
end $seed$;

notify pgrst,'reload schema';
