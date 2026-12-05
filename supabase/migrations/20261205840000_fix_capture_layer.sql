begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_capture(bigint)'::regprocedure);
  fn:=replace(fn,'insert into fauxlore.province_values(province_id,category_id)
    select c.province_id,mc.id from fauxlore.map_categories mc where mc.layer=''states'' and mc.id=c.attacker_state_id',
    'insert into fauxlore.province_values(province_id,layer,category_id)
    select c.province_id,''states'',mc.id from fauxlore.map_categories mc where mc.layer=''states'' and mc.id=c.attacker_state_id');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
