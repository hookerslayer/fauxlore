-- Проверяет единовременные потери населения: доступ администратора и судьи,
-- точное пропорциональное распределение по провинциям, историю и запрет
-- списать больше, чем есть у государства. Только транзакция с откатом.
begin;

do $test$
declare
  admin_id bigint;
  admin_uid uuid;
  sample_state integer;
  fixture_ids integer[];
  total_before bigint;
  total_after bigint;
  data_before text;
  data_after text;
  max_event_id bigint;
  audit_count integer;
  audit_map jsonb;
  result jsonb;
  rejected boolean;
  judge_id bigint;
  judge_uid uuid;
  judge_snapshot jsonb;
  judge_state integer;
  foreign_state integer;
  expected_judge_states integer;
  before_state bigint;
  after_state bigint;
  definition text;
  i integer;
  pop_after integer;
begin
  select a.id,a.auth_user_id into admin_id,admin_uid
  from fauxlore.accounts a
  where a.role='admin' and a.auth_user_id is not null
  order by a.id limit 1;
  if admin_id is null or admin_uid is null then
    raise exception 'Нет администратора с подтверждённым входом';
  end if;

  select v.category_id into sample_state
  from fauxlore.province_values v
  join fauxlore.provinces p on p.id=v.province_id and p.kind='land'
  where v.layer='states'
  group by v.category_id
  having count(*)>=3
  order by count(*) desc,v.category_id
  limit 1;
  if sample_state is null then raise exception 'Нет государства с тремя сухопутными провинциями'; end if;

  perform set_config('request.jwt.claim.sub',admin_uid::text,true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',admin_uid,'role','authenticated')::text,true);

  -- Детерминированная выборка: 600 жителей, из них 100/200/300 в трёх
  -- провинциях. Остальные провинции государства обнуляются только в этой
  -- транзакции и откатываются вместе с проверкой.
  with ranked as (
    select p.id,row_number() over(order by p.id) rn
    from fauxlore.province_values v
    join fauxlore.provinces p on p.id=v.province_id and p.kind='land'
    where v.layer='states' and v.category_id=sample_state
  )
  update fauxlore.provinces p
  set population=case ranked.rn when 1 then 100 when 2 then 200 when 3 then 300 else 0 end
  from ranked where p.id=ranked.id;

  select array_agg(p.id order by p.id) into fixture_ids
  from (
    select p.id
    from fauxlore.province_values v
    join fauxlore.provinces p on p.id=v.province_id and p.kind='land'
    where v.layer='states' and v.category_id=sample_state
    order by p.id limit 3
  ) p;

  select coalesce((fauxlore.state_land_totals(sample_state)->>'population')::bigint,0)
    into total_before;
  if total_before<>600 then raise exception 'Не удалось подготовить население: %',total_before; end if;

  result:=fauxlore.state_population_loss_api('snapshot',null,0);
  if not exists(
    select 1 from jsonb_array_elements(result) e
    where (e->>'id')::integer=sample_state and (e->>'population')::bigint=600
  ) then
    raise exception 'Снимок потерь не показал подготовленное население';
  end if;

  select coalesce(max(id),0) into max_event_id from fauxlore.instant_modifier_events;
  select value_json#>>'{}' into data_before from fauxlore._settings where key='data_revision';

  result:=fauxlore.state_population_loss_api('loss',sample_state,10);
  if coalesce((result->>'loss')::bigint,0)<>10
     or coalesce((result->>'population_before')::bigint,0)<>600
     or coalesce((result->>'population_after')::bigint,0)<>590
     or coalesce((result->>'provinces_affected')::integer,0)<>3 then
    raise exception 'Неверный итог потерь: %',result;
  end if;

  -- 10 жителей при населении 600: доли 100/200/300 получают 2/3/5
  -- (наибольший остаток у провинции со 100 жителями).
  for i in 1..3 loop
    select p.population into pop_after from fauxlore.provinces p where p.id=fixture_ids[i];
    if pop_after<>(array[98,197,295])[i] then
      raise exception 'Провинция % получила % жителей вместо %',fixture_ids[i],pop_after,(array[98,197,295])[i];
    end if;
  end loop;

  select coalesce((fauxlore.state_land_totals(sample_state)->>'population')::bigint,0)
    into total_after;
  if total_after<>590 then raise exception 'Население государства % вместо 590',total_after; end if;

  select count(*),coalesce(jsonb_object_agg(province_id::text,value),'{}'::jsonb)
    into audit_count,audit_map
  from fauxlore.instant_modifier_events
  where state_id=sample_state and id>max_event_id and source='Потери' and effect_key='population';
  if audit_count<>3
     or audit_map->>(fixture_ids[1]::text) is distinct from '-2'
     or audit_map->>(fixture_ids[2]::text) is distinct from '-3'
     or audit_map->>(fixture_ids[3]::text) is distinct from '-5' then
    raise exception 'История потерь не совпала с распределением: % / %',audit_count,audit_map;
  end if;

  select value_json#>>'{}' into data_after from fauxlore._settings where key='data_revision';
  if data_after::bigint<>data_before::bigint+1 then
    raise exception 'Ревизия данных не увеличилась: % -> %',data_before,data_after;
  end if;

  rejected:=false;
  begin
    perform fauxlore.state_population_loss_api('loss',sample_state,0);
  exception when sqlstate '22023' then
    rejected:=true;
  end;
  if not rejected then raise exception 'Нулевые потери не отклонены'; end if;

  rejected:=false;
  begin
    perform fauxlore.state_population_loss_api('loss',sample_state,1000000);
  exception when sqlstate '22023' then
    rejected:=true;
  end;
  if not rejected then raise exception 'Потери больше населения не отклонены'; end if;

  definition:=pg_get_functiondef('fauxlore.state_population_loss_api(text,integer,bigint)'::regprocedure);
  if position('judge_can_review(actor.id,target_state)' in definition)=0 then
    raise exception 'В применении потерь нет проверки доступа судьи к государству';
  end if;
  if position('state_land_totals' in definition)=0 then
    raise exception 'Потери не используют каноническое население state_land_totals';
  end if;

  -- Если в базе есть судья с подтверждённым Google-входом, проверяем его
  -- фактический снимок и запрет на чужое государство.
  select a.id,a.auth_user_id into judge_id,judge_uid
  from fauxlore.accounts a
  join fauxlore.judge_assignments j on j.judge_id=a.id
  join auth.identities i on i.user_id=a.auth_user_id and i.provider='google'
  where a.role='player' and a.auth_user_id is not null
  order by a.id limit 1;
  if judge_id is not null then
    perform set_config('request.jwt.claim.sub',judge_uid::text,true);
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub',judge_uid,'role','authenticated')::text,true);

    judge_snapshot:=fauxlore.state_population_loss_api('snapshot',null,0);
    select count(*) into expected_judge_states
    from fauxlore.map_categories c
    join fauxlore.state_profiles sp on sp.state_id=c.id
    where c.layer='states' and fauxlore.judge_can_review(judge_id,c.id);
    if jsonb_array_length(judge_snapshot)<>expected_judge_states then
      raise exception 'Снимок судьи вернул % государств вместо %',
        jsonb_array_length(judge_snapshot),expected_judge_states;
    end if;
    if exists(
      select 1 from jsonb_array_elements(judge_snapshot) e
      where not fauxlore.judge_can_review(judge_id,(e->>'id')::integer)
    ) then
      raise exception 'Снимок судьи содержит недоступное государство';
    end if;

    select (e->>'id')::integer into judge_state
    from jsonb_array_elements(judge_snapshot) e
    where (e->>'population')::bigint>0
    order by (e->>'id')::integer limit 1;
    if judge_state is not null then
      select coalesce((fauxlore.state_land_totals(judge_state)->>'population')::bigint,0)
        into before_state;
      result:=fauxlore.state_population_loss_api('loss',judge_state,1);
      select coalesce((fauxlore.state_land_totals(judge_state)->>'population')::bigint,0)
        into after_state;
      if before_state-after_state<>1 then
        raise exception 'Судья не смог применить потери к назначенному государству';
      end if;
    end if;

    select c.id into foreign_state
    from fauxlore.map_categories c
    join fauxlore.state_profiles sp on sp.state_id=c.id
    where c.layer='states'
      and not fauxlore.judge_can_review(judge_id,c.id)
      and coalesce((fauxlore.state_land_totals(c.id)->>'population')::bigint,0)>0
    order by c.id limit 1;
    if foreign_state is not null then
      rejected:=false;
      begin
        perform fauxlore.state_population_loss_api('loss',foreign_state,1);
      exception when sqlstate '42501' then
        rejected:=true;
      end;
      if not rejected then raise exception 'Судья применил потери к чужому государству'; end if;
    end if;
  end if;

  raise notice 'Population loss checks passed';
end $test$;

rollback;
