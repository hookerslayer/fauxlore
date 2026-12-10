-- 2026.12.10: ускорение обработки хода. Вызовы модификаторов и записи разделены, проверка лояльности считается раз на государство.

CREATE OR REPLACE FUNCTION fauxlore.state_permanent_modifier_total_ctx(target_state integer, modifier_keys text[], target_province integer DEFAULT NULL::integer, target_resource text DEFAULT NULL::text, nobles_loyalty numeric DEFAULT NULL::numeric, key_loyalty_min numeric DEFAULT NULL::numeric, key_loyalty_count integer DEFAULT NULL::integer)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$

declare row_value jsonb; province_row record; local_race text; local_religion text; total numeric:=0;
  scope_value text; condition_value text;
begin
  if target_province is not null then
    select p.province_type,rv.name race_name,rel.name religion_name into province_row
    from fauxlore.provinces p
    left join fauxlore.province_values race_v on race_v.province_id=p.id and race_v.layer='races'
    left join fauxlore.map_categories rv on rv.layer='races' and rv.id=race_v.category_id
    left join fauxlore.province_values religion_v on religion_v.province_id=p.id and religion_v.layer='religions'
    left join fauxlore.map_categories rel on rel.layer='religions' and rel.id=religion_v.category_id
    where p.id=target_province;
    if not found then return 0; end if;
    local_race:=province_row.race_name; local_religion:=province_row.religion_name;
  end if;
  for row_value in select value from jsonb_array_elements(fauxlore.state_permanent_modifiers(target_state)) value
    where value->>'key'=any(modifier_keys)
  loop
    scope_value:=row_value->>'scope'; condition_value:=coalesce(row_value->>'condition','');
    if row_value->>'target_trade_zone_id' is not null and (target_province is null or not exists(
      select 1 from fauxlore.province_values z where z.province_id=target_province and z.layer='trade'
        and z.category_id=(row_value->>'target_trade_zone_id')::integer)) then continue; end if;
    if row_value->>'source_kind'='admin' then
      if row_value->>'target_province_id' is not null and
        (target_province is null or (row_value->>'target_province_id')::integer<>target_province) then continue; end if;
    end if;
    if scope_value like 'Область:%' then
      if target_province is null then continue; end if;
      if scope_value='Область:Столица' and province_row.province_type<>'Столичная' then continue; end if;
      if scope_value='Область:Города' and province_row.province_type not in ('Столичная','Городская') then continue; end if;
      if scope_value='Область:Регионы' and province_row.province_type<>'Регион' then continue; end if;
      if scope_value like 'Область:Раса:%' and not exists(select 1 from fauxlore.province_values v where v.province_id=target_province and v.layer='races' and v.category_id=substring(scope_value from length('Область:Раса:')+1)::integer) then continue; end if;
      if scope_value like 'Область:Религия:%' and not exists(select 1 from fauxlore.province_values v where v.province_id=target_province and v.layer='religions' and v.category_id=substring(scope_value from length('Область:Религия:')+1)::integer) then continue; end if;
    end if;
    if condition_value='Максимум' then continue; end if;
    if condition_value='Лояльность Знати выше 60%' and coalesce(nobles_loyalty,0)<=.60 then continue; end if;
    if condition_value='Лояльность ключевых сословий выше 60%' and (coalesce(key_loyalty_count,0)=0 or coalesce(key_loyalty_min,0)<=.60) then continue; end if;
    if target_province is not null then
      if scope_value='Регионы' and province_row.province_type<>'Регион' then continue; end if;
      if scope_value='Городские и Столичная' and province_row.province_type not in ('Городская','Столичная') then continue; end if;
      if row_value->>'source_kind'='race' and scope_value<>'Государство' and local_race is distinct from row_value->>'source' then continue; end if;
      if row_value->>'source_kind'='religion' and scope_value<>'Государство' and local_religion is distinct from row_value->>'source' then continue; end if;
      if scope_value like '%+ Металлы' and target_resource is distinct from 'Металлы' then continue; end if;
      if scope_value like '%+ Драгоценные металлы' and target_resource is distinct from 'Драгоценные металлы' then continue; end if;
      if scope_value like '%+ Эфемера' and target_resource is distinct from 'Эфемера' then continue; end if;
      if scope_value like '%+ Животноводство' and target_resource is distinct from 'Животноводство' then continue; end if;
      if scope_value like '%+ Лес' and not exists(select 1 from fauxlore.provinces terrain_province
        where terrain_province.id=target_province and terrain_province.terrain_type='forest') then continue; end if;
    else
      if row_value->>'source_kind' in ('race','religion') and scope_value<>'Государство' then continue; end if;
      if scope_value like 'Провинции %' or scope_value like '% + %' or scope_value like 'Ресурс:%' or scope_value in ('Регионы','Городские и Столичная') then continue; end if;
    end if;
    if row_value->>'key'='metal_production' and target_resource is distinct from 'Металлы' and target_resource is distinct from 'Драгоценные металлы' then continue; end if;
    if row_value->>'key'='ephemera_production' and target_resource is distinct from 'Эфемера' then continue; end if;
    if scope_value like 'Ресурс:%' and target_resource is distinct from substring(scope_value from length('Ресурс:')+1) then continue; end if;
    if row_value->>'key'='precious_consumption' and target_resource is not null and target_resource<>'Драгоценные металлы' then continue; end if;
    if row_value->>'key'='other_consumption' and target_resource='Драгоценные металлы' then continue; end if;
    total:=total+coalesce((row_value->>'value')::numeric,0);
  end loop;
  return total;
end 
$function$;

CREATE OR REPLACE FUNCTION fauxlore.state_permanent_modifier_total(target_state integer, modifier_keys text[], target_province integer DEFAULT NULL::integer, target_resource text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare nobles numeric; key_min numeric; key_count integer; needs boolean;
begin
  select exists(
    select 1 from jsonb_array_elements(fauxlore.state_permanent_modifiers(target_state)) m
    where m->>'key'=any(modifier_keys)
      and m->>'condition' in ('Лояльность Знати выше 60%','Лояльность ключевых сословий выше 60%')
  ) into needs;
  if needs then
    select max(effective_loyalty) filter (where name='Знать'),
           min(effective_loyalty) filter (where status='Ключевое'),
           count(*) filter (where status='Ключевое')
      into nobles,key_min,key_count
      from fauxlore.effective_estate_loyalties(target_state);
  end if;
  return fauxlore.state_permanent_modifier_total_ctx(target_state,modifier_keys,target_province,target_resource,nobles,key_min,key_count);
end
$function$;

CREATE OR REPLACE FUNCTION fauxlore.apply_permanent_development_on_turn() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare st record; p record; growth_value numeric; cap_value numeric; cap_regional numeric; cap_development numeric;
  accumulated numeric; whole_gain integer; nobles numeric; key_min numeric; key_count integer; needs boolean;
  ids integer[]:='{}'; gains integer[]:='{}'; fractions numeric[]:='{}';
begin
  if (new.year,new.turn)=(old.year,old.turn) then return new; end if;
  for st in select distinct owner.category_id state_id
      from fauxlore.provinces province
      join fauxlore.province_values owner on owner.province_id=province.id and owner.layer='states'
      where province.kind='land' order by 1 loop
    select exists(
      select 1 from jsonb_array_elements(fauxlore.state_permanent_modifiers(st.state_id)) m
      where m->>'key' in ('development','urban_development','regional_development','forest_development','livestock_development','metal_development','precious_development','ephemera_development')
        and m->>'condition' in ('Лояльность Знати выше 60%','Лояльность ключевых сословий выше 60%')
    ) into needs;
    if needs then
      select max(effective_loyalty) filter (where name='Знать'),
             min(effective_loyalty) filter (where status='Ключевое'),
             count(*) filter (where status='Ключевое')
        into nobles,key_min,key_count from fauxlore.effective_estate_loyalties(st.state_id);
    else nobles:=null;key_min:=null;key_count:=null; end if;
    select min((m->>'value')::numeric) into cap_regional
      from jsonb_array_elements(fauxlore.state_permanent_modifiers(st.state_id)) m
     where m->>'key'='regional_development_cap' and m->>'condition'='Максимум';
    select min((m->>'value')::numeric) into cap_development
      from jsonb_array_elements(fauxlore.state_permanent_modifiers(st.state_id)) m
     where m->>'key'='development_cap' and m->>'condition'='Максимум';
    for p in select province.id,province.province_class,province.development,province.development_fraction,resource.name resource_name
        from fauxlore.provinces province
        join fauxlore.province_values owner on owner.province_id=province.id and owner.layer='states' and owner.category_id=st.state_id
        left join lateral (
          select c.name
          from fauxlore.province_resources_slot s
          join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
          where s.province_id=province.id order by s.slot desc limit 1
        ) resource on true
        where province.kind='land' order by province.id loop
      growth_value:=fauxlore.state_permanent_modifier_total_ctx(st.state_id,
        array['development','urban_development','regional_development','forest_development','livestock_development',
          'metal_development','precious_development','ephemera_development'],p.id,p.resource_name,nobles,key_min,key_count);
      if growth_value=0 or p.development is null then continue; end if;
      cap_value:=case when p.province_class in ('Поселение','Городок') then cap_regional else null end;
      cap_value:=least(coalesce(cap_value,1e12),cap_development);
      growth_value:=least(growth_value,coalesce(cap_value,growth_value));
      accumulated:=greatest(-p.development,least(1000000-p.development,p.development_fraction+growth_value));
      whole_gain:=floor(accumulated)::integer;
      ids:=ids||p.id; gains:=gains||whole_gain; fractions:=fractions||(accumulated-whole_gain);
    end loop;
  end loop;
  if cardinality(ids)>0 then
    update fauxlore.provinces pr
       set development=pr.development+g.gain,development_fraction=g.fraction
      from unnest(ids,gains,fractions) as g(id,gain,fraction)
     where pr.id=g.id;
  end if;
  perform fauxlore.advance_province_class_growth();
  return new;
end
$function$;

create or replace function fauxlore.process_province_assimilation() returns integer
 language plpgsql security definer set search_path to ''
as $function$
declare province_row record; group_kind text; source_id integer; target_id integer;
  status_value text; remaining integer; stored_target integer; changed integer:=0;
  old_modifier integer; desired_modifier integer; adjusted_remaining integer;
  duration_applied integer; current_duration integer;
  race_ids integer[]:='{}'; race_turns integer[]:='{}'; race_targets integer[]:='{}';
  race_mods integer[]:='{}'; race_durs integer[]:='{}';
  rel_ids integer[]:='{}'; rel_turns integer[]:='{}'; rel_targets integer[]:='{}';
  rel_mods integer[]:='{}'; rel_durs integer[]:='{}';
  conv_provinces integer[]:='{}'; conv_layers text[]:='{}'; conv_sources integer[]:='{}'; conv_targets integer[]:='{}';
  i integer;
begin
  for province_row in
    select p.id,p.occupation,owner.category_id state_id,sp.official_race_id,sp.official_religion_id,
      race.category_id race_id,religion.category_id religion_id,
      p.race_assimilation_turns,p.race_assimilation_target_id,p.race_assimilation_duration_applied,
      p.religion_assimilation_turns,p.religion_assimilation_target_id,p.religion_assimilation_duration_applied,
      p.race_assimilation_modifier_applied,p.religion_assimilation_modifier_applied
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states'
    join fauxlore.state_profiles sp on sp.state_id=owner.category_id
    left join fauxlore.province_values race on race.province_id=p.id and race.layer='races'
    left join fauxlore.province_values religion on religion.province_id=p.id and religion.layer='religions'
    where p.kind='land'
    order by p.id
    for update of p
  loop
    foreach group_kind in array array['race','religion'] loop
      if group_kind='race' then
        source_id:=province_row.race_id;target_id:=province_row.official_race_id;
        remaining:=province_row.race_assimilation_turns;stored_target:=province_row.race_assimilation_target_id;
        old_modifier:=province_row.race_assimilation_modifier_applied;duration_applied:=province_row.race_assimilation_duration_applied;
      else
        source_id:=province_row.religion_id;target_id:=province_row.official_religion_id;
        remaining:=province_row.religion_assimilation_turns;stored_target:=province_row.religion_assimilation_target_id;
        old_modifier:=province_row.religion_assimilation_modifier_applied;duration_applied:=province_row.religion_assimilation_duration_applied;
      end if;
      if source_id is null or target_id is null then continue; end if;
      if source_id=target_id then
        if remaining is not null or stored_target is not null or duration_applied is not null then
          if group_kind='race' then
            race_ids:=race_ids||province_row.id;race_turns:=race_turns||null::integer;
            race_targets:=race_targets||null::integer;race_mods:=race_mods||0;race_durs:=race_durs||null::integer;
          else
            rel_ids:=rel_ids||province_row.id;rel_turns:=rel_turns||null::integer;
            rel_targets:=rel_targets||null::integer;rel_mods:=rel_mods||0;rel_durs:=rel_durs||null::integer;
          end if;
        end if;
        continue;
      end if;
      if province_row.occupation is not null then continue; end if;
      select coalesce(gp.status,'Невмешательство') into status_value
      from fauxlore.state_profiles sp
      left join fauxlore.state_group_politics gp on gp.state_id=sp.state_id
        and gp.group_type=group_kind and gp.group_key=source_id::text
      where sp.state_id=province_row.state_id;
      current_duration:=fauxlore.assimilation_duration(coalesce(status_value,'Невмешательство'));
      if remaining is null or stored_target is distinct from target_id then
        remaining:=current_duration;duration_applied:=current_duration;old_modifier:=0;
      elsif duration_applied is distinct from current_duration then
        remaining:=greatest(1,least(300,remaining+current_duration-coalesce(duration_applied,current_duration)));
        duration_applied:=current_duration;
      end if;
      desired_modifier:=round(fauxlore.state_permanent_modifier_total(province_row.state_id,array[case group_kind when 'race' then 'race_assimilation_turns' else 'religion_assimilation_turns' end],province_row.id,null))::integer;
      adjusted_remaining:=greatest(1,least(300,remaining+desired_modifier-old_modifier));
      old_modifier:=old_modifier+adjusted_remaining-remaining;remaining:=adjusted_remaining;
      if remaining<=1 then
        conv_provinces:=conv_provinces||province_row.id;
        conv_layers:=conv_layers||(case group_kind when 'race' then 'races' else 'religions' end);
        conv_sources:=conv_sources||source_id;conv_targets:=conv_targets||target_id;
        changed:=changed+1;
        if group_kind='race' then
          race_ids:=race_ids||province_row.id;race_turns:=race_turns||null::integer;
          race_targets:=race_targets||null::integer;race_mods:=race_mods||0;race_durs:=race_durs||null::integer;
        else
          rel_ids:=rel_ids||province_row.id;rel_turns:=rel_turns||null::integer;
          rel_targets:=rel_targets||null::integer;rel_mods:=rel_mods||0;rel_durs:=rel_durs||null::integer;
        end if;
      elsif group_kind='race' then
        race_ids:=race_ids||province_row.id;race_turns:=race_turns||(remaining-1);
        race_targets:=race_targets||target_id;race_mods:=race_mods||old_modifier;race_durs:=race_durs||duration_applied;
      else
        rel_ids:=rel_ids||province_row.id;rel_turns:=rel_turns||(remaining-1);
        rel_targets:=rel_targets||target_id;rel_mods:=rel_mods||old_modifier;rel_durs:=rel_durs||duration_applied;
      end if;
    end loop;
  end loop;

  if cardinality(conv_provinces)>0 then
    for i in 1..cardinality(conv_provinces) loop
      update fauxlore.province_values set category_id=conv_targets[i]
      where province_id=conv_provinces[i] and layer=conv_layers[i] and category_id=conv_sources[i];
    end loop;
  end if;
  if cardinality(race_ids)>0 then
    update fauxlore.provinces pr
       set race_assimilation_turns=t.turns,race_assimilation_target_id=t.target,
           race_assimilation_modifier_applied=t.mod,race_assimilation_duration_applied=t.dur
      from unnest(race_ids,race_turns,race_targets,race_mods,race_durs) as t(id,turns,target,mod,dur)
     where pr.id=t.id;
  end if;
  if cardinality(rel_ids)>0 then
    update fauxlore.provinces pr
       set religion_assimilation_turns=t.turns,religion_assimilation_target_id=t.target,
           religion_assimilation_modifier_applied=t.mod,religion_assimilation_duration_applied=t.dur
      from unnest(rel_ids,rel_turns,rel_targets,rel_mods,rel_durs) as t(id,turns,target,mod,dur)
     where pr.id=t.id;
  end if;
  if cardinality(race_ids)>0 or cardinality(rel_ids)>0 then
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
  end if;
  return changed;
end
$function$;

notify pgrst,'reload schema';
