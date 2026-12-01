-- Сокращение красителей до 120 и драгоценных металлов до 15.
-- Освободившиеся ячейки остаются пустыми, без замены другими ресурсами.
with keep_dyes as (
  select s.province_id
  from fauxlore.province_resources_slot s
  join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
  where s.slot=3 and c.name='Красители'
  order by (s.province_id*7919)%100003
  limit 120
)
delete from fauxlore.province_resources_slot s
using fauxlore.map_categories c
where s.slot=3 and c.layer='resources' and c.id=s.resource_id and c.name='Красители'
  and s.province_id not in (select province_id from keep_dyes);

with keep_precious as (
  select s.province_id
  from fauxlore.province_resources_slot s
  join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
  where s.slot=3 and c.name='Драгоценные металлы'
  order by (s.province_id*7919)%100003
  limit 15
)
delete from fauxlore.province_resources_slot s
using fauxlore.map_categories c
where s.slot=3 and c.layer='resources' and c.id=s.resource_id and c.name='Драгоценные металлы'
  and s.province_id not in (select province_id from keep_precious);

notify pgrst,'reload schema';
