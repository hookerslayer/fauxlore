-- Registration settings: the starting province count, treasury and prestige are
-- stored in _settings and used by the application API and connectivity check.
begin;

select set_config('test.admin_id',(select auth_user_id::text from fauxlore.accounts where role='admin' limit 1),true);
select set_config('test.player_id',(select auth_user_id::text from fauxlore.accounts where id=(select min(id) from fauxlore.accounts where role='player' and auth_user_id is not null)),true);
select set_config('test.principles',(select a.principles::text from fauxlore.state_applications a order by a.id desc limit 1),true);
select set_config('test.race',(select id::text from fauxlore.map_categories where layer='races' limit 1),true);
select set_config('test.religion',(select id::text from fauxlore.map_categories where layer='religions' limit 1),true);

do $check$
declare s jsonb; definition text; constraint_definition text; bad integer;
begin
  s:=fauxlore.registration_settings();
  if (s->>'province_limit')::integer not between 1 and 100 then raise exception 'Bad province limit: %',s; end if;
  if (s->>'treasury')::numeric<0 or (s->>'prestige')::numeric<0 then raise exception 'Bad starting values: %',s; end if;

  select pg_get_constraintdef(oid) into constraint_definition
  from pg_constraint
  where conrelid='fauxlore.state_applications'::regclass
    and conname='state_applications_province_ids_check';
  if constraint_definition is null or position('cardinality(province_ids)' in constraint_definition)=0 then
    raise exception 'Application province constraint is missing';
  end if;

  definition:=pg_get_functiondef('fauxlore.registration_api(text,text,jsonb,uuid)'::regprocedure);
  if position('limit_value' in definition)=0 then raise exception 'Registration API does not use the configured limit'; end if;
  if position('десять' in definition)>0 then raise exception 'Registration API still mentions ten provinces'; end if;

  definition:=pg_get_functiondef('fauxlore.validate_state_application_connectivity()'::regprocedure);
  if position('registration_settings' in definition)=0 then raise exception 'Connectivity does not use registration settings'; end if;

  select count(*) into bad
  from fauxlore.state_applications
  where status='Принято' and cardinality(province_ids)<>5;
  if bad>0 then raise exception 'Historical accepted applications changed: %', bad; end if;
end $check$;

set local role authenticated;

-- Settings round trip and dynamic province count check.
do $check$
declare s jsonb; body jsonb;
begin
  perform set_config('request.jwt.claim.sub',current_setting('test.admin_id'),true);
  s:=fauxlore.registration_api('admin/registration/settings','PATCH',
    '{"province_limit":7,"treasury":12345,"prestige":3}'::jsonb,gen_random_uuid());
  if (s->>'province_limit')::integer<>7 or (s->>'treasury')::numeric<>12345 or (s->>'prestige')::numeric<>3 then
    raise exception 'PATCH did not save settings: %',s; end if;
  perform set_config('request.jwt.claim.sub',current_setting('test.player_id'),true);
  s:=fauxlore.registration_api('registration/settings','GET','{}'::jsonb,null);
  if (s->>'province_limit')::integer<>7 then raise exception 'Player GET returned %',s; end if;

  body:=jsonb_build_object(
    'state_name','Проверка настроек','state_color','#112233','principles',current_setting('test.principles')::jsonb,
    'ruler_name','Тест','ruler_gender','Мужской','ruler_title','Князь','ruler_age',40,
    'race_id',current_setting('test.race')::integer,'religion_id',current_setting('test.religion')::integer,
    'history',repeat('а',1600),'province_ids',(select jsonb_agg(i) from generate_series(1,6) i),
    'capital_province_id',1,'capital_x',0,'capital_y',0,'capital_name','Тест',
    'emblem_data','data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    'rules_acknowledged',true);
  begin
    perform fauxlore.registration_api('my/applications','POST',body,gen_random_uuid());
    raise exception 'Expected province count failure';
  exception when sqlstate '22023' then
    if sqlerrm not like '%7%' then raise exception 'Unexpected message: %',sqlerrm; end if;
  end;
  raise notice 'Registration settings checks passed';
end $check$;

rollback;
