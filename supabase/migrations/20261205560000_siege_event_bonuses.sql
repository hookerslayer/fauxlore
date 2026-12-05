begin;
alter table fauxlore.siege_campaigns add column if not exists sortie_bonus smallint not null default 0;
alter table fauxlore.siege_campaigns add column if not exists assault_bonus smallint not null default 0;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$attacker_actions_left=case when event_roll=8 then 0 when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=10 then 0 when event_roll=18 then 2 else 1 end,$old$,
    $new$attacker_actions_left=case when event_roll=8 then 0 when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=10 then 0 when event_roll=18 then 2 else 1 end,
      sortie_bonus=case when event_roll=8 then 20 else 0 end,assault_bonus=case when event_roll=10 then 15 else 0 end,$new$);
  fn:=replace(fn,$old$if action_roll>=50 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5)$old$,
    $new$if action_roll+campaign.sortie_bonus>=50 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5)$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'bonus:=campaign.breaches*10+case when campaign.gates_broken then 15 else 0 end','bonus:=campaign.breaches*10+campaign.assault_bonus+case when campaign.gates_broken then 15 else 0 end');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
