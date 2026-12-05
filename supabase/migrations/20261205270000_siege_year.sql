begin;
alter table fauxlore.siege_campaigns add column if not exists siege_year smallint not null default 1;
alter table fauxlore.siege_months add column if not exists siege_year smallint not null default 1;
alter table fauxlore.siege_months drop constraint if exists siege_months_siege_id_month_index_key;
create unique index if not exists siege_months_year_month on fauxlore.siege_months(siege_id,siege_year,month_index);

create or replace function fauxlore.siege_snapshot(target_siege bigint)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select jsonb_build_object(
    'id',c.id,'province_id',c.province_id,'marker_id',c.marker_id,
    'attacker_state_id',c.attacker_state_id,'defender_state_id',c.defender_state_id,
    'fort_level',c.fort_level,'month_index',c.month_index,'siege_year',c.siege_year,
    'attack_morale',c.attack_morale,'defense_morale',c.defense_morale,
    'attack_supply',c.attack_supply,'defense_supply',c.defense_supply,
    'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,
    'months',coalesce((select jsonb_agg(to_jsonb(m) order by m.siege_year,m.month_index) from fauxlore.siege_months m where m.siege_id=c.id),'[]'::jsonb),
    'log',coalesce((select jsonb_agg(to_jsonb(l) order by l.id) from fauxlore.siege_log l where l.siege_id=c.id),'[]'::jsonb))
  from fauxlore.siege_campaigns c where c.id=target_siege
$fn$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'month_row fauxlore.siege_months; event_roll integer; morale_roll integer;','month_row fauxlore.siege_months; approved_year smallint; approved_month smallint; event_roll integer; morale_roll integer;');
  fn:=replace(fn,'if found and month_row.judge_approved then raise sqlstate ''22023'' using message=''Ход уже утверждён''; end if;','if found and month_row.judge_approved then raise sqlstate ''22023'' using message=''Ход уже утверждён''; end if;
    approved_year:=campaign.siege_year; approved_month:=campaign.month_index;');
  fn:=replace(fn,'month_index=case when month_index<12 then month_index+1 else 12 end,','month_index=case when month_index<12 then month_index+1 else 1 end,siege_year=case when month_index=12 then siege_year+1 else siege_year end,');
  fn:=replace(fn,'values(siege_id_value,greatest(1,campaign.month_index-1),event_roll,morale_roll,attack_loss,defense_loss,true,','values(siege_id_value,approved_year,approved_month,event_roll,morale_roll,attack_loss,defense_loss,true,');
  fn:=replace(fn,'on conflict(siege_id,month_index) do update set event_roll=excluded.event_roll','on conflict(siege_id,siege_year,month_index) do update set event_roll=excluded.event_roll');
  fn:=replace(fn,'values(siege_id_value,greatest(1,campaign.month_index-1),''judge'',''month''','values(siege_id_value,approved_month,''judge'',''month''');
  fn:=replace(fn,'values(siege_id_value,campaign.month_index,case when body->>''side''=''attacker'' then body->>''action'' end,','values(siege_id_value,campaign.siege_year,campaign.month_index,case when body->>''side''=''attacker'' then body->>''action'' end,');
  fn:=replace(fn,'on conflict(siege_id,month_index) do update set','on conflict(siege_id,siege_year,month_index) do update set');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
