begin;
alter table fauxlore.siege_campaigns add column if not exists start_month smallint not null default 1 check (start_month between 1 and 12);
alter table fauxlore.siege_campaigns add column if not exists climate text not null default 'Умеренный';

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    returning id into siege_id_value;$old$,
    $new$    returning id into siege_id_value;
    update fauxlore.siege_campaigns c set start_month=coalesce(nullif((body->>'start_month')::smallint,0),1),
      climate=coalesce((select mc.name from fauxlore.province_values pv join fauxlore.map_categories mc on mc.layer='climate' and mc.id=pv.category_id
        where pv.province_id=province_key and pv.layer='climate'),'Умеренный')
      where c.id=siege_id_value;$new$);
  fn:=replace(fn,$old$if event_roll=2 then attack_delta:=attack_delta-8; defense_delta:=defense_delta-4; end if;$old$,
    $new$if (select climate from fauxlore.siege_campaigns where id=siege_id_value)='Холодный'
        and ((((select start_month from fauxlore.siege_campaigns where id=siege_id_value)+approved_month-2)%12)+1) in (11,12,1,2,3) then
      attack_delta:=attack_delta-10; end if;
    if (select climate from fauxlore.siege_campaigns where id=siege_id_value)='Тропический'
        and ((((select start_month from fauxlore.siege_campaigns where id=siege_id_value)+approved_month-2)%12)+1) in (6,7,8,9) then
      attack_delta:=attack_delta-10; end if;
    if event_roll=2 then attack_delta:=attack_delta-8; defense_delta:=defense_delta-4; end if;$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,$old$'fort_level',c.fort_level,'month_index',c.month_index,'siege_year',c.siege_year,$old$,
    $new$'fort_level',c.fort_level,'month_index',c.month_index,'siege_year',c.siege_year,'start_month',c.start_month,'climate',c.climate,$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
