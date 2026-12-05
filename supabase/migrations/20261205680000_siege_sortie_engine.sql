begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      if action_roll+campaign.sortie_bonus>=90 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)),updated_at=now() where id=siege_id_value;$old$,
    $new$      if action_roll+campaign.sortie_bonus>=90 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)),updated_at=now() where id=siege_id_value;
        update fauxlore.siege_equipment set quantity=greatest(0,quantity-1)
          where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in ('trebuchet','culverin','bombard') and quantity>0 limit 1);
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
          values(siege_id_value,campaign.month_index,actor.role,'equipment','Вылазка повредила осадное орудие');$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
