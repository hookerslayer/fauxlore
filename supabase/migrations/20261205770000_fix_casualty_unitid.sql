begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'insert into fauxlore.siege_casualties(siege_id,stage,side,unit_name,quantity,lost)',
    'insert into fauxlore.siege_casualties(siege_id,stage,side,unit_id,unit_name,quantity,lost)');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
