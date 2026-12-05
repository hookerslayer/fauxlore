begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    insert into fauxlore.siege_months(siege_id,month_index,attacker_action,defender_action)
      values(siege_id_value,campaign.siege_year,campaign.month_index,case when body->>'side'='attacker' then body->>'action' end,$old$,
    $new$    if body->>'side'='attacker' and campaign.attacker_actions_left<=0 then raise sqlstate '22023' using message='Действия атакующего на этот месяц исчерпаны'; end if;
    if body->>'side'='defender' and campaign.defender_actions_left<=0 then raise sqlstate '22023' using message='Действия защитника на этот месяц исчерпаны'; end if;
    select c.prestige,c.gold into cost_prestige,cost_gold from fauxlore.siege_action_cost(body->>'action',campaign.fort_level) c;
    if cost_prestige>campaign.reserved_prestige-campaign.spent_prestige then raise sqlstate '22023' using message='Недостаточно ОП в резерве осады'; end if;
    if cost_gold>campaign.reserved_gold-campaign.spent_gold then raise sqlstate '22023' using message='Недостаточно золота в резерве осады'; end if;
    update fauxlore.siege_campaigns set spent_prestige=spent_prestige+cost_prestige,spent_gold=spent_gold+cost_gold,updated_at=now() where id=siege_id_value;
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,attacker_action,defender_action)
      values(siege_id_value,campaign.siege_year,campaign.month_index,case when body->>'side'='attacker' then body->>'action' end,$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
