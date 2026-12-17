-- Проверка, что ресурсные модификаторы учитывают фактический импорт/экспорт.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_resource_modifier_import.sql
-- Скрипт выполняется в транзакции и завершается откатом.
begin;

do $check$
declare
  candidate record;
  matching integer;
  confirmed integer:=0;
begin
  -- Ищем ресурс, у которого фактический торговый поток меняет статус
  -- относительно чистого производства минус потребление. Для его
  -- фактического статуса должен существовать сформированный модификатор.
  for candidate in
    with latest as (
      select year,turn from fauxlore.trade_state_resource_turns
      order by year desc,turn desc limit 1
    ),
    flows as (
      select t.state_id,t.resource_name,
        coalesce(t.contract_import,0)+coalesce(t.zone_import,0)
        -coalesce(t.contract_export,0)-coalesce(t.zone_export,0) as net
      from fauxlore.trade_state_resource_turns t cross join latest l
      where t.year=l.year and t.turn=l.turn
    ),
    actual as (
      select s.id as state_id,b.resource_name,b.status,c.consumption,
        coalesce(f.net,0) as net,
        case
          when c.consumption<=0 then 'normal'
          when b.amount-coalesce(f.net,0)<-c.consumption/2 then 'deficit'
          when b.amount-coalesce(f.net,0)>=c.consumption/2 then 'surplus'
          else 'normal'
        end as status_without_trade
      from fauxlore.map_categories s
      cross join lateral fauxlore.state_resource_balances(s.id) b
      join lateral fauxlore.state_resource_consumption(s.id,true) c
        on c.resource_name=b.resource_name
      left join flows f on f.state_id=s.id and f.resource_name=b.resource_name
      where s.layer='states'
    )
    select * from actual
    where status in ('deficit','surplus') and status<>status_without_trade
    order by state_id,resource_name
  loop
    select count(*) into matching
    from jsonb_array_elements(fauxlore.state_resource_modifier_rows(candidate.state_id)) m
    where m->>'source_kind'='resource'
      and m->>'source'=candidate.resource_name
      and m->>'duration'=case candidate.status
        when 'deficit' then 'Пока дефицит' else 'Пока профицит' end;
    if matching>0 then
      if exists(
        select 1
        from jsonb_array_elements(fauxlore.state_resource_modifier_rows(candidate.state_id)) m
        where m->>'source_kind'='resource'
          and m->>'source'=candidate.resource_name
          and m->>'duration'=case candidate.status
            when 'deficit' then 'Пока профицит' else 'Пока дефицит' end
      ) then
        raise exception 'У ресурса % государства % сформированы модификаторы обоих статусов',
          candidate.resource_name,candidate.state_id;
      end if;
      confirmed:=confirmed+1;
      exit;
    end if;
  end loop;

  if confirmed=0 then
    raise exception 'Не найден ресурс, у которого импорт меняет статус и модификатор сформирован по фактическому статусу';
  end if;
  raise notice 'Resource modifier import checks passed';
end $check$;

rollback;
