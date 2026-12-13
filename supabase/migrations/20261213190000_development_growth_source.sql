-- Рост развития считается одним кодом для начисления и для показа в таблице.
-- Раньше триггер хода брал ресурс из слотов провинции, а state_development_growth_api
-- для вкладки «Провинции» — из устаревшего слоя province_values и без условий
-- лояльности. Из-за этого дварфы с металлами в слоте 3 видели 0, хотя рост шёл,
-- а столица без металла показывала ложный бонус.

begin;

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
    fauxlore.state_permanent_modifier_total_ctx(
      target_state,
      array['development','urban_development','regional_development','forest_development','livestock_development',
        'metal_development','precious_development','ephemera_development'],
      o.id,
      o.resource_name,
      case when n.flag then l.nobles end,
      case when n.flag then l.key_min end,
      case when n.flag then l.key_count end
    ) as raw_growth
  from owned o cross join needs n cross join loyalty l
)
select c.id,
       c.development,
       c.development_fraction,
       case when c.raw_growth = 0 then 0
         else least(c.raw_growth,
           coalesce(least(coalesce(case when c.province_class in ('Поселение','Городок') then caps.cap_regional end, 1e12),
             caps.cap_development), c.raw_growth))
       end as growth
from calc c cross join caps
$$;

create or replace function public.state_development_growth_api(target_state integer) returns jsonb
    language plpgsql
    security definer
    set search_path to ''
    as $$
declare actor fauxlore.accounts; p record; result jsonb := '[]'::jsonb;
begin
  actor := fauxlore.current_account();
  if actor.id is null or (actor.role is distinct from 'admin'
      and not exists(select 1 from fauxlore.account_states where account_id = actor.id and state_id = target_state)) then
    raise sqlstate '42501' using message = 'Нет доступа к государству';
  end if;
  for p in select * from fauxlore.state_development_growth_rows(target_state) order by province_id loop
    result := result || jsonb_build_array(jsonb_build_object(
      'id', p.province_id, 'development', p.development, 'growth', p.growth));
  end loop;
  return result;
end $$;

create or replace function fauxlore.apply_permanent_development_on_turn() returns trigger
    language plpgsql
    security definer
    set search_path to ''
    as $$
declare st record; p record; accumulated numeric; whole_gain integer;
  ids integer[] := '{}'; gains integer[] := '{}'; fractions numeric[] := '{}';
begin
  if (new.year, new.turn) = (old.year, old.turn) then return new; end if;
  for st in select distinct owner.category_id state_id
      from fauxlore.provinces province
      join fauxlore.province_values owner on owner.province_id = province.id and owner.layer = 'states'
      where province.kind = 'land'
      order by 1 loop
    for p in select * from fauxlore.state_development_growth_rows(st.state_id) loop
      if p.growth = 0 or p.development is null then continue; end if;
      accumulated := greatest(-p.development, least(1000000 - p.development, p.development_fraction + p.growth));
      whole_gain := floor(accumulated)::integer;
      ids := ids || p.province_id;
      gains := gains || whole_gain;
      fractions := fractions || (accumulated - whole_gain);
    end loop;
  end loop;
  if cardinality(ids) > 0 then
    update fauxlore.provinces pr
       set development = pr.development + g.gain, development_fraction = g.fraction
      from unnest(ids, gains, fractions) as g(id, gain, fraction)
     where pr.id = g.id;
  end if;
  perform fauxlore.advance_province_class_growth();
  return new;
end
$$;

-- Помощник нужен только SECURITY DEFINER функциям; гостям и игрокам он не выдаётся.
revoke all on function fauxlore.state_development_growth_rows(integer) from public;

commit;
