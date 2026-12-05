begin;
create or replace function fauxlore.state_tax_forecast(target_state integer)
returns table(estate text,amount numeric)
language sql stable security definer set search_path='' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  profile as (
    select sp.state_id,
      fauxlore.effective_social_rate(sp.state_id,'crime',coalesce(sp.crime,.2)) crime,
      fauxlore.effective_social_rate(sp.state_id,'corruption',coalesce(sp.corruption,.2)) corruption
    from fauxlore.state_profiles sp where sp.state_id=target_state
  ),
  controlled as (
    select p.id,
      case
        when ov.category_id=target_state and (p.occupation is null or lower(p.occupation)=lower(target_name.name)) then 1::numeric
        when lower(p.occupation)=lower(target_name.name) then coalesce((cfg.config->>'occupationMultiplier')::numeric,.5)
        else 0::numeric
      end share
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories target_name on target_name.layer='states' and target_name.id=target_state
    cross join cfg
    where p.kind='land'
  ),
  lines as (
    select g.estate,g.gross,c.id province_id,
      floor((fauxlore.state_tax_breakdown(g.gross,p.crime,p.corruption,cfg.config)->>'net')::numeric
        *fauxlore.effective_province_tax_efficiency(target_state,c.id)
        *greatest(0,least(100,fauxlore.effective_province_control(c.id,target_state)))::numeric/100) net
    from controlled c
    cross join cfg cross join profile p
    cross join lateral fauxlore.province_estate_gross_tax(c.id,target_state,c.share,cfg.config) g
    where c.share>0
  ),
  split as (
    select 'Корона'::text estate,
      floor(l.net*(1-coalesce((cfg.config->'estateTaxGreed'->>(fauxlore.estate_status_for(target_state,l.estate)||'|'||l.estate))::numeric,0))) amount
    from lines l cross join cfg
    union all
    select l.estate,
      l.net-floor(l.net*(1-coalesce((cfg.config->'estateTaxGreed'->>(fauxlore.estate_status_for(target_state,l.estate)||'|'||l.estate))::numeric,0)))
    from lines l cross join cfg
  )
  select estate,sum(amount)::numeric amount from split group by estate
$fn$;
notify pgrst,'reload schema';
commit;
