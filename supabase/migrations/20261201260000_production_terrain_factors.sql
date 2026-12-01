-- Дополнительные коэффициенты производства: климат, рельеф, местность и почва.
create or replace function fauxlore.province_slot_output(province_key integer)
returns table(slot smallint, resource_name text, amount numeric)
language sql stable security definer set search_path='' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  prov as (
    select p.id,p.population,p.development,p.occupation,p.landform,p.relief,p.soil,
      climate.name as climate_name,
      ov.category_id as owner_id,
      case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,''))
        then occupier.id else ov.category_id end as controller_id,
      coalesce(owner_profile.crime,.2) as crime,
      coalesce(rule.control_cap,100) as control_cap,
      coalesce(rule.slot1_factor,0) as f1,
      coalesce(rule.slot2_factor,0) as f2,
      coalesce(rule.slot3_factor,0) as f3
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    left join fauxlore.state_profiles owner_profile on owner_profile.state_id=ov.category_id
    left join fauxlore.province_type_rules rule on rule.province_type=p.province_class
    left join fauxlore.province_values cv on cv.province_id=p.id and cv.layer='climate'
    left join fauxlore.map_categories climate on climate.layer='climate' and climate.id=cv.category_id
    where p.id=province_key and p.kind='land'
  ),
  slots as (
    select s.slot,c.name as resource_name,
      case s.slot when 1 then prov.f1 when 2 then prov.f2 else prov.f3 end as slot_factor,
      prov.*
    from fauxlore.province_resources_slot s
    join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    cross join prov
    where s.province_id=province_key
  )
  select slots.slot, slots.resource_name,
    floor(greatest(slots.population,0)::numeric*(rc.r->>'production')::numeric*slots.slot_factor*
      least(coalesce(fauxlore.effective_province_control(slots.id,null),100),slots.control_cap)/100*
      greatest(0,coalesce(slots.development,100))::numeric/100*
      coalesce(fauxlore.group_status_effect(slots.controller_id,'race',
        (select category_id from fauxlore.province_values where province_id=slots.id and layer='races'),'production'),1)*
      coalesce(fauxlore.group_status_effect(slots.controller_id,'religion',
        (select category_id from fauxlore.province_values where province_id=slots.id and layer='religions'),'production'),1)*
      (1-fauxlore.effective_social_rate(slots.owner_id,'crime',slots.crime))*
      greatest(0,1+fauxlore.state_permanent_modifier_total(slots.controller_id,
        array['production','urban_production','regional_production','metal_production','ephemera_production'],
        slots.id,slots.resource_name)+fauxlore.province_production_bonus(slots.id,slots.controller_id))*
      case when slots.occupation is not null and lower(slots.occupation)<>lower(coalesce((select name from fauxlore.map_categories where layer='states' and id=slots.owner_id),''))
        then coalesce((cfg.config->>'occupationMultiplier')::numeric,.5) else 1 end*
      case slots.climate_name when 'Холодный' then .8 when 'Тропический' then 1.2 else 1 end*
      case slots.relief when 'hills' then .95 when 'mountains' then .85 when 'high_mountains' then .75 else 1 end*
      case slots.landform when 'forest' then .85 when 'marsh' then .6 when 'ephemeral_wastes' then 0 else 1 end*
      case when slots.slot=1 and slots.resource_name not in ('Морепродукты','Животноводство')
        then case slots.soil when 'chernozem' then 1.65 when 'poor' then .8 when 'stony' then .6 else 1 end
        else 1 end)::numeric as amount
  from slots
  cross join cfg
  cross join lateral (
    select r from jsonb_array_elements(cfg.config->'resources') r
    where r->>'name'=slots.resource_name limit 1
  ) rc
  order by slots.slot
$fn$;
notify pgrst,'reload schema';
