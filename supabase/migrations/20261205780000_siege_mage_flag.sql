begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Маги пострадали от магической болезни');$old$,
    $new$        update fauxlore.siege_campaigns set mage_disabled=true where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Маги пострадали от магической болезни');$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
