begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    attack_loss:=attack_loss+coalesce(weather_attack_loss,0); defense_loss:=defense_loss+coalesce(weather_defense_loss,0);$old$,
    $new$    attack_loss:=attack_loss+coalesce(weather_attack_loss,0); defense_loss:=defense_loss+coalesce(weather_defense_loss,0);
    attack_loss:=attack_loss+case campaign.attack_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;
    defense_loss:=defense_loss+case campaign.defense_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
