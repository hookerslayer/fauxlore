begin;
alter table fauxlore.siege_campaigns add column if not exists fireball_year smallint not null default 0;
alter table fauxlore.siege_campaigns add column if not exists fireball_count smallint not null default 0;
alter table fauxlore.siege_months add column if not exists attacker_actions jsonb not null default '[]'::jsonb;
alter table fauxlore.siege_months add column if not exists defender_actions jsonb not null default '[]'::jsonb;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$      if campaign.mage_disabled then raise sqlstate '22023' using message='Маги уже поражены магической болезнью'; end if;$old$,
    $new$      if campaign.mage_disabled then raise sqlstate '22023' using message='Маги уже поражены магической болезнью'; end if;
      if campaign.fireball_year=campaign.siege_year and campaign.fireball_count>=3 then
        raise sqlstate '22023' using message='Фаерболы уже использованы трижды в этом году'; end if;
      update fauxlore.siege_campaigns set fireball_year=campaign.siege_year,
        fireball_count=case when fireball_year=campaign.siege_year then fireball_count+1 else 1 end,updated_at=now()
        where id=siege_id_value;$new$);
  fn:=replace(fn,'if action_roll=1 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5) where id=siege_id_value;',
    'if action_roll=1 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-(1+floor(random()*15)::integer)) where id=siege_id_value;');
  fn:=replace(fn,$old$        defender_action=coalesce(excluded.defender_action,fauxlore.siege_months.defender_action);$old$,
    $new$        defender_action=coalesce(excluded.defender_action,fauxlore.siege_months.defender_action);
    update fauxlore.siege_months set
      attacker_actions=case when body->>'side'='attacker' then attacker_actions||jsonb_build_array(body->>'action') else attacker_actions end,
      defender_actions=case when body->>'side'='defender' then defender_actions||jsonb_build_array(body->>'action') else defender_actions end
      where siege_id=siege_id_value and siege_year=campaign.siege_year and month_index=campaign.month_index;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
