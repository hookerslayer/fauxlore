begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'attacker_actions_left=case when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=18 then 2 else 1 end,',
    'attacker_actions_left=case when event_roll=8 then 0 when event_roll=20 then 2 else 1 end,defender_actions_left=case when event_roll=10 then 0 when event_roll=18 then 2 else 1 end,');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
