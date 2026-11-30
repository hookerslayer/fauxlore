-- Independent province parameters: relief, landform and soil.
-- terrain_type is retained as the legacy mechanics input for movement,
-- attrition and colonization until those rules are migrated separately.

alter table fauxlore.provinces
  add column if not exists relief text,
  add column if not exists landform text,
  add column if not exists soil text;

alter table fauxlore.provinces
  drop constraint if exists provinces_relief_check,
  drop constraint if exists provinces_landform_check,
  drop constraint if exists provinces_soil_check;

alter table fauxlore.provinces
  add constraint provinces_relief_check check (relief is null or relief in ('plains','hills','mountains','high_mountains')),
  add constraint provinces_landform_check check (landform is null or landform in ('none','forest','marsh','ephemeral_wastes')),
  add constraint provinces_soil_check check (soil is null or soil in ('chernozem','meadow','poor','stony'));

-- Existing forests and marshes become landform values. The old terrain_type
-- keeps their movement/attrition meaning until a later mechanics migration.
update fauxlore.provinces
set relief = case terrain_type
  when 'hills' then 'hills'
  when 'mountains' then 'mountains'
  when 'high_mountains' then 'high_mountains'
  else 'plains'
end,
landform = case terrain_type
  when 'forest' then 'forest'
  when 'marsh' then 'marsh'
  else 'none'
end
where kind = 'land' and relief is null;

-- Soil is intentionally left NULL: the administrator fills it manually.

do $migration$
declare
  definition text;
  marker text;
  addition text;
begin
  definition := pg_get_functiondef('fauxlore.normalize(text,jsonb)'::regprocedure);
  marker := $m$  elsif field='terrain_type' then$m$;
  if position(marker in definition) = 0 then
    raise exception 'Province normalize terrain branch not found';
  end if;
  addition := $m$  elsif field='relief' then
    if value='null' or t is null then return 'null'::jsonb; end if;
    if t not in ('plains','hills','mountains','high_mountains') then
      raise sqlstate '22023' using message='Неизвестный рельеф'; end if;
    return to_jsonb(t);
  elsif field='landform' then
    if value='null' or t is null then return 'null'::jsonb; end if;
    if t not in ('none','forest','marsh','ephemeral_wastes') then
      raise sqlstate '22023' using message='Неизвестная местность'; end if;
    return to_jsonb(t);
  elsif field='soil' then
    if value='null' or t is null then return 'null'::jsonb; end if;
    if t not in ('chernozem','meadow','poor','stony') then
      raise sqlstate '22023' using message='Неизвестная почва'; end if;
    return to_jsonb(t);
$m$;
  definition := replace(definition, marker, addition || marker);
  execute definition;

  definition := pg_get_functiondef('fauxlore.edit_province(integer,jsonb)'::regprocedure);
  marker := $m$control=p.control,occupation=p.occupation,terrain_type=p.terrain_type,$m$;
  if position(marker in definition) = 0 then
    raise exception 'Province edit update fragment not found';
  end if;
  definition := replace(definition, marker,
    marker || chr(10) || '    relief=p.relief,landform=p.landform,soil=p.soil,');
  execute definition;

  definition := pg_get_functiondef('fauxlore.map_payload()'::regprocedure);
  marker := $m$'terrain_type','has_capital_marker'$m$;
  if position(marker in definition) = 0 then
    raise exception 'Map payload field list not found';
  end if;
  definition := replace(definition, marker,
    $m$'terrain_type','relief','landform','soil','has_capital_marker'$m$);
  execute definition;
end
$migration$;

update fauxlore._settings
set value_json = to_jsonb((value_json#>>'{}')::bigint + 1)
where key = 'data_revision';

notify pgrst, 'reload schema';
