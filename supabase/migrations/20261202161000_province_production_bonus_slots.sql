-- Бонусы производства по ресурсу берутся из занятых ячеек.
create or replace function fauxlore.province_production_bonus(province_key integer, state_value integer)
returns numeric language sql stable security definer set search_path='' as $function$
  select coalesce(
    (case when sp.principles->>'economy'='Крепостничество' then .50 else 0 end)
    +(case when sp.principles->>'economy'='Работорговля' then 1 else 0 end)
    -(case when sp.principles->>'economy'='Корсарство' then .20 else 0 end)
    +(case when sp.principles->>'structure'='Ленное право' and p.province_class in ('Поселение','Городок') then .10 else 0 end)
    +(case when (sp.principles->>'structure'='Консорциум' or sp.principles->>'economy'='Гильдии')
             and p.province_class in ('Городок','Город','Столица') then .20 else 0 end)
    +(case when race.name='Дварфы' and resource.name in ('Металлы','Драгоценные металлы') then .20 else 0 end)
    +(case when race.name='Полуэльфы' and resource.name='Эфемера' then 3 else 0 end),0)
  from fauxlore.provinces p
  left join fauxlore.state_profiles sp on sp.state_id=state_value
  left join fauxlore.province_values rv on rv.province_id=p.id and rv.layer='races'
  left join fauxlore.map_categories race on race.layer='races' and race.id=rv.category_id
  left join lateral (
    select c.name
    from fauxlore.province_resources_slot s
    join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    where s.province_id=p.id
    order by s.slot desc limit 1
  ) resource on true
  where p.id=province_key
$function$;
notify pgrst,'reload schema';
