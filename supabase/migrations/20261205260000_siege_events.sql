begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'attack_loss numeric; defense_loss numeric; province_key integer;','attack_loss numeric; defense_loss numeric; attack_supply_delta numeric; defense_supply_delta numeric; province_key integer;');
  fn:=replace(fn,'attack_loss:=0; defense_loss:=0;','attack_loss:=0; defense_loss:=0; attack_supply_delta:=1; defense_supply_delta:=3;');
  fn:=replace(fn,'if event_roll=22 then attack_loss:=5; end if;',$old$if event_roll=2 then attack_delta:=attack_delta-8; defense_delta:=defense_delta-4; end if;
    if event_roll=4 then defense_supply_delta:=defense_supply_delta+5; end if;
    if event_roll=6 then attack_supply_delta:=attack_supply_delta+5; end if;
    if event_roll=22 then attack_loss:=5; end if;$old$);
  fn:=replace(fn,'attack_supply=greatest(0,attack_supply-1),defense_supply=greatest(0,defense_supply-3),','attack_supply=greatest(0,attack_supply-attack_supply_delta),defense_supply=greatest(0,defense_supply-defense_supply_delta),');
  fn:=replace(fn,'jsonb_build_object(''attack_delta'',attack_delta,''defense_delta'',defense_delta)','jsonb_build_object(''attack_delta'',attack_delta,''defense_delta'',defense_delta,''attack_supply_delta'',attack_supply_delta,''defense_supply_delta'',defense_supply_delta)');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
