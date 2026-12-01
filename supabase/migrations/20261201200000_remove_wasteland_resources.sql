-- Этап 2.2g: удаление ресурсов «Магическая пустошь» и «Эфемерная пустошь».
-- Местность ephemeral_wastes и сами провинции сохраняются; ячейки уже без них.
delete from fauxlore.province_values
where layer='resources' and category_id in (23,24);

update fauxlore.economy_parameters
set config=jsonb_set(config,'{resources}',coalesce((
  select jsonb_agg(r)
  from jsonb_array_elements(config->'resources') r
  where r->>'name' not in ('Магическая пустошь','Эфемерная пустошь')
),'[]'::jsonb))
where singleton=true;

delete from fauxlore.map_categories
where layer='resources' and id in (23,24) and name in ('Магическая пустошь','Эфемерная пустошь');

notify pgrst,'reload schema';
