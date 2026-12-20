-- Торговый прогноз и исполнение договоров.
-- 1) В таблице «Внутренняя торговля» импорт по договорам теперь прогнозный:
--    ожидаемые поступления по принятым действующим договорам, как и экспорт.
--    Баланс и доступный остаток учитывают этот ожидаемый ввоз.
-- 2) Исполнение договоров берёт стартовый излишек до вычета согласованных
--    объёмов и доли «Остаётся, %». Раньше trade_resource_surplus возвращал
--    остаток уже после всех договоров, и договор сравнивался с остатком,
--    из которого вычтена его собственная поставка. Из-за этого отправлялось
--    min(requested, surplus - requested) вместо min(requested, surplus).
begin;

drop function if exists fauxlore.state_resource_forecast(integer);

create function fauxlore.state_resource_forecast(target_state integer)
returns table(
  resource_name text,
  production numeric,
  consumption numeric,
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
    select resource_name, production, consumption, keep,
      greatest(0, production - consumption - contract_out + scheduled_in + actual_zone_import)::numeric residual,
      greatest(0, production - consumption + actual_contract_import + actual_zone_import)::numeric settlement_surplus
    from amounts
  )
  select resource_name, production, consumption,
    (residual*keep/100)::numeric available,
    keep::numeric keep_percent,
    (residual-residual*keep/100)::numeric zone_export,
    settlement_surplus
  from residuals
$fn$;

revoke all on function fauxlore.state_resource_forecast(integer) from public, anon, authenticated;

create or replace function fauxlore.trade_settlement_surplus(state_value integer, resource_value text)
returns numeric
language sql
stable
security definer
set search_path to ''
as $fn$
  select coalesce((select f.settlement_surplus from fauxlore.state_resource_forecast(state_value) f
    where f.resource_name=resource_value),0)
$fn$;

revoke all on function fauxlore.trade_settlement_surplus(integer,text) from public, anon, authenticated;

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
    coalesce(incoming.quantity,0)::numeric as contract_import,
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

revoke all on function fauxlore.state_trade_forecast(integer) from public, anon, authenticated;

create or replace function fauxlore.settle_trade_contracts_after_budget()
returns trigger
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  agreement fauxlore.trade_agreements; term jsonb; item jsonb; direction_value text; source_state integer; target_state integer;
  goods jsonb; requested numeric(14,2); sent numeric(14,2); received numeric(14,2); lost numeric(14,2);
  available numeric(14,2); balance_value numeric(14,2); neutral_count integer; passage integer; state_value integer;
  report_value jsonb; report_item jsonb; state_name text; treasury_total numeric(14,2);
  gold_sent numeric(14,2); gold_received numeric(14,2); resources_sent numeric(14,2); resources_received numeric(14,2);
  gold_loss numeric(14,2); resource_loss numeric(14,2);
begin
  create temporary table if not exists pg_temp.trade_turn_stock(
    state_id integer not null,resource_name text not null,available numeric(14,2) not null,
    primary key(state_id,resource_name)
  ) on commit drop;
  truncate pg_temp.trade_turn_stock;

  for agreement in
    select ta.* from fauxlore.trade_agreements ta
    where ta.status='accepted' and ta.accepted_year is not null and ta.accepted_turn is not null
      and (ta.accepted_year*10000+ta.accepted_turn)<=(new.year*10000+new.turn)
    order by ta.created_at,ta.id for update
  loop
    select count(*) into neutral_count
    from unnest(agreement.route_province_ids[2:array_length(agreement.route_province_ids,1)-1]) route(province_id)
    where not exists(select 1 from fauxlore.province_values v where v.province_id=route.province_id and v.layer='states')
      and not exists(select 1 from fauxlore.provinces p where p.id=route.province_id and p.occupation is not null);

    for passage in 1..2 loop
      if passage=1 then source_state:=agreement.from_state_id;target_state:=agreement.to_state_id;direction_value:='forward';goods:=agreement.terms->'from_goods';
      else source_state:=agreement.to_state_id;target_state:=agreement.from_state_id;direction_value:='reverse';goods:=agreement.terms->'to_goods';end if;
      for item in select value from jsonb_array_elements(coalesce(goods,'[]'::jsonb)) e(value) order by value->>'name' loop
        requested:=(item->>'quantity')::numeric;
        select stock.available into available from pg_temp.trade_turn_stock stock where state_id=source_state and resource_name=item->>'name' for update;
        if not found then
          available:=greatest(0,fauxlore.trade_settlement_surplus(source_state,item->>'name'));
          insert into pg_temp.trade_turn_stock(state_id,resource_name,available) values(source_state,item->>'name',available);
        end if;
        sent:=least(requested,available);received:=sent;
        if sent>0 then for state_value in 1..neutral_count loop received:=round(received*.95,2);end loop; end if;
        lost:=sent-received;
        update pg_temp.trade_turn_stock stock set available=stock.available-sent where state_id=source_state and resource_name=item->>'name';
        insert into pg_temp.trade_turn_stock as stock(state_id,resource_name,available) values(target_state,item->>'name',received)
          on conflict(state_id,resource_name) do update set available=stock.available+excluded.available;
        insert into fauxlore.trade_settlements(agreement_id,year,turn,direction,item_kind,item_name,requested,sent,received,lost)
          values(agreement.id,new.year,new.turn,direction_value,'resource',item->>'name',requested,sent,received,lost);
      end loop;
    end loop;

    for passage in 1..2 loop
      if passage=1 then source_state:=agreement.from_state_id;target_state:=agreement.to_state_id;direction_value:='forward';requested:=coalesce((agreement.terms->>'from_gold')::numeric,0);
      else source_state:=agreement.to_state_id;target_state:=agreement.from_state_id;direction_value:='reverse';requested:=coalesce((agreement.terms->>'to_gold')::numeric,0);end if;
      if requested>0 then
        insert into fauxlore.state_treasuries(state_id,estate,balance) values(source_state,'Корона',0) on conflict(state_id,estate) do nothing;
        insert into fauxlore.state_treasuries(state_id,estate,balance) values(target_state,'Корона',0) on conflict(state_id,estate) do nothing;
        select balance into balance_value from fauxlore.state_treasuries where state_id=source_state and estate='Корона' for update;
        sent:=least(requested,balance_value);received:=sent;
        if sent>0 then for state_value in 1..neutral_count loop received:=round(received*.95,2);end loop; end if;
        lost:=sent-received;
        if sent>0 then
          update fauxlore.state_treasuries set balance=balance-sent,updated_at=now() where state_id=source_state and estate='Корона';
          update fauxlore.state_treasuries set balance=balance+received,updated_at=now() where state_id=target_state and estate='Корона';
        end if;
        insert into fauxlore.trade_settlements(agreement_id,year,turn,direction,item_kind,item_name,requested,sent,received,lost)
          values(agreement.id,new.year,new.turn,direction_value,'gold','G',requested,sent,received,lost);
      end if;
    end loop;
  end loop;

  update fauxlore.state_profiles sp set treasury=(select coalesce(sum(st.balance),0) from fauxlore.state_treasuries st where st.state_id=sp.state_id)
    where exists(select 1 from fauxlore.trade_settlements ts join fauxlore.trade_agreements ta on ta.id=ts.agreement_id
      where ts.year=new.year and ts.turn=new.turn and sp.state_id in(ta.from_state_id,ta.to_state_id));

  select report into report_value from fauxlore.turn_economy_reports where year=new.year and turn=new.turn for update;
  for state_value in
    select distinct state_id from (
      select ta.from_state_id state_id from fauxlore.trade_settlements ts join fauxlore.trade_agreements ta on ta.id=ts.agreement_id where ts.year=new.year and ts.turn=new.turn
      union select ta.to_state_id from fauxlore.trade_settlements ts join fauxlore.trade_agreements ta on ta.id=ts.agreement_id where ts.year=new.year and ts.turn=new.turn
    ) parties order by state_id
  loop
    select c.name into state_name from fauxlore.map_categories c where c.layer='states' and c.id=state_value;
    select coalesce(sum(st.balance),0) into treasury_total from fauxlore.state_treasuries st where st.state_id=state_value;
    select coalesce(sum(case when ts.item_kind='gold' and sender.state_id=state_value then ts.sent else 0 end),0),
      coalesce(sum(case when ts.item_kind='gold' and receiver.state_id=state_value then ts.received else 0 end),0),
      coalesce(sum(case when ts.item_kind='resource' and sender.state_id=state_value then ts.sent else 0 end),0),
      coalesce(sum(case when ts.item_kind='resource' and receiver.state_id=state_value then ts.received else 0 end),0),
      coalesce(sum(case when ts.item_kind='gold' then ts.lost else 0 end),0),
      coalesce(sum(case when ts.item_kind='resource' then ts.lost else 0 end),0)
      into gold_sent,gold_received,resources_sent,resources_received,gold_loss,resource_loss
    from fauxlore.trade_settlements ts join fauxlore.trade_agreements ta on ta.id=ts.agreement_id
    cross join lateral (select case when ts.direction='forward' then ta.from_state_id else ta.to_state_id end state_id) sender
    cross join lateral (select case when ts.direction='forward' then ta.to_state_id else ta.from_state_id end state_id) receiver
    where ts.year=new.year and ts.turn=new.turn and state_value in(ta.from_state_id,ta.to_state_id);
    if exists(select 1 from jsonb_array_elements(coalesce(report_value,'[]'::jsonb)) entry(value) where (value->>'id')::integer=state_value) then
      select coalesce(jsonb_agg(case when (value->>'id')::integer=state_value then value||jsonb_build_object(
        'trade_gold_sent',gold_sent,'trade_gold_received',gold_received,'trade_resource_units_sent',resources_sent,
        'trade_resource_units_received',resources_received,'trade_gold_losses',gold_loss,'trade_resource_losses',resource_loss,
        'closing_treasury',treasury_total,'tax_buckets',coalesce(value->'tax_buckets','{}'::jsonb)||jsonb_build_object('Корона',
          coalesce((select balance from fauxlore.state_treasuries where state_id=state_value and estate='Корона'),0))) else value end order by ord),'[]'::jsonb)
        into report_value from jsonb_array_elements(report_value) with ordinality rows(value,ord);
    else
      report_value:=coalesce(report_value,'[]'::jsonb)||jsonb_build_array(jsonb_build_object('id',state_value,'name',state_name,'province_count',0,
        'gross_taxes',0,'crown_taxes',0,'estate_taxes',0,'tax_buckets',jsonb_build_object('Корона',
          coalesce((select balance from fauxlore.state_treasuries where state_id=state_value and estate='Корона'),0)),
        'tax_details','[]'::jsonb,'trade_gold_sent',gold_sent,'trade_gold_received',gold_received,
        'trade_resource_units_sent',resources_sent,'trade_resource_units_received',resources_received,
        'trade_gold_losses',gold_loss,'trade_resource_losses',resource_loss,'closing_treasury',treasury_total));
    end if;
  end loop;
  update fauxlore.turn_economy_reports set report=coalesce(report_value,'[]'::jsonb) where year=new.year and turn=new.turn;
  return null;
end $fn$;

revoke all on function fauxlore.settle_trade_contracts_after_budget() from public, anon, authenticated;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-19','2026.12.19.1','Торговые договоры: поставки доходят до получателя',
  'Импорт в таблице «Внутренняя торговля» теперь показывает ожидаемые поставки по действующим договорам — так же, как экспорт, поэтому сразу видно, что стороны получат при расчёте хода. Исправлено и само исполнение договоров: раньше согласованный объём вычитался из доступного излишка дважды, поэтому поставка приходила меньше согласованной или не приходила вовсе. Теперь договор исполняется из всего доступного излишка, а полученные товары могут участвовать в следующих договорах того же хода.',
  'fix'
where not exists(select 1 from fauxlore.changelog_entries where title='Торговые договоры: поставки доходят до получателя');

notify pgrst,'reload schema';

commit;
