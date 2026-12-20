-- «Мастерская → Потери»: администратор или судья назначенного государства
-- списывает целое число жителей. Общее население берётся из канонического
-- state_land_totals, а списание раскладывается по принадлежащим государству
-- сухопутным провинциям пропорционально их населению (наибольшие остатки).
begin;

create or replace function fauxlore.state_population_loss_api(
  action text default null,
  target_state integer default null,
  amount bigint default 0
)
returns jsonb
language plpgsql
security definer
set search_path=''
as $function$
declare
  actor fauxlore.accounts;
  state_name text;
  total_population bigint;
  affected_provinces integer;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите в аккаунт'; end if;

  if action='snapshot' then
    if actor.role<>'admin' and not exists(select 1 from fauxlore.judge_assignments where judge_id=actor.id) then
      return '[]'::jsonb;
    end if;
    return coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',c.id,
        'name',c.name,
        'population',coalesce((fauxlore.state_land_totals(c.id)->>'population')::bigint,0)
      ) order by c.name)
      from fauxlore.map_categories c
      join fauxlore.state_profiles sp on sp.state_id=c.id
      where c.layer='states'
        and (actor.role='admin' or fauxlore.judge_can_review(actor.id,c.id))
    ),'[]'::jsonb);
  end if;

  if action is distinct from 'loss' or target_state is null then
    raise sqlstate '22023' using message='Некорректные параметры потерь';
  end if;
  select c.name into state_name
  from fauxlore.map_categories c
  join fauxlore.state_profiles sp on sp.state_id=c.id
  where c.layer='states' and c.id=target_state;
  if not found then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
  if actor.role<>'admin' and not fauxlore.judge_can_review(actor.id,target_state) then
    raise sqlstate '42501' using message='Нет доступа к государству';
  end if;
  if amount is null or amount<=0 then
    raise sqlstate '22023' using message='Размер потерь должен быть положительным целым числом';
  end if;

  -- Сначала блокируем государство, затем все его сухопутные провинции в
  -- одинаковом порядке. Пока идёт расчёт, состав и население не меняются.
  perform 1 from fauxlore.state_profiles sp where sp.state_id=target_state for update;
  perform 1
  from fauxlore.provinces p
  join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
  where p.kind='land'
  order by p.id
  for update of p;

  select coalesce((fauxlore.state_land_totals(target_state)->>'population')::bigint,0)
    into total_population;
  if total_population<=0 then raise sqlstate '22023' using message='В государстве нет населения'; end if;
  if amount>total_population then
    raise sqlstate '22023' using message='Потери не могут превышать население государства';
  end if;

  with owned as (
    select p.id,p.population::bigint population
    from fauxlore.provinces p
    join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
    where p.kind='land'
  ), prepared as (
    select id,
      (amount::numeric*population::numeric/total_population)::bigint base_loss,
      mod(amount::numeric*population::numeric,total_population::numeric)::bigint remainder
    from owned
  ), ranked as (
    select id,base_loss,
      row_number() over(order by remainder desc,id) rank_order,
      amount-sum(base_loss) over() leftover
    from prepared
  ), distribution as (
    select id,
      base_loss+case when rank_order<=leftover then 1 else 0 end loss_amount
    from ranked
  ), updated as (
    update fauxlore.provinces p
      set population=p.population-d.loss_amount
      from distribution d
      where p.id=d.id and d.loss_amount>0
      returning p.id,d.loss_amount
  ), logged as (
    insert into fauxlore.instant_modifier_events(state_id,province_id,effect_key,value,source,created_by)
    select target_state,id,'population',-loss_amount,'Потери',actor.id
    from updated
    returning 1
  )
  select count(*) into affected_provinces from updated;

  update fauxlore._settings
    set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
    where key='data_revision';

  return jsonb_build_object(
    'id',target_state,
    'name',state_name,
    'loss',amount,
    'population_before',total_population,
    'population_after',total_population-amount,
    'provinces_affected',affected_provinces
  );
end
$function$;
revoke all on function fauxlore.state_population_loss_api(text,integer,bigint) from public,anon,authenticated;
grant execute on function fauxlore.state_population_loss_api(text,integer,bigint) to authenticated;

create or replace function public.state_population_loss_api(
  action text default null,
  target_state integer default null,
  amount bigint default 0
)
returns jsonb
language sql
security invoker
set search_path=pg_catalog,fauxlore
as $function$
  select fauxlore.state_population_loss_api(action,target_state,amount);
$function$;
revoke all on function public.state_population_loss_api(text,integer,bigint) from public,anon;
grant execute on function public.state_population_loss_api(text,integer,bigint) to authenticated;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-20','2026.12.20.3','Потери населения',
  'В «Мастерской» появилась вкладка «Потери»: администратор может выбрать любое государство, судья — государство назначенного игрока. Укажите целое число жителей, и оно спишется из общего населения государства. Потери распределяются по принадлежащим государству сухопутным провинциям пропорционально их населению, поэтому сумма изменений точно равна введённой величине. Списать больше, чем есть у государства, нельзя.',
  'mechanics'
where not exists(select 1 from fauxlore.changelog_entries where version='2026.12.20.3');

notify pgrst,'reload schema';

commit;
