begin;
create or replace function fauxlore.state_resource_forecast_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; target_state integer;
begin
  if path !~ '^(my|admin)/states/[0-9]+/resource-forecast$' or method<>'GET' or body<>'{}'::jsonb then
    raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  target_state:=split_part(path,'/',3)::integer;
  if split_part(path,'/',1)='admin' and actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states
    where account_id=actor.id and layer='states' and state_id=target_state) then
    raise sqlstate '42501' using message='Доступ запрещён'; end if;
  return jsonb_build_object('state_id',target_state,'rows',coalesce((
    select jsonb_agg(jsonb_build_object(
      'resource',f.resource_name,'category',r.r->>'category',
      'production',f.production,'consumption',f.consumption,
      'balance',f.production-f.consumption,'available',f.available)
      order by r.r->>'category',f.resource_name)
    from fauxlore.state_resource_forecast(target_state) f
    cross join lateral (select r from fauxlore.economy_parameters ep
      cross join lateral jsonb_array_elements(ep.config->'resources') r
      where ep.singleton=true and r->>'name'=f.resource_name limit 1) r),'[]'::jsonb));
end $fn$;
revoke all on function fauxlore.state_resource_forecast_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.state_resource_forecast_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/resource-forecast$' then return fauxlore.state_resource_forecast_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
