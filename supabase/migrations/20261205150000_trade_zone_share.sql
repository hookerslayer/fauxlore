-- Доля излишка, остающаяся внутри государства; остаток уходит в торговую зону.
begin;

create table if not exists fauxlore.state_resource_trade_policies (
  state_id integer not null references fauxlore.state_profiles(state_id) on delete cascade,
  resource_name text not null,
  keep_percent numeric(5,2) not null default 100 check (keep_percent between 0 and 100),
  updated_at timestamp with time zone not null default now(),
  primary key(state_id,resource_name)
);
alter table fauxlore.state_resource_trade_policies enable row level security;
revoke all on fauxlore.state_resource_trade_policies from public,anon,authenticated;

create or replace function fauxlore.trade_zone_share_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; target_state integer; resource_value text; keep_value numeric;
begin
  if path !~ '^(my|admin)/states/[0-9]+/trade-zone-share$' then
    raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  target_state:=split_part(path,'/',3)::integer;
  if split_part(path,'/',1)='admin' and actor.role<>'admin' then
    raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states
    where account_id=actor.id and layer='states' and state_id=target_state) then
    raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if method='GET' then
    return jsonb_build_object('state_id',target_state,'shares',coalesce((
      select jsonb_object_agg(p.resource_name,p.keep_percent)
      from fauxlore.state_resource_trade_policies p where p.state_id=target_state),'{}'::jsonb));
  end if;
  if method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  resource_value:=body->>'resource_name';
  keep_value:=coalesce((body->>'keep_percent')::numeric,100);
  if resource_value is null or not exists(select 1 from fauxlore.economy_parameters ep
    cross join lateral jsonb_array_elements(ep.config->'resources') r
    where ep.singleton=true and r->>'name'=resource_value) then
    raise sqlstate '22023' using message='Неизвестный ресурс'; end if;
  if keep_value<0 or keep_value>100 then
    raise sqlstate '22023' using message='Доля должна быть от 0 до 100'; end if;
  insert into fauxlore.state_resource_trade_policies(state_id,resource_name,keep_percent)
  values(target_state,resource_value,keep_value)
  on conflict(state_id,resource_name) do update set keep_percent=excluded.keep_percent,updated_at=now();
  return jsonb_build_object('state_id',target_state,'resource_name',resource_value,'keep_percent',keep_value);
end $fn$;
revoke all on function fauxlore.trade_zone_share_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.trade_zone_share_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-zone-share$' then return fauxlore.trade_zone_share_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;

-- Применяем долю к положительным остаткам после договоров.
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  fn:=replace(fn,$old$  create temporary table if not exists pg_temp.trade_open_position (like pg_temp.trade_zone_position including all) on commit drop;$old$,
    $new$  update pg_temp.trade_zone_position p
  set balance=floor(p.balance*(100-coalesce((select keep_percent from fauxlore.state_resource_trade_policies
    where state_id=p.state_id and resource_name=p.resource_name),100))/100)
  where p.balance>0;

  create temporary table if not exists pg_temp.trade_open_position (like pg_temp.trade_zone_position including all) on commit drop;$new$);
  execute fn;
end $patch$;

-- Доступность для договоров учитывает, какая часть излишка оставлена внутри.
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  fn:=replace(fn,$old$  select coalesce(output.amount,0)-coalesce(contract_out.amount,0)-floor(owned_population.amount/10*(resource_config.r->>'consumption')::numeric*greatest(0,1+fauxlore.state_permanent_modifier_total(state_value,array['consumption','other_consumption','precious_consumption'],null,resource_value)))
  from output cross join owned_population cross join resource_config cross join contract_out$old$,
    $new$  select floor((coalesce(output.amount,0)-coalesce(contract_out.amount,0)-floor(owned_population.amount/10*(resource_config.r->>'consumption')::numeric*greatest(0,1+fauxlore.state_permanent_modifier_total(state_value,array['consumption','other_consumption','precious_consumption'],null,resource_value))))*coalesce((select keep_percent from fauxlore.state_resource_trade_policies where state_id=state_value and resource_name=resource_value),100)/100)
  from output cross join owned_population cross join resource_config cross join contract_out$new$);
  execute fn;
end $patch$;

notify pgrst,'reload schema';
commit;
