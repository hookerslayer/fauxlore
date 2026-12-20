-- Базовая стоимость найма и содержания всех частей умножается на три.
-- Государственные, сословные и иные модификаторы применяются поверх,
-- поэтому канонические расчёты military_unit_cost_factor и military_upkeep_summary
-- менять не требуется.
update fauxlore.military_unit_catalog
set hire_cost = hire_cost * 3,
    upkeep = upkeep * 3,
    version = version + 1
where active
  and (hire_cost > 0 or upkeep > 0);
