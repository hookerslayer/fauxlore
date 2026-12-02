-- Развитие по ресурсу берётся из занятых ячеек, а не из старого слоя resources.
create or replace function fauxlore.apply_permanent_development_on_turn()
returns trigger language plpgsql security definer set search_path='' as $function$
declare p record; growth_value numeric; cap_value numeric; accumulated numeric; whole_gain integer;
begin
  if (new.year,new.turn)=(old.year,old.turn) then return new; end if;
  for p in select province.id,owner.category_id state_id,province.province_class,
      province.development,province.development_fraction,resource.name resource_name
    from fauxlore.provinces province
    join fauxlore.province_values owner on owner.province_id=province.id and owner.layer='states'
    left join lateral (
      select c.name
      from fauxlore.province_resources_slot s
      join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
      where s.province_id=province.id
      order by s.slot desc limit 1
    ) resource on true
    where province.kind='land' order by province.id
  loop
    growth_value:=fauxlore.state_permanent_modifier_total(p.state_id,
      array['development','urban_development','regional_development','forest_development','livestock_development',
        'metal_development','precious_development','ephemera_development'],p.id,p.resource_name);
    if growth_value=0 or p.development is null then continue; end if;
    cap_value:=null;
    if p.province_class in ('Поселение','Городок') then
      select min((m->>'value')::numeric) into cap_value
      from jsonb_array_elements(fauxlore.state_permanent_modifiers(p.state_id)) m
      where m->>'key'='regional_development_cap' and m->>'condition'='Максимум';
    end if;
    select least(coalesce(cap_value,1e12),min((m->>'value')::numeric)) into cap_value
      from jsonb_array_elements(fauxlore.state_permanent_modifiers(p.state_id)) m
      where m->>'key'='development_cap' and m->>'condition'='Максимум';
    growth_value:=least(growth_value,coalesce(cap_value,growth_value));
    accumulated:=greatest(-p.development,least(1000000-p.development,p.development_fraction+growth_value));
    whole_gain:=floor(accumulated)::integer;
    update fauxlore.provinces set development=development+whole_gain,
      development_fraction=accumulated-whole_gain where id=p.id;
  end loop;
  perform fauxlore.advance_province_class_growth();
  return new;
end
$function$;
notify pgrst,'reload schema';
