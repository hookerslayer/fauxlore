begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint;
begin
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  update fauxlore.siege_campaigns set attacker_actions_left=0 where id=campaign_id;
  begin
    perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Укрепить лагерь"}'::jsonb,null);
    raise exception 'Action should have been rejected';
  exception when sqlstate '22023' then null;
  end;
  update fauxlore.siege_campaigns set attacker_actions_left=1,sortie_bonus=20,defense_supply=10 where id=campaign_id;
  perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"defender","action":"Совершить вылазку"}'::jsonb,null);
  if not exists(select 1 from fauxlore.siege_log where siege_id=campaign_id and kind='sortie') then raise exception 'Sortie not logged'; end if;
  perform fauxlore.siege_api('admin/sieges/'||campaign_id||'/approve','POST','{}'::jsonb,null);
  if (select defense_supply_stage from fauxlore.siege_campaigns where id=campaign_id)<3 then raise exception 'Supply threshold not applied'; end if;
  raise notice 'Siege event checks passed';
end $test$;
rollback;
