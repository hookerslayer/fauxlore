begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint;
begin
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  update fauxlore.siege_campaigns set attacker_actions_left=2 where id=campaign_id;
  perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Закопать ров"}'::jsonb,null);
  perform fauxlore.siege_api('my/sieges/'||campaign_id||'/action','POST','{"side":"attacker","action":"Закопать ров"}'::jsonb,null);
  if (select jsonb_array_length(attacker_actions) from fauxlore.siege_months where siege_id=campaign_id and month_index=1)<>2 then
    raise exception 'Second action not stored in the month';
  end if;
  raise notice 'Siege multi-action check passed';
end $test$;
rollback;
