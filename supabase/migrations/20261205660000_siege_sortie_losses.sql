begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      if action_roll+campaign.sortie_bonus>=50 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка успешна: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка отбита: '||action_roll); end if;$old$,
    $new$      if action_roll+campaign.sortie_bonus>=90 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка крайне успешна: '||action_roll);
      elsif action_roll+campaign.sortie_bonus>=80 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка удачна: '||action_roll);
      elsif action_roll+campaign.sortie_bonus>=50 then
        update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*5)::integer)),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка успешна: '||action_roll);
      else
        update fauxlore.siege_campaigns set defense_morale=greatest(0,defense_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка отбита: '||action_roll);
      end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
