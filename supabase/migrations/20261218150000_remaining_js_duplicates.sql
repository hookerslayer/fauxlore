-- Single-source cleanup: готовые налоговые buckets и стоимости действий
-- для клиента считаются в SQL, а не в JS.

create or replace function fauxlore.state_tax_forecast_api(path text, method text, body jsonb, request_id uuid)
returns jsonb
language plpgsql security definer
set search_path to ''
as $_$
declare actor fauxlore.accounts; target_state integer;
begin
  if path !~ '^(my|admin)/states/[0-9]+/tax-forecast$' or method<>'GET' or body<>'{}'::jsonb then
    raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  target_state:=split_part(path,'/',3)::integer;
  if split_part(path,'/',1)='admin' and actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states
    where account_id=actor.id and layer='states' and state_id=target_state) then
    raise sqlstate '42501' using message='Доступ запрещён'; end if;
  return (
    with forecast as materialized (
      select estate, amount from fauxlore.state_tax_forecast(target_state)
    ), names(estate) as (
      values ('Корона'::text), ('Знать'::text), ('Духовенство'::text), ('Горожане'::text), ('Крестьяне'::text)
    )
    select jsonb_build_object(
      'state_id', target_state,
      'estates', coalesce((
        select jsonb_agg(jsonb_build_object('estate', estate, 'amount', amount) order by estate)
        from forecast), '[]'::jsonb),
      'buckets', coalesce((
        select jsonb_object_agg(n.estate, coalesce(f.amount, 0))
        from names n left join forecast f on f.estate = n.estate), '{}'::jsonb),
      'total', coalesce((select sum(amount) from forecast), 0)::numeric
    )
  );
end $_$;

create or replace function fauxlore.estate_tax_rates_api(path text, method text, body jsonb, request_id uuid)
returns jsonb
language plpgsql security definer
set search_path to ''
as $_$
declare a fauxlore.accounts; target_state integer; is_admin boolean; calendar_row fauxlore.game_calendar;
  cfg jsonb; selected_estate text; selected_rate numeric; previous fauxlore.operations; fingerprint text; result jsonb;
begin
  if path !~ '^(my|admin)/states/[0-9]+/estate-tax-rates$' or method not in ('GET','POST') then
    raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  a:=fauxlore.current_account(); is_admin:=a.role='admin';
  if (path like 'admin/%') is distinct from is_admin then raise sqlstate '42501' using message='Недостаточно прав'; end if;
  target_state:=substring(path from '[0-9]+')::integer;
  if not exists(select 1 from fauxlore.state_profiles where state_id=target_state) then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
  if not is_admin and not exists(select 1 from fauxlore.account_states where account_id=a.id and state_id=target_state) then
    raise sqlstate '42501' using message='Это государство не закреплено за вашим аккаунтом'; end if;
  select * into calendar_row from fauxlore.game_calendar where singleton=true;
  select config into cfg from fauxlore.economy_parameters where singleton=true;
  if method='GET' then
    return jsonb_build_object(
      'state_id', target_state,
      'prestige', (select prestige from fauxlore.state_profiles where state_id=target_state),
      'rate_change_cost', case when is_admin then 0 else fauxlore.permanent_prestige_action_cost(target_state, 3) end,
      'status_change_cost', case when is_admin then 0 else fauxlore.permanent_prestige_action_cost(target_state, 10) end,
      'groups', coalesce((
        select jsonb_agg(jsonb_build_object('estate', e.estate,
          'base_rate', (cfg#>>array['estateTaxRates', e.estate])::numeric,
          'rate', fauxlore.estate_tax_rate(target_state, e.estate, cfg),
          'changed_this_turn', coalesce(r.changed_year=calendar_row.year and r.changed_turn=calendar_row.turn, false))
          order by e.estate)
        from unnest(array['Знать','Духовенство','Горожане','Крестьяне']) e(estate)
        left join fauxlore.state_estate_tax_rates r on r.state_id=target_state and r.estate=e.estate), '[]'::jsonb)
    );
  end if;
  if request_id is null or jsonb_typeof(body) is distinct from 'object' or body-array['estate','rate']<>'{}'::jsonb or
     jsonb_typeof(body->'estate') is distinct from 'string' or jsonb_typeof(body->'rate') is distinct from 'number' then
    raise sqlstate '22023' using message='Некорректная ставка сословия'; end if;
  selected_estate:=body->>'estate'; selected_rate:=(body->>'rate')::numeric;
  if selected_estate not in ('Знать','Духовенство','Горожане','Крестьяне') or selected_rate<0 or selected_rate>10000 then
    raise sqlstate '22023' using message='Неизвестное сословие или ставка вне диапазона 0–10000 G'; end if;
  fingerprint:=md5(jsonb_build_array(method,path,body)::text);
  perform pg_advisory_xact_lock(hashtextextended(a.id::text||':'||request_id::text,0));
  select * into previous from fauxlore.operations o where o.account_id=a.id and o.request_id=estate_tax_rates_api.request_id;
  if found then
    if previous.fingerprint<>fingerprint then raise sqlstate '22023' using message='Идентификатор команды уже использован'; end if;
    return previous.result;
  end if;
  select * into calendar_row from fauxlore.game_calendar where singleton=true for share;
  if not is_admin and exists(select 1 from fauxlore.state_estate_tax_rates r where r.state_id=target_state and r.estate=selected_estate
      and r.changed_year=calendar_row.year and r.changed_turn=calendar_row.turn) then
    raise sqlstate '22023' using message='Эту ставку уже меняли в текущем ходу'; end if;
  if not is_admin then
    update fauxlore.state_profiles set prestige=prestige-fauxlore.permanent_prestige_action_cost(target_state,3)
      where state_id=target_state and prestige>=fauxlore.permanent_prestige_action_cost(target_state,3);
    if not found then raise sqlstate '22023' using message='Недостаточно ОП для изменения налоговой ставки с учётом принципов государства'; end if;
  end if;
  insert into fauxlore.state_estate_tax_rates(state_id,estate,rate,changed_year,changed_turn,changed_by)
    values(target_state,selected_estate,selected_rate,calendar_row.year,calendar_row.turn,a.id)
    on conflict(state_id,estate) do update set rate=excluded.rate,changed_year=excluded.changed_year,
      changed_turn=excluded.changed_turn,changed_by=excluded.changed_by,updated_at=now();
  result:=jsonb_build_object('state_id',target_state,'estate',selected_estate,'rate',selected_rate,
    'cost',case when is_admin then 0 else fauxlore.permanent_prestige_action_cost(target_state,3) end,
    'prestige',(select prestige from fauxlore.state_profiles where state_id=target_state));
  insert into fauxlore.operations(account_id,request_id,fingerprint,result)
    values(a.id,estate_tax_rates_api.request_id,fingerprint,result);
  return result;
end $_$;
