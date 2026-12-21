-- Лимит ОП: базовый лимит престижа государства и модификатор «Лимит ОП».
-- Городской провинцией считается провинция типа «Город» или «Столица»
-- (Столица занимает слот города). Оккупация владение не меняет.
begin;

insert into fauxlore.permanent_modifier_definitions
  (source_kind,source_key,modifier_key,effect,value,unit,scope,condition_text)
values ('constructor','Назначение','prestige_limit_flat','Лимит ОП',0,'ОП','Государство','')
on conflict (source_kind,source_key,modifier_key) do update
set effect=excluded.effect,value=excluded.value,unit=excluded.unit,
    scope=excluded.scope,condition_text=excluded.condition_text;

-- Единственный источник лимита ОП: база 15 за государство и по 10 за каждую
-- городскую провинцию в его составе плюс постоянные модификаторы государства.
create or replace function fauxlore.state_prestige_limit(target_state integer)
returns integer
language sql stable security definer
set search_path to ''
as $$
  select floor(greatest(0,
    15
    + 10 * (
      select count(*)::integer
      from fauxlore.provinces p
      join fauxlore.province_values owner
        on owner.province_id = p.id and owner.layer = 'states'
      where owner.category_id = target_state
        and p.kind = 'land'
        and (p.province_class in ('Город', 'Столица')
          or (p.province_class is null
            and p.province_type in ('Городская', 'Столичная')))
    )
    + coalesce(fauxlore.state_permanent_modifier_total(
        target_state, array['prestige_limit_flat'], null, null), 0)
  ))::integer
$$;

-- Действующий престиж не может превышать лимит; хранимое значение
-- дополнительно ограничивается триггером ниже.
create or replace function fauxlore.state_prestige(target_state integer)
returns numeric
language sql stable security definer
set search_path to ''
as $$
  select least(greatest(coalesce(sp.prestige, 0), 0),
               fauxlore.state_prestige_limit(target_state))
  from fauxlore.state_profiles sp
  where sp.state_id = target_state
$$;

-- Любое изменение престижа (доход хода, вердикт, разовое назначение и т. д.)
-- проходит через этот ограничитель — второй формулы лимита нет.
create or replace function fauxlore.state_prestige_limit_guard()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
begin
  if new.prestige is not null then
    new.prestige := least(new.prestige,
      fauxlore.state_prestige_limit(new.state_id));
  end if;
  return new;
end $$;

drop trigger if exists state_prestige_limit_guard on fauxlore.state_profiles;
create trigger state_prestige_limit_guard
  before insert or update of prestige on fauxlore.state_profiles
  for each row execute function fauxlore.state_prestige_limit_guard();

-- Если лимит уменьшился (потеря города, отрицательный модификатор, смена
-- принципов), текущий престиж немедленно урезается до нового лимита.
-- Кэш модификаторов сбрасывается, чтобы триггер видел уже совершённое
-- изменение, не дожидаясь bump ревизии в конце API-вызова.
create or replace function fauxlore.state_prestige_limit_clamp(target_state integer)
returns void
language plpgsql security definer
set search_path to ''
as $$
declare limit_value integer;
begin
  if target_state is null
      or not exists(select 1 from fauxlore.state_profiles where state_id=target_state) then
    return;
  end if;
  delete from fauxlore.state_permanent_modifier_cache where state_id=target_state;
  limit_value := fauxlore.state_prestige_limit(target_state);
  update fauxlore.state_profiles
    set prestige = limit_value
    where state_id = target_state and prestige > limit_value;
end $$;

create or replace function fauxlore.state_prestige_limit_assignment_trigger()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
begin
  if tg_op in ('UPDATE','DELETE') then
    perform fauxlore.state_prestige_limit_clamp(old.state_id);
  end if;
  if tg_op in ('INSERT','UPDATE') then
    perform fauxlore.state_prestige_limit_clamp(new.state_id);
  end if;
  return null;
end $$;

drop trigger if exists state_prestige_limit_assignment on fauxlore.admin_modifier_assignments;
create trigger state_prestige_limit_assignment
  after insert or update or delete on fauxlore.admin_modifier_assignments
  for each row execute function fauxlore.state_prestige_limit_assignment_trigger();

create or replace function fauxlore.state_prestige_limit_global_trigger()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
declare st integer;
begin
  if tg_op in ('UPDATE','DELETE') then
    if old.target_kind='state_group' then
      foreach st in array old.state_ids loop
        perform fauxlore.state_prestige_limit_clamp(st);
      end loop;
    elsif old.target_kind='trade_zone' then
      for st in select distinct owner.category_id
        from fauxlore.province_values zone
        join fauxlore.province_values owner
          on owner.province_id=zone.province_id and owner.layer='states'
        where zone.layer='trade' and zone.category_id=old.trade_zone_id loop
        perform fauxlore.state_prestige_limit_clamp(st);
      end loop;
    end if;
  end if;
  if tg_op in ('INSERT','UPDATE') then
    if new.target_kind='state_group' then
      foreach st in array new.state_ids loop
        perform fauxlore.state_prestige_limit_clamp(st);
      end loop;
    elsif new.target_kind='trade_zone' then
      for st in select distinct owner.category_id
        from fauxlore.province_values zone
        join fauxlore.province_values owner
          on owner.province_id=zone.province_id and owner.layer='states'
        where zone.layer='trade' and zone.category_id=new.trade_zone_id loop
        perform fauxlore.state_prestige_limit_clamp(st);
      end loop;
    end if;
  end if;
  return null;
end $$;

drop trigger if exists state_prestige_limit_global on fauxlore.admin_global_modifiers;
create trigger state_prestige_limit_global
  after insert or update or delete on fauxlore.admin_global_modifiers
  for each row execute function fauxlore.state_prestige_limit_global_trigger();

create or replace function fauxlore.state_prestige_limit_ownership_trigger()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
begin
  if tg_op='INSERT' then
    if new.layer='states' then
      perform fauxlore.state_prestige_limit_clamp(new.category_id);
    end if;
  elsif tg_op='DELETE' then
    if old.layer='states' then
      perform fauxlore.state_prestige_limit_clamp(old.category_id);
    end if;
  else
    if old.layer='states' then
      perform fauxlore.state_prestige_limit_clamp(old.category_id);
    end if;
    if new.layer='states' then
      perform fauxlore.state_prestige_limit_clamp(new.category_id);
    end if;
  end if;
  return null;
end $$;

drop trigger if exists state_prestige_limit_ownership on fauxlore.province_values;
create trigger state_prestige_limit_ownership
  after insert or update or delete on fauxlore.province_values
  for each row execute function fauxlore.state_prestige_limit_ownership_trigger();

create or replace function fauxlore.state_prestige_limit_province_class_trigger()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
declare st integer;
begin
  if old.province_class is not distinct from new.province_class then
    return null;
  end if;
  for st in select category_id from fauxlore.province_values
    where province_id=new.id and layer='states' loop
    perform fauxlore.state_prestige_limit_clamp(st);
  end loop;
  return null;
end $$;

drop trigger if exists state_prestige_limit_province_class on fauxlore.provinces;
create trigger state_prestige_limit_province_class
  after update of province_class on fauxlore.provinces
  for each row execute function fauxlore.state_prestige_limit_province_class_trigger();

create or replace function fauxlore.state_prestige_limit_profile_trigger()
returns trigger
language plpgsql security definer
set search_path to ''
as $$
begin
  perform fauxlore.state_prestige_limit_clamp(new.state_id);
  return null;
end $$;

drop trigger if exists state_prestige_limit_profile on fauxlore.state_profiles;
create trigger state_prestige_limit_profile
  after update of principles, official_race_id, official_religion_id
  on fauxlore.state_profiles
  for each row execute function fauxlore.state_prestige_limit_profile_trigger();

-- Разовый пересчёт уже накопленного престижа под новый лимит.
update fauxlore.state_profiles sp
  set prestige = fauxlore.state_prestige_limit(sp.state_id)
  where sp.prestige > fauxlore.state_prestige_limit(sp.state_id);

-- API и прогнозы отдают готовые поля лимита и действующего престижа.
do $migration$
declare fn text; prev text;
begin
  fn := pg_get_functiondef(
    'fauxlore.state_indicators_base_cached_loyalties(integer,jsonb)'::regprocedure);
  prev := fn;
  fn := replace(fn,
    $old$  'missing_development_count',a.missing_development,
  'development_limit_base',sp.development_limit,$old$,
    $new$  'missing_development_count',a.missing_development,
  'prestige',fauxlore.state_prestige(target_state),
  'prestige_limit',fauxlore.state_prestige_limit(target_state),
  'development_limit_base',sp.development_limit,$new$);
  if fn=prev then raise exception 'state_indicators prestige hook missing'; end if;
  execute fn;

  fn := pg_get_functiondef(
    'fauxlore.state_finance_forecast_prepared(integer,jsonb,jsonb,jsonb,jsonb)'::regprocedure);
  prev := fn;
  fn := replace(fn,
    $old$  prestige_expense_rows jsonb := '[]'::jsonb;
  city_capacity jsonb := '{}'::jsonb;$old$,
    $new$  prestige_expense_rows jsonb := '[]'::jsonb;
  prestige_limit_value integer := 0;
  city_capacity jsonb := '{}'::jsonb;$new$);
  if fn=prev then raise exception 'finance forecast prestige limit declaration hook missing'; end if;
  prev := fn;
  fn := replace(fn,
    $old$  select floor(coalesce(prestige, 0))
    into current_prestige
  from fauxlore.state_profiles
  where state_id = target_state;
  current_prestige := coalesce(current_prestige, 0);$old$,
    $new$  current_prestige := floor(coalesce(fauxlore.state_prestige(target_state), 0));
  prestige_limit_value := fauxlore.state_prestige_limit(target_state);$new$);
  if fn=prev then raise exception 'finance forecast prestige value hook missing'; end if;
  prev := fn;
  fn := replace(fn,
    $old$    'current_prestige', current_prestige,
    'next_treasury', current_treasury + treasury_saldo,
    'next_prestige', current_prestige + prestige_saldo,$old$,
    $new$    'current_prestige', current_prestige,
    'prestige_limit', prestige_limit_value,
    'next_treasury', current_treasury + treasury_saldo,
    'next_prestige', least(prestige_limit_value, current_prestige + prestige_saldo),$new$);
  if fn=prev then raise exception 'finance forecast prestige result hook missing'; end if;
  execute fn;

  fn := pg_get_functiondef('fauxlore.estate_tax_rates_api(text,text,jsonb,uuid)'::regprocedure);
  prev := fn;
  fn := replace(fn,
    $old$      'prestige', (select prestige from fauxlore.state_profiles where state_id=target_state),
      'rate_change_cost',$old$,
    $new$      'prestige', fauxlore.state_prestige(target_state),
      'prestige_limit', fauxlore.state_prestige_limit(target_state),
      'rate_change_cost',$new$);
  if fn=prev then raise exception 'estate tax rates prestige hook missing'; end if;
  prev := fn;
  fn := replace(fn,
    $old$    'prestige',(select prestige from fauxlore.state_profiles where state_id=target_state));$old$,
    $new$    'prestige',fauxlore.state_prestige(target_state),'prestige_limit',fauxlore.state_prestige_limit(target_state));$new$);
  if fn=prev then raise exception 'estate tax rates result prestige hook missing'; end if;
  execute fn;

  fn := pg_get_functiondef('fauxlore.state_tax_rates_api(text,text,jsonb,uuid)'::regprocedure);
  prev := fn;
  fn := replace(fn,
    $old$'id',s.state_id,'name',c.name,'treasury',s.treasury,'prestige',s.prestige,$old$,
    $new$'id',s.state_id,'name',c.name,'treasury',s.treasury,'prestige',fauxlore.state_prestige(s.state_id),'prestige_limit',fauxlore.state_prestige_limit(s.state_id),$new$);
  if fn=prev then raise exception 'state tax rates admin prestige hook missing'; end if;
  prev := fn;
  fn := replace(fn,
    $old$      'prestige',(select prestige from fauxlore.state_profiles where state_id=state_key),
      'treasury',$old$,
    $new$      'prestige',fauxlore.state_prestige(state_key),
      'prestige_limit',fauxlore.state_prestige_limit(state_key),
      'treasury',$new$);
  if fn=prev then raise exception 'state tax rates prestige hook missing'; end if;
  execute fn;

  fn := pg_get_functiondef('fauxlore.admin_modifiers_api(text,jsonb)'::regprocedure);
  prev := fn;
  fn := replace(fn,
    $old$'leader_prestige_cost_flat','mercenary_hire_cost'$old$,
    $new$'leader_prestige_cost_flat','prestige_limit_flat','mercenary_hire_cost'$new$);
  if fn=prev then raise exception 'admin modifiers state-only prestige limit hook missing'; end if;
  execute fn;
end $migration$;

notify pgrst,'reload schema';
commit;
