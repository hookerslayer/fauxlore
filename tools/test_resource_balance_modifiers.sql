-- Resource modifier status must follow the current balance, including actual trade flows.
-- Runs in a transaction and does not modify data.
begin;

do $check$
declare
  bad integer;
begin
  select count(*) into bad
  from (
    select s.id
    from fauxlore.map_categories s
    cross join lateral fauxlore.state_resource_balances(s.id) b
    where s.layer='states'
    group by s.id
    having count(*)<>19
  ) invalid;
  if bad>0 then raise exception 'Неполный текущий баланс у % государств', bad; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_resource_balances(s.id) b
  where s.layer='states'
    and b.amount<>fauxlore.trade_resource_surplus_base(s.id,b.resource_name);
  if bad>0 then raise exception 'Баланс не совпадает с текущим прогнозом: %', bad; end if;

  select count(*) into bad
  from fauxlore.map_categories s
  cross join lateral fauxlore.state_resource_consumption(s.id,true) c
  cross join lateral fauxlore.state_resource_balances(s.id) b
  where s.layer='states' and c.resource_name=b.resource_name
    and b.status<>(case when c.consumption<=0 then 'normal'
      when b.amount < -c.consumption/2 then 'deficit'
      when b.amount >= c.consumption/2 then 'surplus'
      else 'normal' end);
  if bad>0 then raise exception 'Неверный порог статуса ресурса: %', bad; end if;

  select count(*) into bad
  from fauxlore.state_resource_modifier_rows((select id from fauxlore.map_categories where layer='states' order by id limit 1)) row_value;
  if bad<1 then raise exception 'Ресурсные модификаторы не сформированы'; end if;

  raise notice 'Current resource balance modifier checks passed';
end $check$;

rollback;
