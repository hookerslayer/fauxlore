-- Доступные для торгового договора ресурсы: state_resource_forecast вызывается
-- один раз на государство, а не по разу для каждого из ресурсов. Прежний
-- построчный вызов trade_resource_surplus повторял тяжёлый прогноз 19 раз и
-- не успевал ответить до таймаута, поэтому форма показывала «Доступно: 0».
create or replace function fauxlore.trade_availability_api(path text,method text,body jsonb,request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor fauxlore.accounts; state_value integer;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите, чтобы просматривать торговые остатки'; end if;
  if method<>'GET' or body<>'{}'::jsonb or path !~ '^my/trade-availability/[0-9]+$' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  state_value:=split_part(path,'/',3)::integer;
  if not exists(select 1 from fauxlore.state_profiles where state_id=state_value) then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
  return jsonb_build_object('state_id',state_value,'resources',coalesce((
    with forecast as materialized (
      select f.resource_name,f.available from fauxlore.state_resource_forecast(state_value) f
    )
    select jsonb_agg(jsonb_build_object('name',r->>'name','available',greatest(0,coalesce(f.available,0)))
      order by r->>'category',r->>'name')
    from fauxlore.economy_parameters ep
    cross join lateral jsonb_array_elements(ep.config->'resources') r
    left join forecast f on f.resource_name=r->>'name'
    where ep.singleton and coalesce((r->>'showInProduction')::boolean,true)
  ),'[]'::jsonb));
end $$;
revoke all on function fauxlore.trade_availability_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.trade_availability_api(text,text,jsonb,uuid) to authenticated;

do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Доступные ресурсы в торговом договоре') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-18','2026.12.18.12','Доступные ресурсы в торговом договоре',
      'Форма торгового договора снова показывает доступный объём ресурса, совпадающий с таблицей торговли. Маршрут теперь можно править: повторный клик по выбранной провинции убирает её из маршрута, а кнопка «Вернуться к договору» сохраняет форму и уже выбранные провинции.','fix');
  end if;
end $seed$;
