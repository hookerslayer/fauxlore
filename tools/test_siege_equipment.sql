begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint;
begin
  update fauxlore.state_treasuries set balance=greatest(balance,100000) where state_id=1 and estate='Корона';
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  perform fauxlore.siege_fund_api('my/sieges/'||campaign_id||'/fund','POST','{"gold":20000}'::jsonb,null);
  perform fauxlore.siege_equipment_api('my/sieges/'||campaign_id||'/equipment','POST','{"kind":"trebuchet","quantity":1}'::jsonb,null);
  perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Пробить брешь"}'::jsonb,null);
  if not exists(select 1 from fauxlore.siege_log where siege_id=campaign_id and kind='breach') then raise exception 'Breach not logged'; end if;
  update fauxlore.siege_campaigns set attacker_actions_left=1 where id=campaign_id;
  perform fauxlore.siege_equipment_api('my/sieges/'||campaign_id||'/equipment','POST','{"kind":"ram","quantity":1}'::jsonb,null);
  perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Выбить ворота"}'::jsonb,null);
  if not exists(select 1 from fauxlore.siege_log where siege_id=campaign_id and kind='gates') then raise exception 'Gate action not logged'; end if;
  update fauxlore.siege_campaigns set attacker_actions_left=1 where id=campaign_id;
  update fauxlore.siege_equipment set quantity=0 where siege_id=campaign_id and kind='ram';
  begin
    perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Выбить ворота"}'::jsonb,null);
    raise exception 'Gate action should require a ram';
  exception when sqlstate '22023' then null;
  end;
  raise notice 'Siege equipment checks passed';
end $test$;
rollback;
