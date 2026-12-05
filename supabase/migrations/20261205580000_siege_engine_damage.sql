begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь не пробита: '||action_roll); end if;$old$,
    $new$      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь не пробита: '||action_roll);
        if action_roll<=10 then
          update fauxlore.siege_equipment set quantity=greatest(0,quantity-1)
            where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in ('trebuchet','culverin','bombard') and quantity>0 limit 1);
          insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие разрушено при выстреле');
        end if;
      end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
