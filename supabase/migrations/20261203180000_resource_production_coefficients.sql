-- Resource production coefficients.
-- Server production reads these values from economy_parameters.config.resources.
do $migration$
declare
  item record;
  resource_index integer;
  changed integer;
begin
  for item in
    select * from (values
      ('Зерно', 0.40::numeric),
      ('Лес', 0.20::numeric),
      ('Морепродукты', 0.25::numeric),
      ('Животноводство', 0.15::numeric),
      ('Фрукты', 0.10::numeric),
      ('Селитра', 0.05::numeric)
    ) as values_table(name, production)
  loop
    select ordinality - 1 into resource_index
    from fauxlore.economy_parameters p,
      jsonb_array_elements(p.config->'resources') with ordinality entry(resource, ordinality)
    where p.singleton = true and entry.resource->>'name' = item.name;

    if resource_index is null then
      raise exception 'Resource coefficient target not found: %', item.name;
    end if;

    update fauxlore.economy_parameters
    set config = jsonb_set(config, array['resources', resource_index::text, 'production'], to_jsonb(item.production), false)
    where singleton = true;
    get diagnostics changed = row_count;
    if changed <> 1 then
      raise exception 'Resource coefficient update changed % rows for %', changed, item.name;
    end if;
  end loop;
end
$migration$;

notify pgrst, 'reload schema';
