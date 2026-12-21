-- Guard лимита ОП: один серверный расчёт, модификатор, ограничение престижа
-- и поля прогноза/индикаторов. Выполняется в транзакции с откатом.
begin;

do $check$
declare
  st integer;
  city_count integer;
  base_limit integer;
  limit_value integer;
  province_id_value integer;
  old_class text;
  f jsonb;
  ind jsonb;
  admin_uid uuid;
  snapshot jsonb;
  definition_index integer;
  assignment jsonb;
  assignment_id bigint;
begin
  if not exists(
    select 1 from fauxlore.permanent_modifier_definitions
    where source_kind='constructor' and source_key='Назначение'
      and modifier_key='prestige_limit_flat' and effect='Лимит ОП'
      and unit='ОП' and scope='Государство' and condition_text='') then
    raise exception 'Нет определения модификатора «Лимит ОП»';
  end if;

  if position('prestige_limit_flat' in
      pg_get_functiondef('fauxlore.admin_modifiers_api(text,jsonb)'::regprocedure))=0 then
    raise exception 'Конструктор модификаторов не знает prestige_limit_flat';
  end if;
  if position('prestige_limit' in
      pg_get_functiondef('fauxlore.estate_tax_rates_api(text,text,jsonb,uuid)'::regprocedure))=0
    or position('prestige_limit' in
      pg_get_functiondef('fauxlore.state_tax_rates_api(text,text,jsonb,uuid)'::regprocedure))=0 then
    raise exception 'Обзор не получает prestige_limit от API';
  end if;

  select owner.category_id into st
  from fauxlore.province_values owner
  join fauxlore.provinces p on p.id=owner.province_id and p.kind='land'
  where owner.layer='states'
  group by owner.category_id
  having count(*) filter (where p.province_class in ('Город','Столица')) > 0
     and count(*) filter (where p.province_class not in ('Город','Столица')) > 0
  order by owner.category_id limit 1;
  if st is null then raise exception 'Нужно государство с городом и негородской провинцией'; end if;

  if exists(select 1 from fauxlore.admin_modifier_assignments
      where state_id=st and modifier_key='prestige_limit_flat') then
    raise exception 'У тестового государства уже есть назначенный лимит ОП';
  end if;

  select count(*) into city_count
  from fauxlore.provinces p
  join fauxlore.province_values owner
    on owner.province_id=p.id and owner.layer='states'
  where owner.category_id=st and p.kind='land'
    and p.province_class in ('Город','Столица');
  base_limit := 15 + 10*city_count;
  limit_value := fauxlore.state_prestige_limit(st);
  if limit_value<>base_limit then
    raise exception 'Базовый лимит ОП % <> % (городов %)',limit_value,base_limit,city_count;
  end if;
  if fauxlore.state_prestige(st)<>least(coalesce(
      (select prestige from fauxlore.state_profiles where state_id=st),0),base_limit) then
    raise exception 'state_prestige не совпадает с минимумом престижа и лимита';
  end if;

  select a.auth_user_id into admin_uid
  from fauxlore.accounts a
  where a.role='admin' and a.auth_user_id is not null order by a.id limit 1;
  if admin_uid is null then raise exception 'Нет администратора для проверки конструктора'; end if;
  perform set_config('request.jwt.claim.sub',admin_uid::text,true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',admin_uid,'role','authenticated')::text,true);
  snapshot:=fauxlore.admin_modifiers_api('snapshot','{}'::jsonb);
  select ord-1 into definition_index
  from jsonb_array_elements(snapshot->'definitions') with ordinality as t(value,ord)
  where value->>'key'='prestige_limit_flat' limit 1;
  if definition_index is null then
    raise exception 'Конструктор модификаторов не показывает «Лимит ОП»';
  end if;
  assignment:=fauxlore.admin_modifiers_api('assign',jsonb_build_object(
    'state_id',st,'target_kind','state','scope','state',
    'definition_index',definition_index,'definition_key','prestige_limit_flat',
    'value',7,'source','Проверка лимита ОП'));
  assignment_id:=(assignment->>'id')::bigint;

  if fauxlore.state_prestige_limit(st)<>base_limit+7 then
    raise exception 'Модификатор «Лимит ОП» +7 не изменил лимит: %',fauxlore.state_prestige_limit(st);
  end if;

  update fauxlore.state_profiles set prestige=base_limit+50 where state_id=st;
  if (select prestige from fauxlore.state_profiles where state_id=st)<>base_limit+7 then
    raise exception 'Престиж не ограничен лимитом при доходе сверх предела';
  end if;

  f:=fauxlore.state_finance_forecast(st);
  if (f->>'prestige_limit')::integer<>base_limit+7
    or (f->>'current_prestige')::numeric<>base_limit+7
    or (f->>'next_prestige')::numeric
      <> least(base_limit+7,(f->>'current_prestige')::numeric+(f->>'prestige_saldo')::numeric)
    or (f->>'next_prestige')::numeric>base_limit+7 then
    raise exception 'Финансовый прогноз не учитывает лимит ОП: %',f;
  end if;

  ind:=fauxlore.state_indicators(st);
  if (ind->>'prestige_limit')::integer<>base_limit+7
    or (ind->>'prestige')::numeric<>(select prestige from fauxlore.state_profiles where state_id=st) then
    raise exception 'Индикаторы не отдают лимит и действующий престиж';
  end if;

  update fauxlore.admin_modifier_assignments set value=-1000
    where state_id=st and modifier_key='prestige_limit_flat';
  if fauxlore.state_prestige_limit(st)<>0
    or (select prestige from fauxlore.state_profiles where state_id=st)<>0 then
    raise exception 'Отрицательный модификатор не опустил лимит и престиж до нуля: % / %',
      fauxlore.state_prestige_limit(st),
      (select prestige from fauxlore.state_profiles where state_id=st);
  end if;

  assignment:=fauxlore.admin_modifiers_api('delete',jsonb_build_object('modifier_id',assignment_id));
  if fauxlore.state_prestige_limit(st)<>base_limit
    or (select prestige from fauxlore.state_profiles where state_id=st)<>0 then
    raise exception 'Снятие модификатора не вернуло базовый лимит';
  end if;

  select p.id,p.province_class into province_id_value,old_class
  from fauxlore.provinces p
  join fauxlore.province_values owner
    on owner.province_id=p.id and owner.layer='states'
  where owner.category_id=st and p.kind='land'
    and p.province_class not in ('Город','Столица')
  order by p.id limit 1;
  update fauxlore.provinces set province_class='Город' where id=province_id_value;
  if fauxlore.state_prestige_limit(st)<>base_limit+10 then
    raise exception 'Новая городская провинция не дала +10 к лимиту: %',fauxlore.state_prestige_limit(st);
  end if;
  update fauxlore.state_profiles set prestige=base_limit+10 where state_id=st;
  update fauxlore.state_profiles set prestige=prestige+1 where state_id=st;
  if (select prestige from fauxlore.state_profiles where state_id=st)<>base_limit+10 then
    raise exception 'Доход сверх лимита после роста городов не ограничен';
  end if;
  update fauxlore.provinces set province_class=old_class where id=province_id_value;
  if fauxlore.state_prestige_limit(st)<>base_limit
    or (select prestige from fauxlore.state_profiles where state_id=st)<>base_limit then
    raise exception 'Потеря городской провинции не урезала престиж до нового лимита';
  end if;

  raise notice 'Prestige limit checks passed (state %, base limit %)',st,base_limit;
end $check$;

rollback;
