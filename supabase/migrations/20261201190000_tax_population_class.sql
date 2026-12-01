-- Этап 2.2f: налоги и сословные доли по классу провинции.
-- Старые названия типов сохранены как запасной вариант.
create or replace function fauxlore.province_tax_efficiency(province_type text)
returns numeric language sql immutable set search_path='' as $fn$
select case when adjustment is null then null
  else greatest(0::numeric,least(1::numeric,fauxlore.province_tax_efficiency_base()+adjustment)) end
from (select case province_type
  when 'Столичная' then .2::numeric when 'Городская' then .1::numeric when 'Регион' then -.2::numeric
  when 'Колония' then -.5::numeric when 'Поселение' then -.2::numeric when 'Городок' then 0::numeric
  when 'Город' then .15::numeric when 'Столица' then .2::numeric else null::numeric end adjustment) modifiers
$fn$;

create or replace function fauxlore.estate_population(province_kind text, inhabitants bigint)
returns table(estate text, population bigint)
language sql immutable set search_path='' as $fn$
with shares as (
  select case province_kind
      when 'Регион' then .01 when 'Городская' then .02 when 'Столичная' then .03
      when 'Колония' then .005 when 'Поселение' then .01 when 'Городок' then .015 when 'Город' then .025 when 'Столица' then .035 end noble,
    case province_kind
      when 'Регион' then .02 when 'Городская' then .03 when 'Столичная' then .04
      when 'Колония' then .01 when 'Поселение' then .02 when 'Городок' then .025 when 'Город' then .035 when 'Столица' then .045 end clergy,
    case province_kind
      when 'Регион' then .05 when 'Городская' then .30 when 'Столичная' then .38
      when 'Колония' then 0 when 'Поселение' then 0 when 'Городок' then .192 when 'Город' then .329 when 'Столица' then .46 end burgher
), counts as (
  select floor(greatest(inhabitants,0)::numeric*noble)::bigint noble,
    floor(greatest(inhabitants,0)::numeric*clergy)::bigint clergy,
    floor(greatest(inhabitants,0)::numeric*burgher)::bigint burgher
  from shares where noble is not null and inhabitants is not null
)
select 'Знать'::text,noble from counts union all
select 'Духовенство',clergy from counts union all
select 'Горожане',burgher from counts union all
select 'Крестьяне',greatest(inhabitants,0)-noble-clergy-burgher from counts
$fn$;

do $migration$
declare r record; newdef text;
begin
  for r in
    select p.oid, pg_get_functiondef(p.oid) def
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='fauxlore' and p.prokind='f'
      and (pg_get_functiondef(p.oid) like '%province_tax_efficiency(p.province_type)%'
        or pg_get_functiondef(p.oid) like '%estate_population(p.province_type,%')
  loop
    newdef:=replace(r.def,'province_tax_efficiency(p.province_type)','province_tax_efficiency(coalesce(p.province_class,p.province_type))');
    newdef:=replace(newdef,'estate_population(p.province_type,','estate_population(coalesce(p.province_class,p.province_type),');
    execute newdef;
  end loop;
end $migration$;
notify pgrst,'reload schema';
