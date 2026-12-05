begin;
create table if not exists fauxlore.siege_weather (
  climate text not null,
  month_number smallint not null check (month_number between 1 and 12),
  attacker_morale_delta numeric(6,2) not null default 0,
  defender_morale_delta numeric(6,2) not null default 0,
  attack_loss numeric(6,2) not null default 0,
  defense_loss numeric(6,2) not null default 0,
  primary key(climate,month_number)
);
insert into fauxlore.siege_weather(climate,month_number,attacker_morale_delta) values
('Умеренный',1,-10),('Умеренный',2,-6),('Умеренный',3,-3),('Умеренный',4,0),('Умеренный',5,0),('Умеренный',6,-5),
('Умеренный',7,-10),('Умеренный',8,-10),('Умеренный',9,-5),('Умеренный',10,0),('Умеренный',11,0),('Умеренный',12,-5),
('Тропический',1,-5),('Тропический',2,-5),('Тропический',3,-3),('Тропический',4,0),('Тропический',5,-5),('Тропический',6,-10),
('Тропический',7,-15),('Тропический',8,-15),('Тропический',9,-10),('Тропический',10,-5),('Тропический',11,0),('Тропический',12,-3),
('Холодный',1,-25),('Холодный',2,-20),('Холодный',3,-15),('Холодный',4,-5),('Холодный',5,0),('Холодный',6,0),
('Холодный',7,0),('Холодный',8,0),('Холодный',9,-5),('Холодный',10,-10),('Холодный',11,-15),('Холодный',12,-20)
on conflict(climate,month_number) do update set attacker_morale_delta=excluded.attacker_morale_delta;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; cost_prestige numeric;','month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; cost_prestige numeric; weather_attack numeric; weather_defense numeric;');
  fn:=replace(fn,$old$    if (select climate from fauxlore.siege_campaigns where id=siege_id_value)='Холодный'
        and ((((select start_month from fauxlore.siege_campaigns where id=siege_id_value)+approved_month-2)%12)+1) in (11,12,1,2,3) then
      attack_delta:=attack_delta-10; end if;
    if (select climate from fauxlore.siege_campaigns where id=siege_id_value)='Тропический'
        and ((((select start_month from fauxlore.siege_campaigns where id=siege_id_value)+approved_month-2)%12)+1) in (6,7,8,9) then
      attack_delta:=attack_delta-10; end if;$old$,
    $new$    select coalesce(w.attacker_morale_delta,0),coalesce(w.defender_morale_delta,0) into weather_attack,weather_defense
      from fauxlore.siege_weather w
      where w.climate=campaign.climate and w.month_number=((campaign.start_month+approved_month-2)%12)+1;
    attack_delta:=attack_delta+coalesce(weather_attack,0); defense_delta:=defense_delta+coalesce(weather_defense,0);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
