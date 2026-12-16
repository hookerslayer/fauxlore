-- Проверка удвоения базовых затрат и базового лимита развития.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_cost_balance.sql
-- Скрипт работает в транзакции и завершается откатом, данные не меняются.
begin;

do $check$
declare
  v_default text;
  v_hire numeric;
  v_upkeep numeric;
  v_province integer;
  v_state integer;
  v_level integer;
  v_base numeric;
  v_expected numeric;
  v_actual numeric;
  v_mult numeric;
  v_mult_low numeric;
  v_mult_high numeric;
  v_mission_id bigint;
  v_mission_state integer;
  v_snapshot jsonb;
  v_admin uuid;
begin
  select column_default into v_default
  from information_schema.columns
  where table_schema='fauxlore' and table_name='state_profiles' and column_name='development_limit';
  if coalesce(v_default,'') not like '%2000%' then
    raise exception 'Базовый лимит развития по умолчанию не равен 2000: %',v_default;
  end if;

  select hire_cost,upkeep into v_hire,v_upkeep from fauxlore.military_unit_catalog where name='Копейщик' and active and state_id is null;
  if v_hire<>20 or v_upkeep<>2 then raise exception 'Копейщик: найм %, содержание %',v_hire,v_upkeep; end if;
  select hire_cost,upkeep into v_hire,v_upkeep from fauxlore.military_unit_catalog where name='Неф' and active and state_id is null;
  if v_hire<>4000 or v_upkeep<>400 then raise exception 'Неф: найм %, содержание %',v_hire,v_upkeep; end if;
  select hire_cost,upkeep into v_hire,v_upkeep from fauxlore.military_unit_catalog where name='Требушет' and active and state_id is null;
  if v_hire<>2000 or v_upkeep<>80 then raise exception 'Требушет: найм %, содержание %',v_hire,v_upkeep; end if;
  select hire_cost,upkeep into v_hire,v_upkeep from fauxlore.military_unit_catalog where name='Рыцарь' and active and state_id is null;
  if v_hire<>0 or v_upkeep<>48 then raise exception 'Рыцарь: найм %, содержание %',v_hire,v_upkeep; end if;

  -- Содержание форта/крепости по уровням и бесплатный форт III уровня.
  select v.province_id,v.category_id into v_province,v_state
  from fauxlore.province_values v join fauxlore.provinces p on p.id=v.province_id and p.kind='land'
  where v.layer='states' and not exists(select 1 from fauxlore.garrison_sites g where g.province_id=v.province_id)
  order by v.province_id limit 1;
  if v_province is null then raise exception 'Не найдена провинция без гарнизона'; end if;
  update fauxlore.provinces set province_type='Городская' where id=v_province;
  update fauxlore.state_profiles set corruption=.2,crime=.2 where state_id=v_state;
  insert into fauxlore.garrison_sites(province_id,state_id,fort_level,wall_level,free_fort,free_wall)
    values(v_province,v_state,1,0,false,false);
  v_mult:=fauxlore.state_cost_multiplier(v_state);
  for v_level in 1..4 loop
    update fauxlore.garrison_sites set fort_level=v_level,free_fort=false,wall_level=0,free_wall=false where province_id=v_province;
    v_base:=case v_level when 1 then 400 when 2 then 800 when 3 then 1200 when 4 then 1600 end;
    v_expected:=floor(v_base*(1+fauxlore.state_permanent_modifier_total(v_state,array['fortification_upkeep'],v_province,null))*v_mult);
    v_actual:=fauxlore.garrison_site_upkeep(v_province);
    if v_actual<>v_expected then
      raise exception 'Содержание форта/крепости уровня % = %, ожидалось %',v_level,v_actual,v_expected;
    end if;
  end loop;
  update fauxlore.garrison_sites set fort_level=3,free_fort=true,wall_level=0,free_wall=false where province_id=v_province;
  if fauxlore.garrison_site_upkeep(v_province)<>0 then
    raise exception 'Бесплатный форт III уровня всё ещё требует платы: %',fauxlore.garrison_site_upkeep(v_province);
  end if;

  -- Содержание колонии и влияние преступности/коррупции.
  select id,state_id into v_mission_id,v_mission_state
  from fauxlore.colonization_missions where status='active' order by id limit 1;
  if v_mission_id is null then raise exception 'Нет активной колонии для проверки содержания'; end if;

  select a.auth_user_id into v_admin
  from fauxlore.accounts a
  join auth.users u on u.id=a.auth_user_id and u.email_confirmed_at is not null
  join auth.identities i on i.user_id=u.id and i.provider='google'
    and i.identity_data->>'email_verified'='true' and coalesce(i.identity_data->>'sub','')<>''
  where a.role='admin' limit 1;
  if v_admin is null then raise exception 'Нет подтверждённого администратора для проверки колонии'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);

  update fauxlore.state_profiles set corruption=.02,crime=.02 where state_id=v_mission_state;
  v_mult_low:=fauxlore.state_cost_multiplier(v_mission_state);
  update fauxlore.state_profiles set corruption=.2,crime=.2 where state_id=v_mission_state;
  v_mult_high:=fauxlore.state_cost_multiplier(v_mission_state);
  if v_mult_high<=v_mult_low then
    raise exception 'Преступность и коррупция не меняют множитель содержания колонии: % -> %',v_mult_low,v_mult_high;
  end if;

  v_snapshot:=fauxlore.colonization_api('snapshot',v_mission_state,'{}'::jsonb);
  select (m->>'upkeep_per_turn')::numeric into v_actual
  from jsonb_array_elements(v_snapshot->'missions') m
  where (m->>'id')::bigint=v_mission_id;
  v_expected:=floor(2000*v_mult_high);
  if v_actual is null or v_actual<>v_expected then
    raise exception 'Содержание колонии = %, ожидалось % (множитель %)',v_actual,v_expected,v_mult_high;
  end if;

  if position('floor(2000*fauxlore.state_cost_multiplier(m.state_id))' in pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure))=0 then
    raise exception 'Списание содержания колонии при смене хода не использует удвоенную базу 2000';
  end if;

  raise notice 'Cost balance checks passed: unit costs, fort levels, colony upkeep %, multiplier %',v_actual,v_mult_high;
end $check$;

rollback;
