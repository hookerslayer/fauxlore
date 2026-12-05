-- Полное удаление межрыночных потоков: переписываем оставшиеся отчётные
-- функции без ссылок на trade_interzone_settlements и удаляем таблицу.
begin;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  fn:=replace(fn,$old$
      union all select buyer_state_id,resource_name,quantity,0
        from fauxlore.trade_interzone_settlements where year=new.year and turn=new.turn
      union all select seller_state_id,resource_name,0,quantity
        from fauxlore.trade_interzone_settlements where year=new.year and turn=new.turn$old$,'');
  fn:=replace(fn,$old$
      coalesce((select sum(quantity) from fauxlore.trade_interzone_settlements
        where year=new.year and turn=new.turn and to_zone_id=rec.zone_id and resource_name=rec.resource_name),0),$old$,'      0,');
  fn:=replace(fn,$old$
      coalesce((select sum(quantity) from fauxlore.trade_interzone_settlements
        where year=new.year and turn=new.turn and from_zone_id=rec.zone_id and resource_name=rec.resource_name),0),$old$,'      0,');
  fn:=replace(fn,$old$
        rec.demand,rec.local_supply+coalesce((select sum(quantity) from fauxlore.trade_interzone_settlements
          where year=new.year and turn=new.turn and to_zone_id=rec.zone_id and resource_name=rec.resource_name),0),$old$,'        rec.demand,rec.local_supply,');
  fn:=replace(fn,$old$
  update fauxlore.trade_interzone_settlements flow set
    unit_price=dest.dynamic_price,amount=floor(flow.quantity*dest.dynamic_price)
  from fauxlore.trade_zone_resource_turns dest
  where flow.year=new.year and flow.turn=new.turn
    and dest.year=flow.year and dest.turn=flow.turn and dest.zone_id=flow.to_zone_id
    and dest.resource_name=flow.resource_name;$old$,'');
  fn:=replace(fn,$old$
    select coalesce(sum(amount),0) into export_value
      from fauxlore.trade_interzone_settlements where year=new.year and turn=new.turn and from_zone_id=zone_row.zone_id;$old$,'    export_value:=0;');
  if position('trade_interzone_settlements' in fn)>0 then raise exception 'finish_trade_value_turn still references interzone'; end if;
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.report_food_security_after_turn()'::regprocedure);
  fn:=replace(fn,$old$
      union all
      select buyer_state_id,resource_name,quantity from fauxlore.trade_interzone_settlements where year=new.year and turn=new.turn
      union all
      select seller_state_id,resource_name,-quantity from fauxlore.trade_interzone_settlements where year=new.year and turn=new.turn$old$,'');
  if position('trade_interzone_settlements' in fn)>0 then raise exception 'report_food_security_after_turn still references interzone'; end if;
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.turn_snapshot_payload()'::regprocedure);
  fn:=regexp_replace(fn,E'\\s*''trade_interzone_settlements'',[^\\n]*\\n','','n');
  if position('trade_interzone_settlements' in fn)>0 then raise exception 'turn_snapshot_payload still references interzone'; end if;
  execute fn;
end $patch$;

create or replace function fauxlore.trade_overview_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $function$
declare actor fauxlore.accounts; target_state integer; latest_year integer; latest_turn integer;
begin
  if path !~ '^(my|admin)/states/[0-9]+/trade-overview$' or method<>'GET' or body<>'{}'::jsonb
    then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  target_state:=split_part(path,'/',3)::integer;
  if split_part(path,'/',1)='admin' and actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states
    where account_id=actor.id and layer='states' and state_id=target_state)
    then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  select year,turn into latest_year,latest_turn from fauxlore.trade_state_resource_turns
    order by year desc,turn desc limit 1;
  return jsonb_build_object('year',latest_year,'turn',latest_turn,
    'internal_income',coalesce((select sum(duty_income) from fauxlore.trade_state_resource_turns where year=latest_year and turn=latest_turn and state_id=target_state),0),
    'zone_income',coalesce((select sum(local_income) from fauxlore.trade_zone_income_turns where year=latest_year and turn=latest_turn and state_id=target_state),0),
    'current_resources',coalesce((select jsonb_agg(to_jsonb(f) order by f.resource_name) from fauxlore.state_resource_forecast(target_state) f),'[]'::jsonb),
    'resources',coalesce((select jsonb_agg(to_jsonb(r) order by r.resource_name)
      from fauxlore.trade_state_resource_turns r where r.year=latest_year and r.turn=latest_turn and r.state_id=target_state),'[]'::jsonb),
    'zones',coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'name',z.name,
      'internal_income',coalesce((select sum(duty_income) from fauxlore.trade_state_resource_turns where year=latest_year and turn=latest_turn and state_id=target_state),0),
      'zone_income',coalesce((select sum(local_income) from fauxlore.trade_zone_income_turns where year=latest_year and turn=latest_turn and state_id=target_state),0),
      'current_resources',coalesce((select jsonb_agg(to_jsonb(f) order by f.resource_name) from fauxlore.state_resource_forecast(target_state) f),'[]'::jsonb),
      'resources',coalesce((select jsonb_agg(to_jsonb(r) order by r.resource_name)
        from fauxlore.trade_zone_resource_turns r where r.year=latest_year and r.turn=latest_turn and r.zone_id=z.id),'[]'::jsonb),
      'participants',coalesce((select jsonb_agg(to_jsonb(i)||jsonb_build_object('state_name',c.name) order by i.influence desc,i.state_id)
        from fauxlore.trade_zone_income_turns i join fauxlore.map_categories c on c.layer='states' and c.id=i.state_id
        where i.year=latest_year and i.turn=latest_turn and i.zone_id=z.id),'[]'::jsonb))
      order by z.id) from fauxlore.map_categories z where z.layer='trade'
      and exists(select 1 from fauxlore.provinces p join fauxlore.province_values zv on zv.province_id=p.id and zv.layer='trade'
        join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
        where p.kind='land' and zv.category_id=z.id and (ov.category_id=target_state
          or lower(p.occupation)=(select lower(name) from fauxlore.map_categories where layer='states' and id=target_state)))),'[]'::jsonb),
    'flows','[]'::jsonb);
end $function$;

drop table if exists fauxlore.trade_interzone_settlements;
notify pgrst,'reload schema';
commit;
