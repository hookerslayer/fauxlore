begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$old$,
    $new$  if not success and stage_value>=2 then
    update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='ladders' and quantity>0;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
      values(siege_id_value,campaign.month_index,actor.role,'equipment','Потеряны лестницы при провале штурма');
  end if;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
