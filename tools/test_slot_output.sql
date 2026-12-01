-- Проверка серверного расчёта по трём ячейкам.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_slot_output.sql
-- Работает в транзакции с откатом, данные не меняет.
begin;

do $check$
declare
  bad integer;
  sample integer[];
begin
  select count(*) into bad
  from fauxlore.province_resources_slot s
  join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
  where s.slot=1 and c.name not in ('Зерно','Морепродукты','Животноводство','Фрукты');
  if bad>0 then raise exception 'Первая ячейка не еда: %', bad; end if;

  select count(*) into bad from (
    select province_id,resource_id,count(*) c
    from fauxlore.province_resources_slot group by 1,2 having count(*)>1
  ) duplicates;
  if bad>0 then raise exception 'Дубли ресурсов в провинции: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_resources_slot s
  join fauxlore.provinces p on p.id=s.province_id
  where p.landform='ephemeral_wastes' and s.slot>1;
  if bad>0 then raise exception 'У эфемерной пустоши есть 2/3 ячейки: %', bad; end if;

  select array_agg(id) into sample
  from (select id from fauxlore.provinces
        where kind='land' and coalesce(population,0)>0
        order by id limit 300) x;

  select count(*) into bad
  from unnest(sample) id
  where not exists(select 1 from fauxlore.province_slot_output(id));
  if bad>0 then raise exception 'Нет расчёта для % провинций выборки', bad; end if;

  select count(*) into bad
  from unnest(sample) id
  cross join lateral fauxlore.province_slot_output(id) o
  where o.amount<0;
  if bad>0 then raise exception 'Отрицательное производство: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_type_proposal t
  cross join lateral fauxlore.province_slot_output(t.province_id) o
  where t.province_type='Поселение' and o.slot=2 and o.amount<>0;
  if bad>0 then raise exception 'Поселение производит вторую ячейку: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_type_proposal t
  cross join lateral fauxlore.province_slot_output(t.province_id) o
  where t.province_type='Городок' and o.slot=3 and o.amount<>0;
  if bad>0 then raise exception 'Городок производит третью ячейку: %', bad; end if;

  raise notice 'Slot output checks passed on % sample provinces', cardinality(sample);
end $check$;

rollback;
