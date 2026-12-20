-- Единый SQL-источник разбивки политики/стабильности и system_effects
-- для projection вместо calculateStatePolitics и JS-формул index.js.

create or replace function fauxlore.state_politics_projection(target_state integer)
returns jsonb
language plpgsql
stable security definer
set search_path to ''
as $function$
declare
  ind jsonb;
  cfg jsonb;
  state_name text;
  corruption numeric;
  crime numeric;
  cap numeric;
  divisor numeric;
  sensitivity numeric;
  estate_names text[] := array['Знать','Духовенство','Горожане','Крестьяне'];
  estate_name text;
  status text;
  base_loyalty numeric;
  factor numeric;
  ambition numeric;
  influence numeric;
  effective_loyalty numeric;
  corruption_bonus numeric;
  principle_loyalty numeric;
  tax_adjustment numeric;
  stability_modifier numeric;
  actual numeric;
  baseline numeric;
  estate_populations jsonb := '{}'::jsonb;
  estate_influence jsonb := '{}'::jsonb;
  estate_loyalty jsonb := '{}'::jsonb;
  estate_stability jsonb := '{}'::jsonb;
  estate_breakdown jsonb := '{}'::jsonb;
  race_loyalty jsonb := '{}'::jsonb;
  religion_loyalty jsonb := '{}'::jsonb;
  race_stability jsonb := '{}'::jsonb;
  religion_stability jsonb := '{}'::jsonb;
  race_breakdown jsonb := '{}'::jsonb;
  religion_breakdown jsonb := '{}'::jsonb;
  group_kind text;
  group_layer text;
  race_loyalty_key text;
  group_status text;
  group_base numeric;
  group_loyalty_modifier numeric;
  group_principle numeric;
  group_loyalty numeric;
  group_stability numeric;
  group_name text;
  group_population numeric;
  total_population numeric;
  group_modifier_add numeric;
  category_key integer;
  estate_block numeric;
  state_stability numeric;
  race_block numeric;
  religion_block numeric;
  system_effects jsonb;
  peasant jsonb;
begin
  ind := fauxlore.state_indicators(target_state);
  select config into cfg from fauxlore.economy_parameters where singleton=true;
  select name into state_name from fauxlore.map_categories where layer='states' and id=target_state;
  corruption := coalesce((ind->>'corruption')::numeric, 0);
  crime := coalesce((ind->>'crime')::numeric, 0);
  cap := coalesce(nullif(cfg#>>'{stateEffects,corruptionLoyaltyCap}', '')::numeric, 0.15);
  divisor := coalesce(nullif(cfg#>>'{stateEffects,corruptionLoyaltyDivisor}', '')::numeric, 6);
  sensitivity := coalesce(nullif(cfg->>'taxLoyaltySensitivity', '')::numeric, 0.5);

  select coalesce(jsonb_object_agg(x.estate, x.population), '{}'::jsonb)
    into estate_populations
  from (
    select e.estate, sum(e.population)::numeric population
    from fauxlore.provinces p
    join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
    cross join lateral fauxlore.estate_population(coalesce(p.province_class, p.province_type), p.population) e
    where p.kind='land'
    group by e.estate
  ) x;

  for estate_name in select unnest(estate_names) loop
    estate_populations := estate_populations
      || jsonb_build_object(estate_name, coalesce((estate_populations->>estate_name)::numeric, 0));
  end loop;

  for estate_name in
    select jsonb_array_elements(coalesce(ind->'estate_loyalties', '[]'::jsonb))->>'name'
  loop
    select coalesce((
      select (r->>'influence')::numeric from jsonb_array_elements(ind->'estate_loyalties') r
      where r->>'name' = estate_name
    ), 0) into influence;
    select coalesce((
      select (r->>'effective_loyalty')::numeric from jsonb_array_elements(ind->'estate_loyalties') r
      where r->>'name' = estate_name
    ), 0) into effective_loyalty;
    estate_influence := estate_influence || jsonb_build_object(estate_name, influence);
    estate_loyalty := estate_loyalty || jsonb_build_object(estate_name, effective_loyalty);
  end loop;

  foreach estate_name in array estate_names loop
    influence := coalesce((estate_influence->>estate_name)::numeric, 0);
    effective_loyalty := coalesce((estate_loyalty->>estate_name)::numeric, 0);
    select g.status, coalesce(g.loyalty, 0.5)
      into status, base_loyalty
    from fauxlore.state_group_politics g
    where g.state_id=target_state and g.group_type='estate' and g.group_key=estate_name;
    if not found then
      status := '—';
      base_loyalty := 0.5;
    end if;

    factor := null;
    ambition := 0;
    if status = 'Ключевое' then
      factor := 1.5; ambition := 0.4;
    elsif status = 'Значимое' then
      factor := 1; ambition := 0.2;
    elsif status = 'Бесправное' then
      factor := 0.25; ambition := 0;
    end if;

    if estate_name in ('Знать', 'Духовенство') then
      corruption_bonus := least(cap, corruption / divisor);
    else
      corruption_bonus := 0;
    end if;

    select coalesce(sum((m->>'value')::numeric), 0)
      into principle_loyalty
    from jsonb_array_elements(coalesce(ind->'permanent_modifiers', '[]'::jsonb)) m
    where m->>'target_province_id' is null
      and (
        m->>'key' = 'estate_loyalty'
        or (estate_name = 'Знать' and m->>'key' = 'nobility_loyalty')
        or (estate_name = 'Духовенство' and m->>'key' = 'clergy_loyalty')
        or (estate_name = 'Горожане' and m->>'key' = 'burgher_loyalty')
        or (estate_name = 'Крестьяне' and m->>'key' = 'peasant_loyalty')
      );

    select coalesce(sum((m->>'value')::numeric), 0)
      into stability_modifier
    from jsonb_array_elements(coalesce(ind->'permanent_modifiers', '[]'::jsonb)) m
    where m->>'target_province_id' is null
      and m->>'key' = case estate_name
        when 'Знать' then 'nobility_stabilization'
        when 'Духовенство' then 'clergy_stabilization'
        when 'Горожане' then 'burgher_stabilization'
        when 'Крестьяне' then 'peasant_stabilization'
      end;

    select coalesce(sum(e.population * rel.share * coalesce(
        fauxlore.estate_tax_rate(rel.controller_id, e.estate, cfg),
        coalesce((cfg#>>array['estateTaxRates', e.estate])::numeric, 0)
      )), 0),
      coalesce(sum(e.population * rel.share * coalesce(
        (cfg#>>array['estateTaxRates', e.estate])::numeric, 0
      )), 0)
      into actual, baseline
    from (
      select p.id, p.province_class, p.province_type, p.population,
        coalesce(ctrl.id, ov.category_id) as controller_id,
        case when p.occupation is not null and lower(p.occupation) <> lower(coalesce(owner.name, ''))
          then case when lower(p.occupation) = lower(state_name)
            then coalesce((cfg->>'occupationMultiplier')::numeric, 0.5) else 0 end
          else case when ov.category_id = target_state then 1 else 0 end end as share
      from fauxlore.provinces p
      left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
      left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
      left join fauxlore.map_categories ctrl on ctrl.layer='states' and lower(ctrl.name)=lower(p.occupation)
      where p.kind='land'
        and (ov.category_id=target_state or lower(p.occupation)=lower(state_name))
    ) rel
    cross join lateral fauxlore.estate_population(coalesce(rel.province_class, rel.province_type), rel.population) e
    where rel.share > 0 and e.estate=estate_name;

    tax_adjustment := case when baseline > 0 then (actual / baseline - 1) * sensitivity else 0 end;

    estate_breakdown := estate_breakdown || jsonb_build_object(
      estate_name,
      jsonb_build_object(
        'baseLoyalty', base_loyalty,
        'economicWeight', null,
        'statusWeightFactor', case status when 'Ключевое' then 3 when 'Значимое' then 1.5 when 'Бесправное' then 0.25 else 1 end,
        'influence', influence,
        'status', status,
        'ambition', ambition,
        'taxAdjustment', tax_adjustment,
        'corruptionBonus', corruption_bonus,
        'principleLoyalty', principle_loyalty,
        'effectiveLoyalty', effective_loyalty,
        'stabilityFactor', factor
      )
    );
    estate_stability := estate_stability || jsonb_build_object(
      estate_name,
      case when factor is null then null
        else influence * (effective_loyalty - 0.6) * 2 * factor + stability_modifier end
    );
  end loop;

  for group_kind in select unnest(array['race', 'religion']) loop
    group_layer := case group_kind when 'race' then 'races' else 'religions' end;
    for category_key, group_name, group_population, total_population, group_status, group_base in
      select grp.category_id, grp.group_name, grp.population,
        sum(grp.population) over (),
        coalesce(g.status, 'Невмешательство'),
        coalesce(g.loyalty, 0.5)
      from (
        select v.category_id, c.name group_name, sum(p.population)::numeric population
        from fauxlore.provinces p
        join fauxlore.province_values v on v.province_id=p.id and v.layer=group_layer
        join fauxlore.map_categories c on c.layer=group_layer and c.id=v.category_id
        join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states' and owner.category_id=target_state
        where p.kind='land'
        group by v.category_id, c.name
      ) grp
      left join fauxlore.state_group_politics g on g.state_id=target_state
        and g.group_type=group_kind and g.group_key=grp.category_id::text
    loop
      group_loyalty_modifier := case group_status
        when 'Официальная' then 0.10
        when 'Признание' then 0.05
        when 'Ассимиляция' then -0.10
        when 'Истребление' then -0.25
        else 0
      end;
      group_principle := 0;
      if group_status in ('Невмешательство', 'Ассимиляция', 'Истребление') then
        select coalesce(sum((m->>'value')::numeric), 0)
          into group_principle
        from jsonb_array_elements(coalesce(ind->'permanent_modifiers', '[]'::jsonb)) m
        where m->>'target_province_id' is null
          and m->>'key' = case group_kind when 'race' then 'other_race_loyalty' else 'other_religion_loyalty' end
          and ((m->>'source_kind') = 'admin' or (m->>'source') is distinct from group_name);
      end if;
      if group_kind = 'race' then
        race_loyalty_key := case group_name
          when 'Люди' then 'race_human_loyalty'
          when 'Дварфы' then 'race_dwarf_loyalty'
          when 'Эльфы' then 'race_elf_loyalty'
          when 'Полуэльфы' then 'race_halfelf_loyalty'
          when 'Зверолюди' then 'race_beast_loyalty'
          else null
        end;
        if race_loyalty_key is not null then
          select coalesce(sum((m->>'value')::numeric), 0)
            into group_modifier_add
          from jsonb_array_elements(coalesce(ind->'permanent_modifiers', '[]'::jsonb)) m
          where m->>'target_province_id' is null and m->>'key' = race_loyalty_key;
          group_principle := group_principle + group_modifier_add;
        end if;
      end if;
      group_loyalty := greatest(0, least(1, group_base + group_loyalty_modifier + group_principle));
      group_stability := case when total_population > 0
        then (group_population / total_population) * (group_loyalty - 0.5) * 2 else null end;
      if group_kind = 'race' then
        race_loyalty := race_loyalty || jsonb_build_object(category_key::text, group_loyalty);
        race_stability := race_stability || jsonb_build_object(category_key::text, group_stability);
        race_breakdown := race_breakdown || jsonb_build_object(
          category_key::text,
          jsonb_build_object(
            'status', group_status,
            'baseLoyalty', group_base,
            'loyaltyModifier', group_loyalty_modifier,
            'permanentLoyalty', group_principle,
            'effectiveLoyalty', group_loyalty,
            'population', group_population,
            'totalPopulation', total_population,
            'statusEffects', case group_status
              when 'Официальная' then jsonb_build_object('population', 1.1, 'tax', 1, 'production', 1, 'recruit', 1)
              when 'Ассимиляция' then jsonb_build_object('population', 0.5, 'tax', 0.8, 'production', 0.7, 'recruit', 0)
              when 'Истребление' then jsonb_build_object('population', 0, 'tax', 0.5, 'production', 0.5, 'recruit', 0)
              else jsonb_build_object('population', 1, 'tax', 1, 'production', 1, 'recruit', 1)
            end
          )
        );
      else
        religion_loyalty := religion_loyalty || jsonb_build_object(category_key::text, group_loyalty);
        religion_stability := religion_stability || jsonb_build_object(category_key::text, group_stability);
        religion_breakdown := religion_breakdown || jsonb_build_object(
          category_key::text,
          jsonb_build_object(
            'status', group_status,
            'baseLoyalty', group_base,
            'loyaltyModifier', group_loyalty_modifier,
            'permanentLoyalty', group_principle,
            'effectiveLoyalty', group_loyalty,
            'population', group_population,
            'totalPopulation', total_population,
            'statusEffects', case group_status
              when 'Официальная' then jsonb_build_object('population', 1.1, 'tax', 1, 'production', 1, 'recruit', 1)
              when 'Ассимиляция' then jsonb_build_object('population', 0.5, 'tax', 0.8, 'production', 0.7, 'recruit', 0)
              when 'Истребление' then jsonb_build_object('population', 0, 'tax', 0.5, 'production', 0.5, 'recruit', 0)
              else jsonb_build_object('population', 1, 'tax', 1, 'production', 1, 'recruit', 1)
            end
          )
        );
      end if;
    end loop;
  end loop;

  estate_block := coalesce((ind->'stability_blocks'->>'estate')::numeric, 0);
  state_stability := coalesce((ind->>'stability')::numeric, 0);
  race_block := coalesce((ind->'stability_blocks'->>'race')::numeric, 0);
  religion_block := coalesce((ind->'stability_blocks'->>'religion')::numeric, 0);
  peasant := estate_breakdown->'Крестьяне';

  system_effects := jsonb_build_object(
    'crimeTaxPenalty', coalesce(nullif(cfg#>>'{stateEffects,crimeTaxPenalty}', '')::numeric, 0.25),
    'crimePopulationPenalty', coalesce(nullif(cfg#>>'{stateEffects,crimePopulationPenalty}', '')::numeric, 0.5),
    'crimeRecruitBonus', coalesce(nullif(cfg#>>'{stateEffects,crimeRecruitBonus}', '')::numeric, 0.5),
    'corruptionTaxPenalty', coalesce(nullif(cfg#>>'{stateEffects,corruptionTaxPenalty}', '')::numeric, 1),
    'productionMultiplier', 1 - crime,
    'crimeTaxMultiplier', 1 - crime * coalesce(nullif(cfg#>>'{stateEffects,crimeTaxPenalty}', '')::numeric, 0.25),
    'crimePopulationMultiplier', 1 - crime * coalesce(nullif(cfg#>>'{stateEffects,crimePopulationPenalty}', '')::numeric, 0.5),
    'crimeRecruitMultiplier', 1 + crime * coalesce(nullif(cfg#>>'{stateEffects,crimeRecruitBonus}', '')::numeric, 0.5),
    'corruptionTaxMultiplier', 1 - corruption * coalesce(nullif(cfg#>>'{stateEffects,corruptionTaxPenalty}', '')::numeric, 1),
    'corruptionLoyaltyBonus', least(cap, corruption / divisor),
    'urbanGrowthMultiplier', coalesce((ind->>'urbanization_growth_multiplier')::numeric, 1),
    'peasantRawLoyalty', case when peasant is null then 0 else
      coalesce((peasant->>'baseLoyalty')::numeric, 0)
      + coalesce((peasant->>'influence')::numeric, 0)
      - coalesce((peasant->>'ambition')::numeric, 0)
      - coalesce((peasant->>'taxAdjustment')::numeric, 0)
      + coalesce((peasant->>'corruptionBonus')::numeric, 0)
      + coalesce((peasant->>'principleLoyalty')::numeric, 0)
    end
  );

  return jsonb_build_object(
    'derived', jsonb_build_object(
      'estatePopulations', estate_populations,
      'estateInfluence', estate_influence,
      'estateLoyalty', estate_loyalty,
      'estateStability', estate_stability,
      'estateModifierBreakdown', estate_breakdown,
      'raceLoyalty', race_loyalty,
      'religionLoyalty', religion_loyalty,
      'raceStability', race_stability,
      'religionStability', religion_stability,
      'raceModifierBreakdown', race_breakdown,
      'religionModifierBreakdown', religion_breakdown,
      'racialReligiousStability', jsonb_build_object('race', race_block, 'religion', religion_block),
      'estateBlock', estate_block,
      'stateStability', state_stability
    ),
    'system_effects', system_effects
  );
end;
$function$;

revoke all on function fauxlore.state_politics_projection(integer) from public, anon, authenticated;
