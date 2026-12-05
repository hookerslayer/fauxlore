begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_capture(bigint)'::regprocedure);
  fn:=replace(fn,'update fauxlore.garrison_sites set state_id=c.attacker_state_id where province_id=c.province_id;',
    'delete from fauxlore.garrison_units where province_id=c.province_id;
  update fauxlore.garrison_sites set state_id=c.attacker_state_id where province_id=c.province_id;');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
