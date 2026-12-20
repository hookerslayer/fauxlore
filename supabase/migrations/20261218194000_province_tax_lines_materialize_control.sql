-- effective_province_control/effective_province_tax_efficiency зависят только от провинции
-- и государства, но раньше вызывались в SELECT по одной строке на каждое сословие.
-- Материализуем их один раз на провинцию: это убирает 4x повторный тяжёлый расчёт
-- (state_development_overload_ratio, модификаторы контроля и т.п.).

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
  control as materialized (
    select fauxlore.effective_province_tax_efficiency(target_state,target_province) tax_efficiency,
      greatest(0,least(100,
        fauxlore.effective_province_control(target_province,target_state)))::numeric control
  ),
  gross_lines as (
    select g.estate, g.gross, b.breakdown
    from share s
    cross join cfg
    cross join profile p
    cross join control c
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
    floor((breakdown->>'net')::numeric * c.tax_efficiency * c.control / 100)::numeric
  from gross_lines cross join control c
$function$;
