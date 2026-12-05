begin;
create or replace function fauxlore.siege_supply_cost(target_province integer)
returns table(attack_cost numeric,defense_cost numeric) language plpgsql stable security definer set search_path='' as $fn$
declare base_defense numeric; river boolean; terrain text;
begin
  base_defense:=case when exists(select 1 from fauxlore.map_markers where province_id=target_province and type in ('city','capital')) then 8 else 3 end;
  river:=exists(select 1 from fauxlore.province_values pv join fauxlore.map_categories mc on mc.id=pv.category_id
    where pv.province_id=target_province and mc.layer='river' and mc.name='Река');
  select mc.name into terrain from fauxlore.province_values pv join fauxlore.map_categories mc on mc.id=pv.category_id
    where pv.province_id=target_province and mc.layer='terrain' limit 1;
  return query select
    greatest(0, -case when river then 3 else 0 end
      + case terrain when 'Пустыня' then 6 when 'Горы' then 3 when 'Болота' then 3 else 0 end),
    greatest(0, base_defense - case when river then 3 else 0 end
      + case terrain when 'Пустыня' then 3 when 'Горы' then 2 when 'Болота' then 1 else 0 end);
end $fn$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'attack_loss:=0; defense_loss:=0; attack_supply_delta:=1; defense_supply_delta:=3;',
    'attack_loss:=0; defense_loss:=0; select s.attack_cost,s.defense_cost into attack_supply_delta,defense_supply_delta from fauxlore.siege_supply_cost(campaign.province_id) s;');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
