-- Расовые бонусы развития (дварфы за металлы и драгоценные металлы, Люди,
-- Полуэльфы) применяются сверх кэпа государства: кэп ограничивает базовый
-- прирост от принципов и админских модификаторов, а не врождённую особенность
-- расы. Для этого сумма считается в двух разрезах: все модификаторы и только
-- расовые (source_kind='race').

begin;

create or replace function fauxlore.state_permanent_modifier_total_ctx_source(
  target_state integer, modifier_keys text[], target_province integer default null,
  target_resource text default null, nobles_loyalty numeric default null,
  key_loyalty_min numeric default null, key_loyalty_count integer default null,
  source_kind_filter text default null
) returns numeric
language plpgsql
stable
security definer
set search_path to ''
as $$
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
      and (source_kind_filter is null or value->>'source_kind'=source_kind_filter)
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
$$;

-- Прежняя сигнатура остаётся: её вызывают state_permanent_modifier_total и другие места.
create or replace function fauxlore.state_permanent_modifier_total_ctx(
  target_state integer, modifier_keys text[], target_province integer default null,
  target_resource text default null, nobles_loyalty numeric default null,
  key_loyalty_min numeric default null, key_loyalty_count integer default null
) returns numeric
language sql
stable
security definer
set search_path to ''
as $$
  select fauxlore.state_permanent_modifier_total_ctx_source(
    target_state, modifier_keys, target_province, target_resource,
    nobles_loyalty, key_loyalty_min, key_loyalty_count, null)
$$;

create or replace function fauxlore.state_development_growth_rows(target_state integer)
returns table(province_id integer, development integer, development_fraction numeric, growth numeric)
language sql
stable
security definer
set search_path to ''
as $$
with mods as (
  select fauxlore.state_permanent_modifiers(target_state) as list
), caps as (
  select
    (select min((m->>'value')::numeric) from jsonb_array_elements(list) m
      where m->>'key' = 'regional_development_cap' and m->>'condition' = 'Максимум') as cap_regional,
    (select min((m->>'value')::numeric) from jsonb_array_elements(list) m
      where m->>'key' = 'development_cap' and m->>'condition' = 'Максимум') as cap_development
  from mods
), needs as (
  select exists(
    select 1 from jsonb_array_elements(list) m
    where m->>'key' in ('development','urban_development','regional_development','forest_development',
      'livestock_development','metal_development','precious_development','ephemera_development')
      and m->>'condition' in ('Лояльность Знати выше 60%','Лояльность ключевых сословий выше 60%')
  ) as flag
  from mods
), loyalty as (
  select max(effective_loyalty) filter (where name = 'Знать') as nobles,
         min(effective_loyalty) filter (where status = 'Ключевое') as key_min,
         count(*) filter (where status = 'Ключевое')::integer as key_count
  from fauxlore.effective_estate_loyalties(target_state)
), owned as (
  select p.id, p.development, coalesce(p.development_fraction, 0) as development_fraction, p.province_class,
    (select c.name
       from fauxlore.province_resources_slot s
       join fauxlore.map_categories c on c.layer = 'resources' and c.id = s.resource_id
      where s.province_id = p.id
      order by s.slot desc
      limit 1) as resource_name
  from fauxlore.provinces p
  join fauxlore.province_values own
    on own.province_id = p.id and own.layer = 'states' and own.category_id = target_state
  where p.kind = 'land'
), calc as (
  select o.*,
    fauxlore.state_permanent_modifier_total_ctx_source(
      target_state,
      array['development','urban_development','regional_development','forest_development','livestock_development',
        'metal_development','precious_development','ephemera_development'],
      o.id, o.resource_name,
      case when n.flag then l.nobles end,
      case when n.flag then l.key_min end,
      case when n.flag then l.key_count end,
      null) as all_growth,
    fauxlore.state_permanent_modifier_total_ctx_source(
      target_state,
      array['development','urban_development','regional_development','forest_development','livestock_development',
        'metal_development','precious_development','ephemera_development'],
      o.id, o.resource_name,
      case when n.flag then l.nobles end,
      case when n.flag then l.key_min end,
      case when n.flag then l.key_count end,
      'race') as race_growth
  from owned o cross join needs n cross join loyalty l
), split as (
  select c.*, c.all_growth - c.race_growth as base_growth from calc c
)
select s.id,
       s.development,
       s.development_fraction,
       case when s.base_growth = 0 then 0
         else least(s.base_growth,
           coalesce(least(coalesce(case when s.province_class in ('Поселение','Городок') then caps.cap_regional end, 1e12),
             caps.cap_development), s.base_growth))
       end + s.race_growth as growth
from split s cross join caps
$$;

revoke all on function fauxlore.state_permanent_modifier_total_ctx_source(integer, text[], integer, text, numeric, numeric, integer, text) from public;

commit;
