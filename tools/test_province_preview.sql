-- Guard SQL-preview провинции после удаления calculateProvinceEconomy.
begin;

create temp table _province_preview_check on commit drop as
select s.id state_id,
  fauxlore.state_province_economy_preview(s.id) preview,
  fauxlore.state_population_growth(s.id) pop,
  fauxlore.state_recruitment(s.id) rec,
  coalesce((select sum(amount) from fauxlore.state_tax_forecast(s.id)),0) tax_total
from fauxlore.map_categories s
where s.layer='states' and s.id in (1, 3);

do $check$
declare bad integer;
begin
  select count(*) into bad
  from _province_preview_check x
  cross join lateral jsonb_array_elements(x.preview) r
  where jsonb_array_length(r->'slotLines') <>
      (select count(*) from fauxlore.province_slot_output((r->>'id')::integer));
  if bad > 0 then
    raise exception 'state_province_economy_preview: не совпало число слотов: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  cross join lateral jsonb_array_elements(x.preview) r
  cross join lateral jsonb_array_elements(r->'slotLines') l
  where not exists (
    select 1 from fauxlore.province_slot_output((r->>'id')::integer) o
    where o.slot=(l->>'slot')::integer and o.resource_name=l->>'name'
      and o.amount=(l->>'amount')::numeric
  );
  if bad > 0 then
    raise exception 'state_province_economy_preview: слоты не совпали с province_slot_output: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  cross join lateral jsonb_array_elements(x.preview) r
  where r->'production' is not null
    and (r->>'production')::numeric <>
      (select coalesce(sum((l->>'value')::numeric),0) from jsonb_array_elements(r->'slotLines') l);
  if bad > 0 then
    raise exception 'state_province_economy_preview: production != сумме value слотов: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  where abs(coalesce((select sum((r->>'taxes')::numeric)
      from jsonb_array_elements(x.preview) r),0) - x.tax_total) > 0.01;
  if bad > 0 then
    raise exception 'state_province_economy_preview: сумма налогов != state_tax_forecast: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  where abs(coalesce((select sum((r->>'populationGrowth')::numeric)
      from jsonb_array_elements(x.preview) r),0)
      - coalesce((x.pop->>'population_growth')::numeric,0)) > 0.01;
  if bad > 0 then
    raise exception 'state_province_economy_preview: прирост населения != state_population_growth: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  where abs(coalesce((select sum((r->>'recruitGrowth')::numeric)
      from jsonb_array_elements(x.preview) r),0)
      - coalesce((x.rec->>'recruit_growth')::numeric,0)) > 0.01
    or abs(coalesce((select sum((r->>'recruitLimit')::numeric)
      from jsonb_array_elements(x.preview) r),0)
      - coalesce((x.rec->>'recruit_limit')::numeric,0)) > 0.01;
  if bad > 0 then
    raise exception 'state_province_economy_preview: рекрутский прогноз != state_recruitment: %', bad;
  end if;

  select count(*) into bad
  from _province_preview_check x
  cross join lateral jsonb_array_elements(x.preview) r
  where r->'value' is null or r->'tradeInfluence' is null
    or r->'currentControl' is null or r->'effectiveControl' is null
    or r->'controlCap' is null;
  if bad > 0 then
    raise exception 'state_province_economy_preview: обязательные поля пусты: %', bad;
  end if;

  raise notice 'Province preview SQL checks passed';
end $check$;

rollback;
