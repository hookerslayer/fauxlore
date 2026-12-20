-- Единый источник плановых договорных потоков: state_resource_forecast уже
-- считает ожидаемый ввоз (scheduled_in) и согласованный экспорт (contract_out).
-- Возвращаем их наружу и переводим state_trade_forecast на готовые значения,
-- чтобы не дублировать запрос по trade_agreements в двух SQL-функциях.
begin;

drop function if exists fauxlore.state_resource_forecast(integer);

create function fauxlore.state_resource_forecast(target_state integer)
returns table(
  resource_name text,
  production numeric,
  consumption numeric,
  contract_import numeric,
  contract_export numeric,
  available numeric,
  keep_percent numeric,
  zone_export numeric,
  settlement_surplus numeric
)
language sql
stable
security definer
set search_path to ''
as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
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
  scheduled_in as (
    select good->>'name' resource_name, sum((good->>'quantity')::numeric) quantity
    from fauxlore.trade_agreements a
    cross join lateral jsonb_array_elements(
      case when a.from_state_id=target_state then coalesce(a.terms->'to_goods','[]'::jsonb)
           when a.to_state_id=target_state then coalesce(a.terms->'from_goods','[]'::jsonb)
           else '[]'::jsonb end
    ) good
    where a.status='accepted'
      and (a.from_state_id=target_state or a.to_state_id=target_state)
    group by good->>'name'
  ),
  trade_flows as (
    select t.resource_name,
      coalesce(t.contract_import,0)::numeric as actual_contract_import,
      coalesce(t.zone_import,0)::numeric as actual_zone_import
    from fauxlore.state_trade_flows(target_state) t
  ),
  consumption as (
    select c.resource_name, c.consumption
    from fauxlore.state_resource_consumption(target_state,false) c
  ),
  amounts as (
    select resource_row->>'name' resource_name,
      coalesce(output.production,0)::numeric production,
      coalesce(cons.consumption,0)::numeric consumption,
      coalesce(contract_out.quantity,0)::numeric contract_out,
      coalesce(scheduled_in.quantity,0)::numeric scheduled_in,
      coalesce(trade_flows.actual_contract_import,0)::numeric actual_contract_import,
      coalesce(trade_flows.actual_zone_import,0)::numeric actual_zone_import,
      coalesce((select keep_percent from fauxlore.state_resource_trade_policies
        where state_id=target_state and resource_name=resource_row->>'name'),100)::numeric keep
    from cfg
    cross join lateral jsonb_array_elements(cfg.config->'resources') resource_row
    left join output on output.resource_name=resource_row->>'name'
    left join contract_out on contract_out.resource_name=resource_row->>'name'
    left join scheduled_in on scheduled_in.resource_name=resource_row->>'name'
    left join trade_flows on trade_flows.resource_name=resource_row->>'name'
    left join consumption cons on cons.resource_name=resource_row->>'name'
  ),
  residuals as (
    select resource_name, production, consumption, contract_out, scheduled_in, keep,
      greatest(0, production - consumption - contract_out + scheduled_in + actual_zone_import)::numeric residual,
      greatest(0, production - consumption + actual_contract_import + actual_zone_import)::numeric settlement_surplus
    from amounts
  )
  select resource_name, production, consumption, scheduled_in, contract_out,
    (residual*keep/100)::numeric available,
    keep::numeric keep_percent,
    (residual-residual*keep/100)::numeric zone_export,
    settlement_surplus
  from residuals
$fn$;

revoke all on function fauxlore.state_resource_forecast(integer) from public, anon, authenticated;

create or replace function fauxlore.state_trade_forecast(target_state integer)
returns table(
  resource_name text,
  category text,
  production numeric,
  consumption numeric,
  contract_import numeric,
  zone_import numeric,
  contract_export numeric,
  zone_export numeric,
  balance numeric,
  available numeric,
  keep_percent numeric,
  base_price numeric,
  dynamic_price numeric,
  price_trend text,
  internal_quantity numeric,
  turnover numeric,
  duty_income numeric
)
language sql
stable
security definer
set search_path to ''
as $fn$
with cfg as (
  select config from fauxlore.economy_parameters where singleton=true
),
sf as (
  select * from fauxlore.state_resource_forecast(target_state)
),
flows as (
  select * from fauxlore.state_trade_flows(target_state)
),
previous as (
  select distinct on (t.resource_name) t.resource_name, t.dynamic_price
  from fauxlore.trade_state_resource_turns t
  where t.state_id=target_state
  order by t.resource_name, t.year desc, t.turn desc
),
vars as (
  select
    coalesce((select p.internal_duty_rate from fauxlore.state_trade_policies p where p.state_id=target_state),15)::numeric as duty_rate,
    greatest(0,1+fauxlore.state_permanent_modifier_total(target_state,array['internal_trade_income'],null,null))::numeric as income_factor
),
base as (
  select
    r->>'name'::text as resource_name,
    coalesce(r->>'category','')::text as category,
    coalesce(sf.production,0)::numeric as production,
    coalesce(sf.consumption,0)::numeric as consumption,
    coalesce(sf.contract_import,0)::numeric as contract_import,
    coalesce(fl.zone_import,0)::numeric as zone_import,
    coalesce(sf.contract_export,0)::numeric as contract_export,
    coalesce(sf.zone_export,0)::numeric as zone_export,
    coalesce(sf.available,0)::numeric as available,
    coalesce(sf.keep_percent,100)::numeric as keep_percent,
    (r->>'value')::numeric as base_price,
    coalesce(sf.contract_import,0)::numeric as scheduled_in,
    coalesce(sf.contract_export,0)::numeric as scheduled_out,
    coalesce(nullif(previous.dynamic_price,0),(r->>'value')::numeric)::numeric as previous_price
  from cfg
  cross join lateral jsonb_array_elements(cfg.config->'resources') r
  left join sf on sf.resource_name=r->>'name'
  left join flows fl on fl.resource_name=r->>'name'
  left join previous on previous.resource_name=r->>'name'
),
scored as (
  select
    b.*,
    (b.production-b.consumption-b.contract_export+b.contract_import+b.zone_import)::numeric as gross_balance,
    greatest(0,
      b.production+b.scheduled_in
      -least(b.scheduled_out,greatest(0,b.production+b.scheduled_in-b.consumption))
    )::numeric as price_supply
  from base b
),
priced as (
  select
    s.*,
    fauxlore.trade_step_price(s.base_price,fauxlore.trade_resource_elasticity(s.resource_name),
      s.consumption,s.price_supply,s.previous_price)::numeric as dynamic_price
  from scored s
),
valued as (
  select
    p.*,
    least(p.consumption,greatest(p.production+p.contract_import-p.contract_export,0))::numeric as internal_quantity
  from priced p
),
final as (
  select
    v.*,
    floor(v.internal_quantity*v.dynamic_price*(select income_factor from vars))::numeric as turnover,
    floor(v.internal_quantity*v.dynamic_price*(select income_factor from vars)*(select duty_rate from vars)/100)::numeric as duty_income
  from valued v
)
select
  f.resource_name,
  f.category,
  f.production,
  f.consumption,
  f.contract_import,
  f.zone_import,
  f.contract_export,
  f.zone_export,
  round(f.gross_balance-f.zone_export,6)::numeric as balance,
  f.available,
  f.keep_percent,
  f.base_price,
  f.dynamic_price,
  case when f.dynamic_price>f.previous_price then 'up'
       when f.dynamic_price<f.previous_price then 'down'
       else 'stable' end::text as price_trend,
  f.internal_quantity,
  f.turnover,
  f.duty_income
from final f
order by f.category,f.resource_name
$fn$;

revoke all on function fauxlore.state_trade_forecast(integer) from public, anon, authenticated;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

notify pgrst,'reload schema';

commit;
