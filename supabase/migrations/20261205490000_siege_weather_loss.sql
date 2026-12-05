begin;
alter table fauxlore.siege_weather add column if not exists attack_loss numeric(6,2) not null default 0;
alter table fauxlore.siege_weather add column if not exists defense_loss numeric(6,2) not null default 0;
update fauxlore.siege_weather set attack_loss=case
  when climate='Холодный' and month_number in (1,2,3,11,12) then 2
  when climate='Тропический' and month_number in (6,7,8,9) then 1.5
  when climate='Умеренный' and month_number in (7,8) then 1
  else 0 end;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'weather_attack numeric; weather_defense numeric;','weather_attack numeric; weather_defense numeric; weather_attack_loss numeric; weather_defense_loss numeric;');
  fn:=replace(fn,$old$    select coalesce(w.attacker_morale_delta,0),coalesce(w.defender_morale_delta,0) into weather_attack,weather_defense
      from fauxlore.siege_weather w
      where w.climate=campaign.climate and w.month_number=((campaign.start_month+approved_month-2)%12)+1;
    attack_delta:=attack_delta+coalesce(weather_attack,0); defense_delta:=defense_delta+coalesce(weather_defense,0);$old$,
    $new$    select coalesce(w.attacker_morale_delta,0),coalesce(w.defender_morale_delta,0),coalesce(w.attack_loss,0),coalesce(w.defense_loss,0)
      into weather_attack,weather_defense,weather_attack_loss,weather_defense_loss
      from fauxlore.siege_weather w
      where w.climate=campaign.climate and w.month_number=((campaign.start_month+approved_month-2)%12)+1;
    attack_delta:=attack_delta+coalesce(weather_attack,0); defense_delta:=defense_delta+coalesce(weather_defense,0);
    attack_loss:=attack_loss+coalesce(weather_attack_loss,0); defense_loss:=defense_loss+coalesce(weather_defense_loss,0);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
