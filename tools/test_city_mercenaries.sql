-- Городские наёмники Горожан: формула бюджета, составы, лимит рекрутов,
-- доступ по владению, наём, оплата и расформирование.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_city_mercenaries.sql
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $test$
declare
  v_state integer;
  v_city integer;
  v_uid uuid;
  v_year integer;
  v_turn integer;
  v_band integer;
  v_recruits integer;
  v_before jsonb;
  v_after jsonb;
  v_budget jsonb;
  v_snap jsonb;
  v_summary jsonb;
  v_result jsonb;
  v_company record;
  v_other_name text;
  v_cost numeric;
  v_price numeric;
  v_formation_id bigint;
  v_crown_before numeric;
  v_burgher_before numeric;
  v_crown_after numeric;
  v_burgher_after numeric;
  v_total_before numeric;
  v_total_after numeric;
  v_ledger_sum numeric;
  v_bad integer;
begin
  -- Государство с владельцем и достаточной казной Горожан для расчётного теста.
  select s.state_id,a.auth_user_id into v_state,v_uid
  from fauxlore.state_treasuries s
  join fauxlore.account_states ast on ast.state_id=s.state_id and ast.layer='states'
  join fauxlore.accounts a on a.id=ast.account_id and a.auth_user_id is not null
  where s.estate='Горожане'
    and exists(
      select 1 from fauxlore.provinces p
      join fauxlore.province_values pv on pv.province_id=p.id and pv.layer='states' and pv.category_id=s.state_id
      join fauxlore.map_markers m on m.province_id=p.id and m.type in ('city','capital')
      where p.kind='land' and not fauxlore.city_mercenary_is_occupied(p.id)
    )
    and (
      select count(distinct p.id) from fauxlore.provinces p
      join fauxlore.province_values pv on pv.province_id=p.id and pv.layer='states' and pv.category_id=s.state_id
      join fauxlore.map_markers m on m.province_id=p.id and m.type in ('city','capital')
      where p.kind='land' and not fauxlore.city_mercenary_is_occupied(p.id)
    )=1
  order by s.balance desc,s.state_id,a.id
  limit 1;
  if v_state is null then raise exception 'Нет государства с владельцем и городом для проверки городских наёмников'; end if;
  select p.id into v_city
  from fauxlore.provinces p
  join fauxlore.province_values pv on pv.province_id=p.id and pv.layer='states' and pv.category_id=v_state
  join fauxlore.map_markers m on m.province_id=p.id and m.type in ('city','capital')
  where p.kind='land' and not fauxlore.city_mercenary_is_occupied(p.id)
  order by p.population desc,p.id
  limit 1;
  select year,turn into v_year,v_turn from fauxlore.game_calendar where singleton;
  select name into v_other_name from fauxlore.map_categories
    where layer='states' and id<>v_state order by id limit 1;
  v_band:=fauxlore.city_mercenary_band_size(v_city);
  if v_band<>greatest(1,floor((select population from fauxlore.provinces where id=v_city)::numeric/15.0)) then
    raise exception 'Базовая партия отряда не равна население/15';
  end if;
  if v_other_name is null then raise exception 'Нет второго государства для проверки оккупации'; end if;

  -- 1. Бюджет: половина обычного свободного дохода, без платежей нанимателей.
  v_budget:=fauxlore.city_mercenary_capacity_from_parts(
    '{"Горожане":1000}'::jsonb,
    '{"zone_income_by_estate":{"Горожане":200},"adjusted_estate_income":{"Горожане":100}}'::jsonb,
    '{"garrison_by_estate":{"Горожане":100},"militia_by_estate":{"Горожане":50},"city_mercenary_income":999999}'::jsonb
  );
  if (v_budget->>'ordinary_income')::numeric<>1300
    or (v_budget->>'ordinary_expense')::numeric<>150
    or (v_budget->>'free_income')::numeric<>1150
    or (v_budget->>'capacity_limit')::numeric<>575 then
    raise exception 'Неверный бюджет городского найма: %',v_budget;
  end if;
  if abs(fauxlore.city_mercenary_loyalty_multiplier(50)-1.70)>0.000001
    or abs(fauxlore.city_mercenary_loyalty_multiplier(70)-1.50)>0.000001
    or abs(fauxlore.city_mercenary_loyalty_multiplier(90)-1.30)>0.000001
    or abs(fauxlore.city_mercenary_loyalty_multiplier(100)-1.10)>0.000001 then
    raise exception 'Неверная зависимость цены от лояльности';
  end if;

  -- 2. Раса и религия меняют допустимые типы частей.
  if exists(select 1 from fauxlore.city_mercenary_unit_weights('Дварфы','Правоверие','land')
      where unit_name in ('Всадник','Конный сержант','Конный лучник')) then
    raise exception 'У дварфов появилась кавалерия в городских наёмниках';
  end if;
  if not exists(select 1 from fauxlore.city_mercenary_unit_weights('Эльфы','Атомизм','land')
      where unit_name='Лучник' and weight>0) then
    raise exception 'Эльфы-атомисты потеряли лучников';
  end if;
  if not exists(select 1 from fauxlore.city_mercenary_unit_weights('Зверолюди','Витализм','land')
      where unit_name='Всадник' and weight>0) then
    raise exception 'Зверолюди-виталисты потеряли конницу';
  end if;
  if not exists(select 1 from fauxlore.city_mercenary_unit_weights('Люди','Стратерианство','land')
      where unit_name='Пищальник' and weight>0) then
    raise exception 'Люди потеряли пороховую пехоту';
  end if;

  -- 3. Изолируем тестовое государство внутри транзакции.
  select recruits into v_recruits from fauxlore.state_profiles where state_id=v_state;
  update fauxlore.military_formations f set active=false
    where f.id in (select c.formation_id from fauxlore.city_mercenary_companies c
      where c.state_id=v_state and c.formation_id is not null);
  delete from fauxlore.city_mercenary_ledger where state_id=v_state;
  delete from fauxlore.city_mercenary_companies where state_id=v_state;
  delete from fauxlore.city_mercenary_state_budget where state_id=v_state;

  insert into fauxlore.city_mercenary_state_budget(state_id,ordinary_income,ordinary_expense,
      free_income,capacity_limit,recruit_limit,refreshed_year,refreshed_turn)
    values(v_state,1000,0,1000,0,v_band,v_year,v_turn);
  v_result:=fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);
  if (v_result->>'created')::integer<>0 then
    raise exception 'При нулевом бюджете появились городские наёмники';
  end if;
  update fauxlore.city_mercenary_state_budget set capacity_limit=1000000000 where state_id=v_state;
  v_result:=fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);
  if (v_result->>'created')::integer<1 then
    raise exception 'При достаточном бюджете городские наёмники не сформированы';
  end if;
  if (select recruits from fauxlore.state_profiles where state_id=v_state)<>v_recruits then
    raise exception 'Формирование городских наёмников изменило пул рекрутов государства';
  end if;

  v_snap:=fauxlore.city_mercenary_snapshot(v_state);
  if jsonb_array_length(v_snap->'companies')<1 then
    raise exception 'Снимок не показал сформированный городской отряд';
  end if;
  if (v_snap->>'headcount')::numeric>v_band then
    raise exception 'Суммарная численность городских наёмников превысила лимит рекрутов';
  end if;
  select coalesce(sum(amount),0) into v_ledger_sum
  from fauxlore.city_mercenary_ledger
  where state_id=v_state and year=v_year and turn=v_turn and kind='formation';
  if v_ledger_sum<=0 then raise exception 'Формирование отряда не списало средства Горожан'; end if;
  if not exists(select 1 from fauxlore.city_mercenary_companies
      where state_id=v_state and status='offered' and city_province_id=v_city) then
    raise exception 'Отряд сформирован не в выбранном городе';
  end if;
  if not exists(
    select 1 from fauxlore.city_mercenary_companies c
    join jsonb_to_recordset(c.composition) as x(unit_id bigint,quantity integer) on true
    where c.state_id=v_state and c.status='offered' and x.quantity>0
  ) then raise exception 'Состав городского отряда пуст'; end if;

  -- 4. При оккупации свободные отряды снимаются, оккупант их не получает.
  update fauxlore.provinces set occupation=v_other_name where id=v_city;
  perform fauxlore.city_mercenary_reconcile_all();
  v_snap:=fauxlore.city_mercenary_snapshot(v_state);
  if exists(select 1 from jsonb_array_elements(v_snap->'companies') e
      where e->>'status' in ('offered','hired')) then
    raise exception 'Оккупированный город продолжил предлагать или сохранять городских наёмников';
  end if;
  v_result:=fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);
  if (v_result->>'created')::integer<>0 then
    raise exception 'Оккупированный город сформировал новых наёмников';
  end if;
  update fauxlore.provinces set occupation=null where id=v_city;
  v_result:=fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);
  if (v_result->>'created')::integer<1 then
    raise exception 'После освобождения города новые наёмники не сформированы';
  end if;

  -- 5. Превышение лимита рекрутов расформировывает сначала свободные отряды.
  update fauxlore.city_mercenary_state_budget set recruit_limit=0 where state_id=v_state;
  perform fauxlore.city_mercenary_enforce_recruit_limit(v_state,v_year,v_turn);
  if exists(select 1 from fauxlore.city_mercenary_companies
      where state_id=v_state and status in ('offered','hired')) then
    raise exception 'Превышение лимита рекрутов не расформировало городские отряды';
  end if;
  update fauxlore.city_mercenary_state_budget set recruit_limit=v_band where state_id=v_state;
  perform fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);

  -- 6. Наём доступен владельцу, платит Корона, получают Горожане, рекруты не тратятся.
  select * into v_company from fauxlore.city_mercenary_companies
    where state_id=v_state and status='offered' order by id limit 1;
  if v_company.id is null then raise exception 'Нет свободного отряда для проверки найма'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',v_uid::text)::text,true);
  v_snap:=fauxlore.city_mercenary_api('snapshot',v_state,'{}'::jsonb);
  if not exists(select 1 from jsonb_array_elements(v_snap->'companies') e
      where (e->>'id')::bigint=v_company.id and e->>'can_hire'='true') then
    raise exception 'Владелец не может нанять доступный городской отряд';
  end if;
  v_price:=fauxlore.city_mercenary_company_price(v_company.id);
  if v_price<=fauxlore.city_mercenary_company_cost(v_company.id) then
    raise exception 'Цена найма не выше себестоимости';
  end if;
  select balance into v_crown_before from fauxlore.state_treasuries where state_id=v_state and estate='Корона';
  select balance into v_burgher_before from fauxlore.state_treasuries where state_id=v_state and estate='Горожане';
  v_total_before:=v_crown_before+v_burgher_before;
  v_result:=fauxlore.city_mercenary_api('hire',v_state,jsonb_build_object('company_id',v_company.id));
  v_formation_id:=(v_result->>'formation_id')::bigint;
  if v_formation_id is null then raise exception 'Наём не создал формирование'; end if;
  select balance into v_crown_after from fauxlore.state_treasuries where state_id=v_state and estate='Корона';
  select balance into v_burgher_after from fauxlore.state_treasuries where state_id=v_state and estate='Горожане';
  if v_crown_after<>v_crown_before-v_price or v_burgher_after<>v_burgher_before+v_price then
    raise exception 'Платёж за наём не перешёл из Казны в казну Горожан';
  end if;
  if v_crown_after+v_burgher_after<>v_total_before then
    raise exception 'Наём изменил общую сумму казен Гражданских казен государства';
  end if;
  if not exists(select 1 from fauxlore.military_formations
      where id=v_formation_id and state_id=v_state and kind='mercenary' and domain=v_company.domain
        and active and leader_id is null) then
    raise exception 'Нанятый городской отряд имеет неверные признаки формирования';
  end if;
  if (select recruits from fauxlore.state_profiles where state_id=v_state)<>v_recruits then
    raise exception 'Наём городского отряда израсходовал рекрутов государства';
  end if;

  -- 7. Уже нанятый отряд остаётся у владельца при оккупации города.
  update fauxlore.provinces set occupation=v_other_name where id=v_city;
  perform fauxlore.city_mercenary_reconcile_all();
  v_snap:=fauxlore.city_mercenary_snapshot(v_state);
  if not exists(select 1 from jsonb_array_elements(v_snap->'companies') e
      where (e->>'id')::bigint=v_company.id and e->>'status'='hired') then
    raise exception 'Оккупация сняла уже нанятый у законного владельца отряд';
  end if;
  v_result:=fauxlore.city_mercenary_generate_for_state(v_state,v_year,v_turn);
  if (v_result->>'created')::integer<>0 then
    raise exception 'Оккупированный город выставил новый отряд после найма';
  end if;
  update fauxlore.provinces set occupation=null where id=v_city;

  -- 8. Содержание равно цене найма и переходит Горянам; неоплата распускает отряд.
  v_summary:=fauxlore.city_mercenary_state_summary(v_state);
  if (v_summary->>'upkeep')::numeric<>v_price then
    raise exception 'Содержание нанятого отряда не равно цене найма: % вместо %',v_summary->>'upkeep',v_price;
  end if;
  select balance into v_crown_before from fauxlore.state_treasuries where state_id=v_state and estate='Корона';
  select balance into v_burgher_before from fauxlore.state_treasuries where state_id=v_state and estate='Горожане';
  v_result:=fauxlore.city_mercenary_settle_state(v_state,v_year,v_turn);
  if (v_result->>'upkeep')::numeric<>v_price then
    raise exception 'Платёж содержания не совпал с ценой найма';
  end if;
  select balance into v_crown_after from fauxlore.state_treasuries where state_id=v_state and estate='Корона';
  select balance into v_burgher_after from fauxlore.state_treasuries where state_id=v_state and estate='Горожане';
  if v_crown_after<>v_crown_before-v_price or v_burgher_after<>v_burgher_before+v_price then
    raise exception 'Содержание городского наёмника не перешло в казну Горожан';
  end if;
  if not exists(select 1 from fauxlore.city_mercenary_companies
      where id=v_company.id and status='hired') then
    raise exception 'Оплаченный городской отряд расформирован';
  end if;
  update fauxlore.state_treasuries set balance=0
    where state_id=v_state and estate='Корона';
  perform fauxlore.city_mercenary_settle_state(v_state,v_year,v_turn);
  if exists(select 1 from fauxlore.city_mercenary_companies where id=v_company.id and status='hired')
    or exists(select 1 from fauxlore.military_formations where id=v_formation_id and active) then
    raise exception 'Неоплаченный городской отряд не расформирован';
  end if;

  raise notice 'City mercenaries contract passed for state %, city %, band %',v_state,v_city,v_band;
end
$test$;

rollback;
