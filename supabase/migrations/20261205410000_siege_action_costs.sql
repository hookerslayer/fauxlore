begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; action_roll integer;','month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; cost_prestige numeric; cost_gold numeric; action_roll integer;');
  fn:=replace(fn,$old$    if body->>'side'='attacker' and campaign.attacker_actions_left<=0 then$old$,
    $new$    select c.prestige,c.gold into cost_prestige,cost_gold from fauxlore.siege_action_cost(body->>'action',campaign.fort_level) c;
    if cost_prestige>campaign.reserved_prestige-campaign.spent_prestige then raise sqlstate '22023' using message='Недостаточно ОП в резерве осады'; end if;
    if cost_gold>campaign.reserved_gold-campaign.spent_gold then raise sqlstate '22023' using message='Недостаточно золота в резерве осады'; end if;
    update fauxlore.siege_campaigns set spent_prestige=spent_prestige+cost_prestige,spent_gold=spent_gold+cost_gold,updated_at=now() where id=siege_id_value;
    if body->>'side'='attacker' and campaign.attacker_actions_left<=0 then$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)$old$,
    $new$  if success and campaign.reserved_prestige>0 then
    update fauxlore.state_profiles set prestige=prestige+floor(campaign.reserved_prestige*.5)
      where state_id=campaign.attacker_state_id;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
      values(siege_id_value,campaign.month_index,actor.role,'refund','Возврат 50% ОП: '||floor(campaign.reserved_prestige*.5));
  end if;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
