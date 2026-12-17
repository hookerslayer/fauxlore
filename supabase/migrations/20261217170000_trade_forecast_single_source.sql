-- Единый источник торгового прогноза.
-- Вся таблица «Внутренняя торговля» и прогноз торговых зон теперь считаются
-- только в SQL. JS-проекция получает готовый JSON и ничего не пересчитывает.
begin;

create or replace function fauxlore.trade_resource_elasticity(resource_name text)
returns numeric
language sql
immutable
set search_path to ''
as $fn$
  select (case resource_name
    when 'Зерно' then .4 when 'Лес' then .6 when 'Морепродукты' then .7
    when 'Животноводство' then .8 when 'Соль' then .4 when 'Хлопок' then 1
    when 'Металлы' then 1.2 when 'Мех' then 1.5 when 'Красители' then 1.9
    when 'Табак' then 1.3 when 'Селитра' then 2.2 when 'Фрукты' then 1.4
    when 'Сахар' then 1.7 when 'Чай' then 1.6 when 'Кофе' then 1.6
    when 'Шёлк' then 2.5 when 'Жемчуг' then 3 when 'Драгоценные металлы' then 2.8
    when 'Эфемера' then 4.5 else 0 end)::numeric
$fn$;

revoke all on function fauxlore.trade_resource_elasticity(text) from public,anon,authenticated;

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
outgoing as (
  select good->>'name' resource_name, sum((good->>'quantity')::numeric) quantity
  from fauxlore.trade_agreements a
  cross join lateral jsonb_array_elements(
    case when a.from_state_id=target_state then coalesce(a.terms->'from_goods','[]'::jsonb)
         when a.to_state_id=target_state then coalesce(a.terms->'to_goods','[]'::jsonb)
         else '[]'::jsonb end) good
  where a.status='accepted'
    and (a.from_state_id=target_state or a.to_state_id=target_state)
  group by good->>'name'
),
incoming as (
  select good->>'name' resource_name, sum((good->>'quantity')::numeric) quantity
  from fauxlore.trade_agreements a
  cross join lateral jsonb_array_elements(
    case when a.from_state_id=target_state then coalesce(a.terms->'to_goods','[]'::jsonb)
         when a.to_state_id=target_state then coalesce(a.terms->'from_goods','[]'::jsonb)
         else '[]'::jsonb end) good
  where a.status='accepted'
    and (a.from_state_id=target_state or a.to_state_id=target_state)
  group by good->>'name'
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
    coalesce(fl.contract_import,0)::numeric as contract_import,
    coalesce(fl.zone_import,0)::numeric as zone_import,
    coalesce(outgoing.quantity,0)::numeric as contract_export,
    coalesce(sf.zone_export,0)::numeric as zone_export,
    coalesce(sf.available,0)::numeric as available,
    coalesce(sf.keep_percent,100)::numeric as keep_percent,
    (r->>'value')::numeric as base_price,
    coalesce(incoming.quantity,0)::numeric as scheduled_in,
    coalesce(outgoing.quantity,0)::numeric as scheduled_out,
    coalesce(nullif(previous.dynamic_price,0),(r->>'value')::numeric)::numeric as previous_price
  from cfg
  cross join lateral jsonb_array_elements(cfg.config->'resources') r
  left join sf on sf.resource_name=r->>'name'
  left join flows fl on fl.resource_name=r->>'name'
  left join outgoing on outgoing.resource_name=r->>'name'
  left join incoming on incoming.resource_name=r->>'name'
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

revoke all on function fauxlore.state_trade_forecast(integer) from public,anon,authenticated;

create or replace function fauxlore.trade_zone_forecast()
returns table(zone_id integer, zone_name text, resources jsonb, participants jsonb)
language sql
stable
security definer
set search_path to ''
as $fn$
with cfg as (
  select config from fauxlore.economy_parameters where singleton=true
),
latest as (
  select t.year,t.turn from fauxlore.trade_zone_resource_turns t order by t.year desc,t.turn desc limit 1
),
zoned as (
  select r.zone_id,r.resource_name,r.local_supply,r.demand,r.dynamic_price as previous_price,
    (res.value->>'value')::numeric as base_price
  from fauxlore.trade_zone_resource_turns r
  cross join latest l
  cross join cfg
  cross join lateral jsonb_array_elements(cfg.config->'resources') res(value)
  where r.year=l.year and r.turn=l.turn
    and res.value->>'name'=r.resource_name
    and (r.local_supply<>0 or r.demand<>0)
),
priced as (
  select z.*,
    fauxlore.trade_step_price(z.base_price,fauxlore.trade_resource_elasticity(z.resource_name),z.demand,z.local_supply,z.previous_price)::numeric as dynamic_price
  from zoned z
),
rows as (
  select p.*,
    floor(least(p.local_supply,p.demand)*p.dynamic_price)::numeric as local_turnover
  from priced p
),
zone_resources as (
  select r.zone_id,
    jsonb_agg(jsonb_build_object(
      'resource_name',r.resource_name,
      'local_supply',r.local_supply,
      'demand',r.demand,
      'balance',r.local_supply-r.demand,
      'base_price',r.base_price,
      'dynamic_price',r.dynamic_price,
      'price_trend',case when r.dynamic_price>r.previous_price then 'up'
                         when r.dynamic_price<r.previous_price then 'down'
                         else 'stable' end,
      'local_turnover',r.local_turnover,
      'incoming',0,
      'incoming_turnover',0
    ) order by r.resource_name) as resources
  from rows r group by r.zone_id
),
zone_turnover as (
  select r.zone_id, coalesce(sum(r.local_turnover),0)::numeric as turnover
  from rows r group by r.zone_id
),
latest_income as (
  select i.zone_id,i.state_id,i.influence,c.name as state_name,
    case when sum(i.influence) over (partition by i.zone_id)>0
      then i.influence/sum(i.influence) over (partition by i.zone_id) else 0 end as share
  from fauxlore.trade_zone_income_turns i
  cross join latest l
  join fauxlore.map_categories c on c.layer='states' and c.id=i.state_id
  where i.year=l.year and i.turn=l.turn and i.influence>0
),
zone_participants as (
  select li.zone_id,
    jsonb_agg(jsonb_build_object(
      'state_name',li.state_name,
      'state_id',li.state_id,
      'influence',li.influence,
      'share',li.share,
      'local_income',coalesce(zt.turnover,0)*li.share,
      'export_income',0
    ) order by li.influence desc,li.state_id) as participants
  from latest_income li
  left join zone_turnover zt on zt.zone_id=li.zone_id
  group by li.zone_id
)
select z.id,z.name,coalesce(zr.resources,'[]'::jsonb),coalesce(zp.participants,'[]'::jsonb)
from fauxlore.map_categories z
left join zone_resources zr on zr.zone_id=z.id
left join zone_participants zp on zp.zone_id=z.id
where z.layer='trade'
order by z.id
$fn$;

revoke all on function fauxlore.trade_zone_forecast() from public,anon,authenticated;

create or replace function fauxlore.state_trade_forecast_summary(target_state integer)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $fn$
declare
  rows_json jsonb;
  zones_json jsonb;
  duty numeric:=0;
  turnover numeric:=0;
  pool numeric:=0;
  estate jsonb;
  market numeric:=0;
  zone_factor numeric:=1;
  distributed jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(f) order by f.resource_name),'[]'::jsonb),
         coalesce(sum(f.duty_income),0),coalesce(sum(f.turnover),0)
    into rows_json,duty,turnover
  from fauxlore.state_trade_forecast(target_state) f;

  pool:=greatest(0,turnover-duty);
  estate:=jsonb_build_object(
    'Корона',duty,
    'Знать',floor(pool*10/85),
    'Духовенство',floor(pool*5/85),
    'Горожане',floor(pool*65/85),
    'Крестьяне',pool-floor(pool*10/85)-floor(pool*5/85)-floor(pool*65/85)
  );

  select coalesce(jsonb_agg(jsonb_build_object('id',z.zone_id,'name',z.zone_name,'resources',z.resources,'participants',z.participants_visible) order by z.zone_id),'[]'::jsonb)
    into zones_json
  from (
    select z.zone_id,z.zone_name,z.resources,z.participants,
      coalesce((select jsonb_agg(case when (p->>'state_id')::integer=target_state then p
          else p||'{"local_income":null,"export_income":null}'::jsonb end order by ord)
        from jsonb_array_elements(z.participants) with ordinality t(p,ord)),'[]'::jsonb) as participants_visible
    from fauxlore.trade_zone_forecast() z
    where exists(select 1 from jsonb_array_elements(z.participants) p where (p->>'state_id')::integer=target_state)
  ) z;

  zone_factor:=greatest(0,1+fauxlore.state_permanent_modifier_total(target_state,array['trade_zone_income'],null,null));
  select floor(coalesce(sum(case when (p->>'state_id')::integer=target_state
      then coalesce((p->>'local_income')::numeric,0)+coalesce((p->>'export_income')::numeric,0) else 0 end),0)*zone_factor)
    into market
  from jsonb_array_elements(zones_json) z,
       jsonb_array_elements(z->'participants') p;

  distributed:=jsonb_build_object(
    'Корона',floor(market*.15),
    'Знать',floor(market*.10),
    'Духовенство',floor(market*.05),
    'Горожане',floor(market*.65),
    'Крестьяне',market-floor(market*.15)-floor(market*.10)-floor(market*.05)-floor(market*.65)
  );

  return jsonb_build_object(
    'resources',rows_json,
    'internal_income',duty,
    'total_turnover',turnover,
    'estate_income_by_name',estate,
    'adjusted_internal_income',duty,
    'adjusted_estate_income',estate,
    'market_income',market,
    'zone_income_by_estate',distributed,
    'zones',zones_json
  );
end $fn$;

revoke all on function fauxlore.state_trade_forecast_summary(integer) from public,anon,authenticated;

do $migration$
declare
  def text;
  old_text text;
  new_text text;
begin
  def:=pg_get_functiondef('fauxlore.trade_overview_api(text,text,jsonb,uuid)'::regprocedure);
  if position('state_trade_forecast_summary' in def)=0 then
    old_text:=$old$    'current_resources',coalesce((select jsonb_agg(to_jsonb(f) order by f.resource_name) from fauxlore.state_resource_forecast(target_state) f),'[]'::jsonb),
    'resources',coalesce((select jsonb_agg(to_jsonb(r) order by r.resource_name)$old$;
    new_text:=$new$    'current_resources',coalesce((select jsonb_agg(to_jsonb(f) order by f.resource_name) from fauxlore.state_resource_forecast(target_state) f),'[]'::jsonb),
    'trade_forecast',fauxlore.state_trade_forecast_summary(target_state),
    'resources',coalesce((select jsonb_agg(to_jsonb(r) order by r.resource_name)$new$;
    if position(old_text in def)=0 then raise exception 'trade overflow forecast marker not found'; end if;
    def:=replace(def,old_text,new_text);
    execute def;
  end if;
end $migration$;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-17','2026.12.17.4','Единый торговый прогноз',
  'Таблица «Внутренняя торговля» теперь целиком рассчитывается одним SQL-прогнозом: баланс с поставками, доступно для договора, доля, экспорт в зоны, динамическая цена и внутренняя пошлина больше не пересчитываются отдельно в JS-проекции. Исправлены нулевой и заниженный баланс при оставленных в стране ресурсах: теперь он учитывает долю «Остаётся, %» и совпадает с доступным остатком. Колонка «Прибыль» переименована во «Внутреннюю пошлину», чтобы не путать её с доходом от торговых зон.',
  'fix'
where not exists(select 1 from fauxlore.changelog_entries where title='Единый торговый прогноз');

notify pgrst,'reload schema';

commit;
