begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch',case when action_roll>=85 then 'Ров закопан: ' else 'Ров не закопан: ' end||action_roll);$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch',case when action_roll>=85 then 'Ров закопан: ' else 'Ров не закопан: ' end||action_roll);
      update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*4)::integer-1)),
        defense_morale=greatest(0,defense_morale-(1+floor(random()*2)::integer-1)),updated_at=now() where id=siege_id_value;$new$);
  fn:=replace(fn,$old$      update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'forage','Фуражировка: снабжение +'||action_roll);$old$,
    $new$      update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer)),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'forage','Фуражировка: снабжение +'||action_roll);$new$);
  fn:=replace(fn,$old$      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');$old$,
    $new$      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
