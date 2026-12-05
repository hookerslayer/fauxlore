begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота устояли: '||action_roll); end if;$old$,
    $new$      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота устояли: '||action_roll);
        if action_roll<=10 then
          update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='ram' and quantity>0;
          insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Таран сломан при выбивании ворот');
        end if;
      end if;$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='ladders' and quantity>0;$old$,
    $new$    update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='ladders' and quantity>0;
    update fauxlore.siege_equipment set quantity=greatest(0,quantity-1) where siege_id=siege_id_value and kind='mantlets' and quantity>0;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
