-- Province read-only preview in SQL: заменяет calculateProvinceEconomy,
-- calculateProvinceValue и JS-помощники projection.
-- Заодно state_tax_forecast/state_population_growth/state_recruitment
-- используют те же per-province SQL-помощники.

create or replace function fauxlore.province_state_share(province_key integer, target_state integer)
returns numeric
language sql stable security definer set search_path to ''
as $function$
  select case
    when p.occupation is not null and lower(p.occupation) <> lower(coalesce(owner.name,''))
      then case when lower(p.occupation)=lower(target.name)
        then coalesce((cfg.config->>'occupationMultiplier')::numeric, 0.5) else 0 end
    else case when ov.category_id=target_state then 1 else 0 end
  end
  from fauxlore.provinces p
  left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
  left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
  join fauxlore.map_categories target on target.layer='states' and target.id=target_state
  cross join fauxlore.economy_parameters cfg
  where p.id=province_key and p.kind='land' and cfg.singleton
$function$;

create or replace function fauxlore.province_tax_lines(target_province integer, target_state integer)
returns table(estate text, gross numeric, corruption_loss numeric, crime_loss numeric, net numeric)
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  profile as (
    select fauxlore.effective_social_rate(sp.state_id,'crime',coalesce(sp.crime,.2)) crime,
      fauxlore.effective_social_rate(sp.state_id,'corruption',coalesce(sp.corruption,.2)) corruption
    from fauxlore.state_profiles sp where sp.state_id=target_state
  ),
  share as (select coalesce(fauxlore.province_state_share(target_province,target_state),0) share),
  gross_lines as (
    select g.estate, g.gross, b.breakdown
    from share s
    cross join cfg
    cross join profile p
    cross join lateral fauxlore.province_estate_gross_tax(
      target_province,target_state,s.share,cfg.config) g
    cross join lateral (
      select fauxlore.state_tax_breakdown(g.gross,p.crime,p.corruption,cfg.config) breakdown
    ) b
    where s.share > 0
  )
  select estate, gross,
    (breakdown->>'corruption_loss')::numeric,
    (breakdown->>'crime_loss')::numeric,
    floor((breakdown->>'net')::numeric
      * fauxlore.effective_province_tax_efficiency(target_state,target_province)
      * greatest(0,least(100,fauxlore.effective_province_control(target_province,target_state)))::numeric
      / 100)::numeric
  from gross_lines
$function$;

create or replace function fauxlore.state_tax_forecast(target_state integer)
returns table(estate text, amount numeric)
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  target as (select name from fauxlore.map_categories where layer='states' and id=target_state),
  lines as (
    select l.estate, l.net
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    cross join target
    cross join lateral fauxlore.province_tax_lines(p.id,target_state) l
    where p.kind='land'
      and (ov.category_id=target_state or lower(p.occupation)=lower(target.name))
  ),
  split as (
    select 'Корона'::text estate,
      floor(l.net*(1-coalesce((cfg.config->'estateTaxGreed'->>
        (fauxlore.estate_status_for(target_state,l.estate)||'|'||l.estate))::numeric,0))) amount
    from lines l cross join cfg
    union all
    select l.estate,
      l.net-floor(l.net*(1-coalesce((cfg.config->'estateTaxGreed'->>
        (fauxlore.estate_status_for(target_state,l.estate)||'|'||l.estate))::numeric,0)))
    from lines l cross join cfg
  )
  select estate,sum(amount)::numeric amount from split group by estate
$function$;

create or replace function fauxlore.state_population_growth_factors(target_state integer)
returns table(urbanization_growth_multiplier numeric, crime_population_growth_multiplier numeric,
  crime numeric, corruption numeric)
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton),
  owned as (
    select p.* from fauxlore.provinces p
    join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
    where p.kind='land'
  ),
  urban as (
    select coalesce(sum(population*case province_type
        when 'Столичная' then .35 when 'Городская' then .2 else 0 end)
      / nullif(sum(population),0),0) ratio
    from owned
  ),
  modifiers as (
    select greatest(1-(cfg.config#>>'{stateEffects,urbanizationPenaltyCap}')::numeric,
        1-greatest(0,ratio-(cfg.config#>>'{stateEffects,urbanizationThreshold}')::numeric)
          *(cfg.config#>>'{stateEffects,urbanizationPenaltySlope}')::numeric) urban,
      1-fauxlore.effective_social_rate(target_state,'crime',sp.crime)
          *(cfg.config#>>'{stateEffects,crimePopulationPenalty}')::numeric crime,
      fauxlore.effective_social_rate(target_state,'crime',sp.crime) crime_rate,
      fauxlore.effective_social_rate(target_state,'corruption',sp.corruption) corruption
    from urban cross join cfg join fauxlore.state_profiles sp on sp.state_id=target_state
  )
  select m.urban, m.crime, m.crime_rate, m.corruption from modifiers m
$function$;

create or replace function fauxlore.province_population_growth_rows(target_state integer)
returns table(province_id integer, growth numeric)
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton),
  factors as (select * from fauxlore.state_population_growth_factors(target_state)),
  owned as (
    select p.*, rv.category_id race_id, race.name race
    from fauxlore.provinces p
    join fauxlore.province_values v on v.province_id=p.id and v.layer='states' and v.category_id=target_state
    left join fauxlore.province_values rv on rv.province_id=p.id and rv.layer='races'
    left join fauxlore.map_categories race on race.layer='races' and race.id=rv.category_id
    where p.kind='land'
  )
  select p.id,
    case when cfg.config#>>array['raceGrowthModifiers',p.race] is null then null
    else greatest(-p.population,
      floor(p.population*(
        .015*(cfg.config#>>array['raceGrowthModifiers',p.race])::numeric
        + fauxlore.state_permanent_modifier_total(target_state,array['population_growth_pp'],p.id,null)
      )*f.urbanization_growth_multiplier*f.crime_population_growth_multiplier
      *greatest(0,coalesce(p.development,100))::numeric/100
      *fauxlore.group_status_effect(target_state,'race',p.race_id,'population')
      *fauxlore.group_status_effect(target_state,'religion',
        (select category_id from fauxlore.province_values where province_id=p.id and layer='religions'),'population')
      *greatest(0,1+fauxlore.state_permanent_modifier_total(target_state,
        array['population_growth','livestock_population_growth'],p.id,
        (select c.name from fauxlore.province_values v
          join fauxlore.map_categories c on c.layer='resources' and c.id=v.category_id
          where v.province_id=p.id and v.layer='resources')))))
    end
  from owned p cross join factors f cross join cfg
$function$;

create or replace function fauxlore.state_population_growth(target_state integer)
returns jsonb
language sql stable security definer set search_path to ''
as $function$
  with factors as (select * from fauxlore.state_population_growth_factors(target_state)),
  rows as (select growth from fauxlore.province_population_growth_rows(target_state)),
  summary as (
    select case when count(*) filter (where growth is null)>0 then null
      else coalesce(sum(growth),0) end value
    from rows
  )
  select jsonb_build_object(
    'urbanization_growth_multiplier', f.urbanization_growth_multiplier,
    'crime_population_growth_multiplier', f.crime_population_growth_multiplier,
    'population_growth', s.value,
    'crime', f.crime,
    'corruption', f.corruption)
  from factors f cross join summary s
$function$;

create or replace function fauxlore.province_recruitment_rows(target_state integer)
returns table(province_id integer, recruit_growth numeric, recruit_limit numeric)
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton),
  provinces as (
    select p.*, rv.category_id race_id,
      fauxlore.province_state_share(p.id,target_state) share
    from fauxlore.provinces p
    join fauxlore.map_categories target on target.layer='states' and target.id=target_state
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.province_values rv on rv.province_id=p.id and rv.layer='races'
    where p.kind='land'
      and (ov.category_id=target_state or lower(p.occupation)=lower(target.name))
  ),
  modifiers as (
    select fauxlore.state_permanent_modifier_total(target_state,array['recruit_growth'],null,null) recruit_growth,
      fauxlore.state_permanent_modifier_total(target_state,array['recruit_limit'],null,null) recruit_limit
  ),
  province_inputs as materialized (
    select p.*, fauxlore.effective_province_control(p.id,target_state) cached_control,
      fauxlore.group_status_effect(target_state,'race',p.race_id,'recruit') cached_race,
      fauxlore.group_status_effect(target_state,'religion',
        (select category_id from fauxlore.province_values where province_id=p.id and layer='religions'),'recruit') cached_religion
    from provinces p
  ),
  state_crime as materialized (
    select fauxlore.effective_social_rate(target_state,'crime',sp.crime) crime
    from fauxlore.state_profiles sp where sp.state_id=target_state
  )
  select p.id,
    floor(p.population::numeric/1000*
      (cfg.config#>>array['recruitGrowthModifiers',p.province_type])::numeric*p.cached_control/100*p.share*
      (1+m.recruit_growth+fauxlore.state_permanent_modifier_total(target_state,
        array['regional_recruit_growth','local_recruit_growth'],p.id,null))*
      p.cached_race*p.cached_religion*
      (1+(select crime from state_crime)*(cfg.config#>>'{stateEffects,crimeRecruitBonus}')::numeric)*
      greatest(0,coalesce(p.development,100))::numeric/100),
    floor(p.population::numeric/10*
      (cfg.config#>>array['recruitLimitModifiers',p.province_type])::numeric*
      fauxlore.estate_recruit_modifier(p.province_type,p.population,cfg.config)*
      p.cached_control/100*p.share*
      (1+m.recruit_limit+fauxlore.state_permanent_modifier_total(target_state,
        array['local_recruit_limit'],p.id,null))*
      p.cached_race*p.cached_religion*
      greatest(0,coalesce(p.development,100))::numeric/100)
  from cfg cross join modifiers m cross join state_crime cross join province_inputs p
$function$;

create or replace function fauxlore.state_recruitment(target_state integer)
returns jsonb
language sql stable security definer set search_path to ''
as $function$
  select jsonb_build_object(
    'recruit_growth', coalesce(sum(recruit_growth),0),
    'recruit_limit', coalesce(sum(recruit_limit),0))
  from fauxlore.province_recruitment_rows(target_state)
$function$;

create or replace function fauxlore.state_province_economy_preview(target_state integer)
returns jsonb
language sql stable security definer set search_path to ''
as $function$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  target as (select id,name from fauxlore.map_categories where layer='states' and id=target_state),
  state_profile as (
    select fauxlore.effective_social_rate(sp.state_id,'crime',coalesce(sp.crime,.2)) crime
    from fauxlore.state_profiles sp where sp.state_id=target_state
  ),
  relevant as (
    select p.id,
      coalesce(p.province_class,p.province_type) province_class,
      p.development, p.population, p.trade_status,
      ov.category_id owner_id,
      fauxlore.province_state_share(p.id,target_state) share
    from fauxlore.provinces p
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    cross join target
    where p.kind='land'
      and (ov.category_id=target_state or lower(p.occupation)=lower(target.name))
  ),
  tax_summary as (
    select r.id,
      sum(l.gross) gross_taxes,
      sum(l.corruption_loss) corruption_tax_loss,
      sum(l.crime_loss) crime_tax_loss,
      sum(l.net) taxes
    from relevant r
    cross join lateral fauxlore.province_tax_lines(r.id,target_state) l
    group by r.id
  ),
  slot_lines as (
    select r.id,
      jsonb_agg(jsonb_build_object(
        'slot', o.slot,
        'name', o.resource_name,
        'resource', jsonb_build_object(
          'name', o.resource_name,
          'category', coalesce(res->>'category',''),
          'value', coalesce((res->>'value')::numeric,0),
          'production', coalesce((res->>'production')::numeric,0),
          'consumption', coalesce((res->>'consumption')::numeric,0),
          'showInProduction', coalesce((res->>'showInProduction')::boolean,true)
        ),
        'amount', o.amount,
        'value', floor(o.amount * coalesce((res->>'value')::numeric,0))
      ) order by o.slot) slot_lines,
      sum(floor(o.amount * coalesce((res->>'value')::numeric,0))) production
    from relevant r
    cross join lateral fauxlore.province_slot_output(r.id) o
    cross join cfg
    cross join lateral jsonb_array_elements(cfg.config->'resources') res
    where res->>'name' = o.resource_name
    group by r.id
  ),
  growth_rows as (select province_id, growth from fauxlore.province_population_growth_rows(target_state)),
  recruit_rows as (select province_id, recruit_growth, recruit_limit from fauxlore.province_recruitment_rows(target_state)),
  calc as (
    select r.*,
      t.taxes, t.gross_taxes, t.corruption_tax_loss, t.crime_tax_loss,
      s.slot_lines, s.production,
      case when r.owner_id = target_state then g.growth else 0 end population_growth,
      rc.recruit_growth, rc.recruit_limit,
      fauxlore.province_current_control(r.id,target_state) current_control,
      fauxlore.province_control_cap(r.id,target_state) control_cap,
      fauxlore.effective_province_control(r.id,target_state) effective_control,
      greatest(0,coalesce(r.development,100))::numeric/100 development_multiplier
    from relevant r
    left join tax_summary t on t.id=r.id
    left join slot_lines s on s.id=r.id
    left join growth_rows g on g.province_id=r.id
    left join recruit_rows rc on rc.province_id=r.id
  ),
  priced as (
    select c.*,
      case when cfg.config->'provinceModifiers'->c.province_class is null then null
        else round(
          coalesce((cfg.config->'provinceModifiers'->c.province_class->>'tradeBase')::numeric,0)
          * coalesce((cfg.config->'provinceModifiers'->c.province_class->>'trade')::numeric,0)
          * coalesce((cfg.config->'tradeStatusModifiers'->>coalesce(c.trade_status,'Отсутствует'))::numeric,0)
          * c.share * c.development_multiplier
          * (1 + coalesce(fauxlore.state_permanent_modifier_total(target_state,array['trade_influence'],c.id,null),0)), 2)
      end trade_influence
    from calc c cross join cfg
  ),
  valued as (
    select p.*,
      case when p.taxes is null or p.trade_influence is null or p.recruit_limit is null then null
        else floor(
          (p.taxes + coalesce(p.production,0)) * coalesce((cfg.config->'provinceValueWeights'->>'gold')::numeric,0)
          + p.trade_influence * coalesce((cfg.config->'provinceValueWeights'->>'trade')::numeric,0)
          + coalesce(p.production,0) * coalesce((cfg.config->'provinceValueWeights'->>'production')::numeric,0)
          + p.recruit_limit * coalesce((cfg.config->'provinceValueWeights'->>'recruits')::numeric,0)
          + p.population * coalesce((cfg.config->'provinceValueWeights'->>'population')::numeric,0) * p.share)
      end value
    from priced p cross join cfg
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', v.id,
    'taxes', v.taxes,
    'grossTaxes', v.gross_taxes,
    'corruptionTaxLoss', v.corruption_tax_loss,
    'crimeTaxLoss', v.crime_tax_loss,
    'production', v.production,
    'slotLines', coalesce(v.slot_lines,'[]'::jsonb),
    'tradeInfluence', v.trade_influence,
    'populationGrowth', v.population_growth,
    'recruitGrowth', v.recruit_growth,
    'recruitLimit', v.recruit_limit,
    'currentControl', v.current_control,
    'effectiveControl', v.effective_control,
    'productionControl', v.effective_control,
    'controlCap', v.control_cap,
    'crime', (select crime from state_profile),
    'value', v.value,
    'missing', '[]'::jsonb
  ) order by v.id), '[]'::jsonb)
  from valued v
$function$;

revoke all on function fauxlore.province_state_share(integer,integer) from public, anon, authenticated;
revoke all on function fauxlore.province_tax_lines(integer,integer) from public, anon, authenticated;
revoke all on function fauxlore.state_population_growth_factors(integer) from public, anon, authenticated;
revoke all on function fauxlore.province_population_growth_rows(integer) from public, anon, authenticated;
revoke all on function fauxlore.province_recruitment_rows(integer) from public, anon, authenticated;
revoke all on function fauxlore.state_province_economy_preview(integer) from public, anon, authenticated;

create or replace function public.state_province_economy_api(target_state integer)
returns jsonb
language sql
stable security definer
set search_path to ''
as $function$
  select fauxlore.state_province_economy_preview(target_state)
$function$;

revoke all on function public.state_province_economy_api(integer) from public, anon, authenticated;
grant execute on function public.state_province_economy_api(integer) to fauxlore_rpc;
