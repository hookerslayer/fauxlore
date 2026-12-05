begin;
create or replace function fauxlore.siege_breach_threshold(target_siege bigint)
returns numeric language sql stable security definer set search_path='' as $fn$
  select case when exists(select 1 from fauxlore.siege_equipment where siege_id=target_siege and kind='bombard' and quantity>0) then 30
    when exists(select 1 from fauxlore.siege_equipment where siege_id=target_siege and kind='culverin' and quantity>0) then 50
    else 70 end
$fn$;
create or replace function fauxlore.siege_breach_bonus(target_siege bigint)
returns numeric language sql stable security definer set search_path='' as $fn$
  select coalesce(sum(case kind when 'trebuchet' then 1 when 'culverin' then 3 when 'bombard' then 10 else 0 end),0)
  from fauxlore.siege_equipment where siege_id=target_siege
$fn$;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'if action_roll>70 then update fauxlore.siege_campaigns set breaches=least(3,breaches+1)',
    'if action_roll+fauxlore.siege_breach_bonus(siege_id_value) > fauxlore.siege_breach_threshold(siege_id_value) then update fauxlore.siege_campaigns set breaches=least(3,breaches+1)');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
