-- P0.1: баланс и дефицит ресурсов учитывают фактическую торговлю.
-- Импорт и экспорт берутся из trade_state_resource_turns последнего
-- расчётного хода (строки, которые уже сформированы по фактическим
-- trade_settlements и trade_market_settlements).
-- «Доступно для договора» по-прежнему резервирует действующие договоры
-- (согласованные объёмы), но теперь учитывает и фактический ввоз прошлого
-- расчётного хода.

begin;

create or replace function fauxlore.state_trade_flows(target_state integer)
returns table(resource_name text, contract_import numeric, contract_export numeric, zone_import numeric, zone_export numeric)
language sql
stable
security definer
set search_path to ''
as $fn$
  with latest as (
    select r.year, r.turn
    from fauxlore.trade_state_resource_turns r
    order by r.year desc, r.turn desc
    limit 1
  )
  select t.resource_name,
         coalesce(t.contract_import,0)::numeric,
         coalesce(t.contract_export,0)::numeric,
         coalesce(t.zone_import,0)::numeric,
         coalesce(t.zone_export,0)::numeric
  from fauxlore.trade_state_resource_turns t
  cross join latest l
  where t.year = l.year and t.turn = l.turn and t.state_id = target_state
$fn$;
revoke all on function fauxlore.state_trade_flows(integer) from public, anon, authenticated;

create or replace function fauxlore.state_resource_balances(target_state integer)
returns table(resource_name text, amount numeric, status text)
language sql
stable
security definer
set search_path to ''
as $fn$
  with cfg as (
    select config from fauxlore.economy_parameters where singleton=true
  ),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric population
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=target_state
    where p.kind='land'
  ),
  output as (
    select o.resource_name, sum(o.amount)::numeric amount
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    cross join lateral fauxlore.province_slot_output_base(p.id) o
    where p.kind='land'
      and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end)=target_state
    group by o.resource_name
  ),
  trade as (
    select t.resource_name,
      t.contract_import + t.zone_import - t.contract_export - t.zone_export as amount
    from fauxlore.state_trade_flows(target_state) t
  ),
  amounts as (
    select resource->>'name' resource_name,
      (coalesce(output.amount,0)
        - floor(owned_population.population/10*(resource->>'consumption')::numeric*
          greatest(0,1+fauxlore.state_permanent_modifier_total_base(
            target_state,array['consumption','other_consumption','precious_consumption'],null,resource->>'name')))
        + coalesce(trade.amount,0))::numeric amount
    from cfg
    cross join owned_population
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource
    left join output on output.resource_name=resource->>'name'
    left join trade on trade.resource_name=resource->>'name'
  )
  select resource_name, amount,
    case when amount<=-100 then 'deficit' when amount>=500 then 'surplus' else 'normal' end status
  from amounts
$fn$;
revoke all on function fauxlore.state_resource_balances(integer) from public, anon, authenticated;

create or replace function fauxlore.trade_resource_surplus_base(state_value integer, resource_value text)
returns numeric
language sql
stable
security definer
set search_path to ''
as $fn$
  select coalesce((select b.amount from fauxlore.state_resource_balances(state_value) b
    where b.resource_name=resource_value),0)
$fn$;
revoke all on function fauxlore.trade_resource_surplus_base(integer,text) from public, anon, authenticated;

create or replace function fauxlore.state_resource_forecast(target_state integer)
returns table(resource_name text, production numeric, consumption numeric, available numeric, keep_percent numeric, zone_export numeric)
language sql
stable
security definer
set search_path to ''
as $fn$
  with cfg as (
    select config from fauxlore.economy_parameters where singleton=true
  ),
  owned_population as (
    select coalesce(sum(p.population),0)::numeric population
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=target_state
    where p.kind='land'
  ),
  output as (
    select o.resource_name, sum(o.amount)::numeric production
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    cross join lateral fauxlore.province_slot_output(p.id) o
    where p.kind='land'
      and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end)=target_state
    group by o.resource_name
  ),
  contract_out as (
    select good->>'name' resource_name, sum((good->>'quantity')::numeric) quantity
    from fauxlore.trade_agreements a
    cross join lateral jsonb_array_elements(
      case when a.from_state_id=target_state then coalesce(a.terms->'from_goods','[]'::jsonb)
           when a.to_state_id=target_state then coalesce(a.terms->'to_goods','[]'::jsonb)
           else '[]'::jsonb end
    ) good
    where a.status='accepted'
      and (a.from_state_id=target_state or a.to_state_id=target_state)
    group by good->>'name'
  ),
  imports as (
    select t.resource_name, (t.contract_import + t.zone_import)::numeric amount
    from fauxlore.state_trade_flows(target_state) t
  ),
  amounts as (
    select resource_row->>'name' resource_name,
      coalesce(output.production,0)::numeric production,
      floor(owned_population.population/10*(resource_row->>'consumption')::numeric*
        greatest(0,1+fauxlore.state_permanent_modifier_total(
          target_state,array['consumption','other_consumption','precious_consumption'],null,resource_row->>'name')))::numeric consumption,
      coalesce(contract_out.quantity,0)::numeric contract_out,
      coalesce(imports.amount,0)::numeric imported,
      coalesce((select keep_percent from fauxlore.state_resource_trade_policies
        where state_id=target_state and resource_name=resource_row->>'name'),100)::numeric keep
    from cfg
    cross join owned_population
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource_row
    left join output on output.resource_name=resource_row->>'name'
    left join contract_out on contract_out.resource_name=resource_row->>'name'
    left join imports on imports.resource_name=resource_row->>'name'
  ),
  residuals as (
    select resource_name, production, consumption, keep,
      greatest(0, production - consumption - contract_out + imported)::numeric residual
    from amounts
  )
  select resource_name, production, consumption,
    (residual*keep/100)::numeric available,
    keep::numeric keep_percent,
    (residual-residual*keep/100)::numeric zone_export
  from residuals
$fn$;

create or replace function fauxlore.state_resource_forecast_api(path text, method text, body jsonb, request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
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
      'import',coalesce(t.contract_import,0)+coalesce(t.zone_import,0),
      'export',coalesce(t.contract_export,0)+coalesce(t.zone_export,0),
      'contract_import',coalesce(t.contract_import,0),
      'zone_import',coalesce(t.zone_import,0),
      'contract_export',coalesce(t.contract_export,0),
      'zone_export',coalesce(t.zone_export,0),
      'balance',f.production-f.consumption
        +coalesce(t.contract_import,0)+coalesce(t.zone_import,0)
        -coalesce(t.contract_export,0)-coalesce(t.zone_export,0),
      'available',f.available)
      order by r.r->>'category',f.resource_name)
    from fauxlore.state_resource_forecast(target_state) f
    cross join lateral (select r from fauxlore.economy_parameters ep
      cross join lateral jsonb_array_elements(ep.config->'resources') r
      where ep.singleton=true and r->>'name'=f.resource_name limit 1) r
    left join fauxlore.state_trade_flows(target_state) t on t.resource_name=f.resource_name),'[]'::jsonb));
end $fn$;

update fauxlore._settings
set value_json = to_jsonb((value_json#>>'{}')::bigint + 1)
where key = 'data_revision';
delete from fauxlore.state_resource_modifier_cache;
notify pgrst, 'reload schema';

commit;
