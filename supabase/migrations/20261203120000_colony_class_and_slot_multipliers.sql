-- Colony class and the new slot multipliers.
-- Historical completed missions stay in their current class; only active
-- colonies and colonies completed after this migration become Колония.

alter table fauxlore.provinces
  add column if not exists colony_turns_remaining smallint;

alter table fauxlore.provinces
  drop constraint if exists provinces_colony_turns_check;
alter table fauxlore.provinces
  add constraint provinces_colony_turns_check
  check (colony_turns_remaining is null or colony_turns_remaining between 0 and 4);

update fauxlore.province_type_rules r
set control_cap = v.control_cap,
    slot1_factor = v.slot1_factor,
    slot2_factor = v.slot2_factor,
    slot3_factor = v.slot3_factor
from (values
  ('Колония',   20::smallint, 0.50::numeric, 0.00::numeric, 0.00::numeric),
  ('Поселение', 60::smallint, 1.00::numeric, 0.35::numeric, 0.35::numeric),
  ('Городок',   80::smallint, 1.00::numeric, 0.70::numeric, 0.50::numeric),
  ('Город',    100::smallint, 1.00::numeric, 1.00::numeric, 0.70::numeric),
  ('Столица',  100::smallint, 1.00::numeric, 1.00::numeric, 1.00::numeric)
) as v(province_type, control_cap, slot1_factor, slot2_factor, slot3_factor)
where r.province_type = v.province_type;

-- Active missions are colonies even before the province is transferred to
-- the state. Completed historical missions intentionally keep their class.
update fauxlore.provinces p
set province_class = 'Колония',
    colony_turns_remaining = null
where p.kind = 'land'
  and exists (
    select 1 from fauxlore.colonization_missions m
    where m.province_id = p.id and m.status = 'active'
  );

do $migration$
declare
  definition text;
  marker text;
  replacement text;
begin
  -- When a mission starts, the target is a colony.
  definition := pg_get_functiondef('fauxlore.colonization_api(text,integer,jsonb)'::regprocedure);
  if position('colony_turns_remaining' in definition) = 0 then
    marker := $m$returning id into mission_key;$m$;
    if position(marker in definition) = 0 then
      raise exception 'colonization_api mission insert marker not found';
    end if;
    replacement := marker || E'\n      update fauxlore.provinces set province_class=''Колония'',colony_turns_remaining=null where id=target_key;';
    definition := replace(definition, marker, replacement);
    execute definition;
  end if;

  -- Count down already completed colonies at the start of a turn. Newly
  -- completed colonies get four turns and are not decremented in this same
  -- trigger invocation.
  definition := pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);
  if position('colony_turns_remaining' in definition) = 0 then
    marker := $m$  for m in select cm.* from fauxlore.colonization_missions cm where cm.status='active' order by cm.id for update loop$m$;
    if position(marker in definition) = 0 then
      raise exception 'advance_colonization_missions loop marker not found';
    end if;
    replacement :=
      $m$  update fauxlore.provinces
  set colony_turns_remaining = case when colony_turns_remaining > 0 then colony_turns_remaining - 1 else 0 end
  where kind = 'land' and province_class = 'Колония' and colony_turns_remaining is not null;

  update fauxlore.provinces
  set province_class = 'Поселение', colony_turns_remaining = null
  where kind = 'land' and province_class = 'Колония' and colony_turns_remaining = 0;

$m$ || marker;
    definition := replace(definition, marker, replacement);
    execute definition;
  end if;

  definition := pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);
  if position('colony_turns_remaining = 4' in definition) = 0 then
    marker := $m$      update fauxlore.provinces p set province_type=case when exists$m$;
    if position(marker in definition) = 0 then
      raise exception 'advance_colonization_missions success update marker not found';
    end if;
    replacement :=
      $m$      update fauxlore.provinces set province_class='Колония', colony_turns_remaining=4 where id=m.province_id;
$m$ || marker;
    definition := replace(definition, marker, replacement);
    execute definition;
  end if;

  definition := pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);
  marker := $m$      select name into state_name from fauxlore.map_categories where layer='states' and id=m.state_id;$m$;
  if position(marker in definition) = 0 then
    raise exception 'advance_colonization_missions failure marker not found';
  end if;
  replacement :=
    $m$      update fauxlore.provinces
      set province_class='Поселение', colony_turns_remaining=null
      where id=m.province_id
        and not exists(select 1 from fauxlore.province_values ov where ov.province_id=m.province_id and ov.layer='states');
$m$ || marker;
  definition := replace(definition, marker, replacement);
  execute definition;

  definition := pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);
  definition := replace(definition, ' теперь принадлежит государству и стала регионом.', ' теперь принадлежит государству и стала колонией.');
  execute definition;
end
$migration$;

notify pgrst, 'reload schema';
