-- Этап 2.2b: агрегат производства государства по трём ячейкам.
-- Читает только теневые таблицы и класс провинции; живые формулы пока не тронуты.
create or replace function fauxlore.state_slot_output(target_state integer)
returns table(resource_name text, amount numeric)
language sql stable security definer set search_path='' as $fn$
  select o.resource_name, sum(o.amount)::numeric as amount
  from fauxlore.provinces p
  join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states' and ov.category_id=target_state
  cross join lateral fauxlore.province_slot_output(p.id) o
  where p.kind='land'
  group by o.resource_name
  order by o.resource_name
$fn$;
revoke all on function fauxlore.state_slot_output(integer) from public,anon,authenticated;
