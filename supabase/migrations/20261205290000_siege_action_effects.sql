begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; event_roll integer; morale_roll integer;','month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; action_roll integer; event_roll integer; morale_roll integer;');
  fn:=replace(fn,$old$values(siege_id_value,campaign.month_index,actor.role,body->>'side','Действие: '||coalesce(body->>'action','—'),body);$old$,
    $new$values(siege_id_value,campaign.month_index,actor.role,body->>'side','Действие: '||coalesce(body->>'action','—'),body);
    if body->>'side'='attacker' and body->>'action'='Пробить брешь' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>70 then update fauxlore.siege_campaigns set breaches=least(3,breaches+1),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь пробита: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'breach','Брешь не пробита: '||action_roll); end if;
    elsif body->>'side'='attacker' and body->>'action'='Выбить ворота' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>50 then update fauxlore.siege_campaigns set gates_broken=true,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота выбиты: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'gates','Ворота устояли: '||action_roll); end if;
    elsif body->>'side'='defender' and body->>'action'='Совершить вылазку' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>=50 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка успешна: '||action_roll);
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Вылазка отбита: '||action_roll); end if;
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
