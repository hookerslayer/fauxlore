-- Ручное списание потерь с конкретной армии государства: доступ, состав,
-- история, тот же вычет из населения и запрет списания сверх численности.
-- Только транзакция с откатом.
\set ON_ERROR_STOP on
begin;

do $check$
declare
  v_admin_id bigint;
  v_admin_uid uuid;
  v_state integer;
  v_province integer;
  v_prev text;
  v_formation bigint;
  v_name text;
  v_pop_before bigint;
  v_pop_after bigint;
  v_eligible bigint;
  v_units_before bigint;
  v_max_event bigint;
  v_rev_before text;
  v_rev_after text;
  v_result jsonb;
  v_history jsonb;
  v_armies jsonb;
  v_other_state integer;
  v_pending_formation bigint;
  v_pending_state integer;
  v_rejected boolean;
  v_remaining bigint;
  v_support integer;
begin
  select a.id,a.auth_user_id into v_admin_id,v_admin_uid
  from fauxlore.accounts a
  where a.role='admin' and a.auth_user_id is not null order by a.id limit 1;
  if v_admin_id is null then raise exception 'Нет администратора с подтверждённым входом'; end if;
  perform set_config('request.jwt.claim.sub',v_admin_uid::text,true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',v_admin_uid,'role','authenticated')::text,true);

  select sp.state_id into v_state
  from fauxlore.state_profiles sp
  where coalesce((fauxlore.state_land_totals(sp.state_id)->>'population')::bigint,0)>=10
    and exists(
      select 1 from fauxlore.province_values pv
      join fauxlore.provinces p on p.id=pv.province_id and p.kind='land'
      where pv.layer='states' and pv.category_id=sp.state_id
    )
  order by sp.state_id limit 1;
  if v_state is null then raise exception 'Нет государства для проверки потерь армии'; end if;
  select p.id into v_province
  from fauxlore.provinces p
  join fauxlore.province_values pv on pv.province_id=p.id and pv.layer='states' and pv.category_id=v_state
  where p.kind='land' order by p.id limit 1;
  v_name:='Тестовая армия для ручных потерь';
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  insert into fauxlore.military_formations(state_id,name,domain,province_id,position_x,position_y)
  select v_state,v_name,'land',v_province,(p.center->>0)::double precision,(p.center->>1)::double precision
  from fauxlore.provinces p where p.id=v_province returning id into v_formation;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_formation,u.id,100 from fauxlore.military_unit_catalog u
    where u.name='Копейщик' and u.state_id is null and u.active order by u.id limit 1;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_formation,u.id,50 from fauxlore.military_unit_catalog u
    where u.name='Лучник' and u.state_id is null and u.active order by u.id limit 1;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_formation,u.id,20 from fauxlore.military_unit_catalog u
    where u.name='Всадник' and u.state_id is null and u.active order by u.id limit 1;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_formation,u.id,30 from fauxlore.military_unit_catalog u
    where u.name='Маркитант' and u.state_id is null and u.active order by u.id limit 1;
  insert into fauxlore.military_formation_units(formation_id,unit_id,quantity)
    select v_formation,u.id,3 from fauxlore.military_unit_catalog u
    where u.name='Требушет' and u.state_id is null and u.active order by u.id limit 1;
  perform set_config('fauxlore.battle_internal',v_prev,true);

  v_armies:=public.state_army_loss_api('armies',v_state,null,0);
  if not exists(
    select 1 from jsonb_array_elements(v_armies->'armies') a
    where (a->>'id')::bigint=v_formation and (a->>'eligible_count')::bigint=170
      and (a->>'in_pending_battle')::boolean is false
  ) then
    raise exception 'Снимок армий не показал тестовую армию или её численность: %',v_armies;
  end if;
  if exists(
    select 1 from jsonb_array_elements(v_armies->'armies') a
    where not exists(select 1 from fauxlore.military_formations f
      where f.id=(a->>'id')::bigint and f.state_id=v_state and f.domain='land' and f.active)
  ) then
    raise exception 'Снимок армий вышел за выбранное государство или тип формирования';
  end if;

  select coalesce((fauxlore.state_land_totals(v_state)->>'population')::bigint,0) into v_pop_before;
  select count(*) into v_units_before from fauxlore.military_formation_units where formation_id=v_formation;
  select value_json#>>'{}' into v_rev_before from fauxlore._settings where key='data_revision';
  select coalesce(max(id),0) into v_max_event from fauxlore.instant_modifier_events;

  -- 170 пехотинцев/кавалеристов, 6 потерь: доли 3 + 2 + 1 (остатки решают
  -- за Лучника и Всадника); 30 маркитантов и 3 требушета не трогаются.
  v_result:=public.state_army_loss_api('loss',v_state,v_formation,6);
  if coalesce((v_result->>'loss')::bigint,0)<>6
     or coalesce((v_result->>'eligible_before')::bigint,0)<>170
     or coalesce((v_result->>'eligible_after')::bigint,0)<>164
     or not coalesce((v_result->>'army_active')::boolean,false) then
    raise exception 'Неверный итог потерь армии: %',v_result;
  end if;
  select coalesce(sum(quantity),0) into v_remaining
    from fauxlore.military_formation_units where formation_id=v_formation;
  if v_remaining<>197 then raise exception 'Всего частей % вместо 197',v_remaining; end if;
  select coalesce(sum(quantity),0) into v_support
    from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
    where fu.formation_id=v_formation and u.name in ('Маркитант','Требушет');
  if v_support<>33 then raise exception 'Непехотные части затронуты: % вместо 33',v_support; end if;
  if (select quantity from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=v_formation and u.name='Копейщик')<>97
     or (select quantity from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=v_formation and u.name='Лучник')<>48
     or (select quantity from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=v_formation and u.name='Всадник')<>19 then
    raise exception 'Наибольшие остатки распределили потери неверно';
  end if;
  if (select jsonb_array_length(v_result->'unit_losses'))<>3
     or not exists(select 1 from jsonb_array_elements(v_result->'unit_losses') x
                   where x->>'unit_id'=(select id::text from fauxlore.military_unit_catalog
                     where name='Копейщик' and state_id is null order by id limit 1) and (x->>'quantity')::int=3)
     or not exists(select 1 from jsonb_array_elements(v_result->'unit_losses') x
                   where x->>'unit_id'=(select id::text from fauxlore.military_unit_catalog
                     where name='Лучник' and state_id is null order by id limit 1) and (x->>'quantity')::int=2)
     or not exists(select 1 from jsonb_array_elements(v_result->'unit_losses') x
                   where x->>'unit_id'=(select id::text from fauxlore.military_unit_catalog
                     where name='Всадник' and state_id is null order by id limit 1) and (x->>'quantity')::int=1) then
    raise exception 'Разбивка по частям не совпала: %',v_result->'unit_losses';
  end if;

  select coalesce((fauxlore.state_land_totals(v_state)->>'population')::bigint,0) into v_pop_after;
  if v_pop_before-v_pop_after<>6
     or coalesce((v_result->>'population_before')::bigint,0)<>v_pop_before
     or coalesce((v_result->>'population_after')::bigint,0)<>v_pop_after then
    raise exception 'Население списано не на 6: % -> %, результат %',v_pop_before,v_pop_after,v_result;
  end if;
  if (select coalesce(sum(value),0) from fauxlore.instant_modifier_events
      where state_id=v_state and id>v_max_event and source='Потери армии: '||v_name
        and effect_key='population')<> -6 then
    raise exception 'События населения не равны потерям армии';
  end if;
  select value_json#>>'{}' into v_rev_after from fauxlore._settings where key='data_revision';
  if v_rev_after::bigint<>v_rev_before::bigint+1 then raise exception 'Ревизия данных не выросла на 1'; end if;

  if not exists(
    select 1 from fauxlore.military_formation_loss_adjustments a
    where a.id=(v_result->>'id')::bigint and a.formation_id=v_formation and a.amount=6
      and a.actor_account_id=v_admin_id and a.population_after=v_pop_after
      and jsonb_array_length(a.unit_losses)=3 and a.eligible_after=164
  ) then
    raise exception 'Запись ручного списания не сохранена';
  end if;
  v_history:=public.military_loss_history_api('history',v_formation,'{}'::jsonb);
  if not exists(
    select 1 from jsonb_array_elements(v_history->'rows') r
    where r->>'source'='manual' and (r->>'people_lost')::bigint=6
      and (r->>'adjustment_id')::bigint=(v_result->>'id')::bigint
      and jsonb_array_length(r->'unit_losses')=3
  ) then
    raise exception 'Ручные потери армии не попали в единую историю: %',v_history;
  end if;

  v_rejected:=false;
  begin
    perform public.state_army_loss_api('loss',v_state,v_formation,165);
  exception when sqlstate '22023' then v_rejected:=true;
  end;
  if not v_rejected then raise exception 'Потери сверх численности пехоты/кавалерии не отклонены'; end if;
  v_rejected:=false;
  begin
    perform public.state_army_loss_api('loss',v_state,v_formation,0);
  exception when sqlstate '22023' then v_rejected:=true;
  end;
  if not v_rejected then raise exception 'Нулевые потери армии не отклонены'; end if;

  select f.state_id into v_other_state
  from fauxlore.military_formations f
  where f.active and f.state_id is not null and f.state_id<>v_state and f.domain='land'
    and not fauxlore.military_formation_in_pending_battle(f.id)
    and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>=10)
  order by f.id limit 1;
  if v_other_state is not null then
    v_rejected:=false;
    begin
      perform public.state_army_loss_api('loss',v_state,(
        select f.id from fauxlore.military_formations f where f.active and f.state_id=v_other_state
        and f.domain='land' and not fauxlore.military_formation_in_pending_battle(f.id)
        and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id and fu.quantity>=10)
        order by f.id limit 1
      ),1);
    exception when sqlstate '22023' then v_rejected:=true;
    end;
    if not v_rejected then raise exception 'Чужая армия приняла потери выбранного государства'; end if;
    v_armies:=public.state_army_loss_api('armies',v_other_state,null,0);
    if exists(select 1 from jsonb_array_elements(v_armies->'armies') a where (a->>'id')::bigint=v_formation) then
      raise exception 'Снимок армий другого государства содержит тестовую армию';
    end if;
  end if;

  select p.state_id,p.formation_id into v_pending_state,v_pending_formation
  from fauxlore.military_battle_participants p join fauxlore.military_battles b on b.id=p.battle_id
  join fauxlore.military_formations f on f.id=p.formation_id and f.active
  where b.status='pending' and p.state_id<>0 order by b.id desc limit 1;
  if v_pending_state is not null then
    v_rejected:=false;
    begin
      perform public.state_army_loss_api('loss',v_pending_state,v_pending_formation,1);
    exception when sqlstate '55000' then v_rejected:=true;
    end;
    if not v_rejected then raise exception 'Ручные потери обошли заморозку участника боя'; end if;
  end if;

  if position('apply_state_population_loss' in
      pg_get_functiondef('public.state_army_loss_api(text,integer,bigint,bigint)'::regprocedure))=0 then
    raise exception 'Ручные потери армии не используют общий вычет населения';
  end if;
  raise notice 'Army loss checks passed';
end $check$;

rollback;
