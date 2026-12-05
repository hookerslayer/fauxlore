begin;
alter table fauxlore.siege_campaigns add column if not exists attacker_actions_left smallint not null default 1;
alter table fauxlore.siege_campaigns add column if not exists defender_actions_left smallint not null default 1;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    insert into fauxlore.siege_months(siege_id,siege_year,month_index,attacker_action$old$,
    $new$    if body->>'side'='attacker' and campaign.attacker_actions_left<=0 then raise sqlstate '22023' using message='Действия атакующего на этот месяц исчерпаны'; end if;
    if body->>'side'='defender' and campaign.defender_actions_left<=0 then raise sqlstate '22023' using message='Действия защитника на этот месяц исчерпаны'; end if;
    update fauxlore.siege_campaigns set
      attacker_actions_left=case when body->>'side'='attacker' then greatest(0,attacker_actions_left-1) else attacker_actions_left end,
      defender_actions_left=case when body->>'side'='defender' then greatest(0,defender_actions_left-1) else defender_actions_left end
      where id=siege_id_value;
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,attacker_action$new$);
  fn:=replace(fn,$old$attack_supply=greatest(0,attack_supply-attack_supply_delta),defense_supply=greatest(0,defense_supply-defense_supply_delta),$old$,
    $new$attack_supply=greatest(0,attack_supply-attack_supply_delta),defense_supply=greatest(0,defense_supply-defense_supply_delta),
      attacker_actions_left=case when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=18 then 2 else 1 end,$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,$old$'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,$old$,
    $new$'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,
    'attacker_actions_left',c.attacker_actions_left,'defender_actions_left',c.defender_actions_left,$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
