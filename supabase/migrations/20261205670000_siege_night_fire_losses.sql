begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    elsif body->>'side'='defender' and body->>'action'='Ночная вылазка' then
      update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Ночная вылазка: снабжение атаки -3');$old$,
    $new$    elsif body->>'side'='defender' and body->>'action'='Ночная вылазка' then
      action_roll:=1+floor(random()*100)::integer;
      update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3),
        defense_morale=case when action_roll<70 then greatest(0,defense_morale-2) else defense_morale end,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie',case when action_roll>=70 then 'Ночная вылазка удачна: снабжение атаки -3' else 'Ночная вылазка: потери 2% БД защиты' end);$new$);
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      action_roll:=1+floor(random()*100)::integer;$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      action_roll:=1+floor(random()*100)::integer;
      update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer-1)),updated_at=now() where id=siege_id_value;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
