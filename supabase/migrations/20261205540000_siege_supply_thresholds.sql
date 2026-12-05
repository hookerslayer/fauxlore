begin;
alter table fauxlore.siege_campaigns add column if not exists attack_supply_stage smallint not null default 0;
alter table fauxlore.siege_campaigns add column if not exists defense_supply_stage smallint not null default 0;

create or replace function fauxlore.siege_apply_supply_penalty(target_siege bigint)
returns void language plpgsql security definer set search_path='' as $fn$
declare c fauxlore.siege_campaigns; penalty numeric; next_stage smallint;
begin
  select * into c from fauxlore.siege_campaigns where id=target_siege for update;
  if not found then return; end if;
  if c.defense_supply<=0 and c.defense_supply_stage<4 then penalty:=30; next_stage:=4;
  elsif c.defense_supply<=15 and c.defense_supply_stage<3 then penalty:=15; next_stage:=3;
  elsif c.defense_supply<=30 and c.defense_supply_stage<2 then penalty:=10; next_stage:=2;
  elsif c.defense_supply<=50 and c.defense_supply_stage<1 then penalty:=10; next_stage:=1;
  else penalty:=0; next_stage:=null; end if;
  if next_stage is not null then
    update fauxlore.siege_campaigns set defense_morale=greatest(0,defense_morale-penalty),defense_supply_stage=next_stage,updated_at=now() where id=target_siege;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
      values(target_siege,c.month_index,'system','supply','Снабжение защиты ниже порога: БД −'||penalty);
  end if;
  if c.attack_supply<=0 and c.attack_supply_stage<4 then penalty:=30; next_stage:=4;
  elsif c.attack_supply<=15 and c.attack_supply_stage<3 then penalty:=15; next_stage:=3;
  elsif c.attack_supply<=30 and c.attack_supply_stage<2 then penalty:=10; next_stage:=2;
  elsif c.attack_supply<=50 and c.attack_supply_stage<1 then penalty:=10; next_stage:=1;
  else penalty:=0; next_stage:=null; end if;
  if next_stage is not null then
    update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-penalty),attack_supply_stage=next_stage,updated_at=now() where id=target_siege;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
      values(target_siege,c.month_index,'system','supply','Снабжение атаки ниже порога: БД −'||penalty);
  end if;
end $fn$;
revoke all on function fauxlore.siege_apply_supply_penalty(bigint) from public,anon,authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll$old$,
    $new$    perform fauxlore.siege_apply_supply_penalty(siege_id_value);
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
