begin;
alter table fauxlore.siege_equipment drop constraint if exists siege_equipment_kind_check;
alter table fauxlore.siege_equipment add constraint siege_equipment_kind_check check (kind in ('ladders','mantlets','ram','trebuchet','culverin','bombard'));
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_equipment_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'if kind_value not in (''ladders'',''mantlets'',''ram'') or quantity_value<1 then','if kind_value not in (''ladders'',''mantlets'',''ram'',''trebuchet'',''culverin'',''bombard'') or quantity_value<1 then');
  fn:=replace(fn,'cost:=quantity_value*(case kind_value when ''ladders'' then 800 when ''mantlets'' then 800 else 1500 end);',
    'cost:=quantity_value*(case kind_value when ''ladders'' then 800 when ''mantlets'' then 800 when ''ram'' then 1500 when ''culverin'' then 1500 when ''trebuchet'' then 2500 else 3000 end);');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    if body->>'side'='attacker' and body->>'action'='Выбить ворота'$old$,
    $new$    if body->>'side'='attacker' and body->>'action'='Пробить брешь'
        and not exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind in ('trebuchet','culverin','bombard') and e.quantity>0) then
      raise sqlstate '22023' using message='Для пробития бреши нужны осадные орудия';
    end if;
    if body->>'side'='attacker' and body->>'action'='Выбить ворота'$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
