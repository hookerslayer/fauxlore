begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'defense','Оборона усилена: БД +5');
    end if;$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'defense','Оборона усилена: БД +5');
    elsif body->>'side'='attacker' and body->>'action'='Укрепить лагерь' then
      update fauxlore.siege_campaigns set attack_morale=least(100,attack_morale+5),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'camp','Лагерь укреплён: БД +5');
    elsif body->>'side'='attacker' and body->>'action'='Закопать ров' then
      action_roll:=1+floor(random()*100)::integer;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch',case when action_roll>=85 then 'Ров закопан: ' else 'Ров не закопан: ' end||action_roll);
    elsif body->>'side'='attacker' and body->>'action'='Ограбить местных' then
      action_roll:=1+floor(random()*15)::integer;
      update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'forage','Фуражировка: снабжение +'||action_roll);
    elsif body->>'side'='attacker' and body->>'action'='Выжигание окрестностей' then
      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
