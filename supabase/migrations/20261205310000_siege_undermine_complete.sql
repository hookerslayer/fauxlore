begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$where id=siege_id_value returning * into campaign;$old$,$new$where id=siege_id_value returning * into campaign;
    if campaign.undermine_target>0 then
      update fauxlore.siege_campaigns set undermine_progress=undermine_progress+1,updated_at=now()
        where id=siege_id_value returning * into campaign;
      if campaign.undermine_progress>=campaign.undermine_target then
        update fauxlore.siege_campaigns set breaches=least(3,breaches+1),undermine_target=0,undermine_progress=0,updated_at=now()
          where id=siege_id_value returning * into campaign;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
          values(siege_id_value,approved_month,actor.role,'undermine','Подкоп завершён: брешь');
      end if;
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
