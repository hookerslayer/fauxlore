begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint; attempt integer; stage_now integer;
begin
  update fauxlore.state_treasuries set balance=greatest(balance,100000) where state_id=1 and estate='Корона';
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  update fauxlore.siege_campaigns set defender_units='[{"unit_id":1,"quantity":100}]'::jsonb where id=campaign_id;
  perform fauxlore.siege_fund_api('my/sieges/'||campaign_id||'/fund','POST','{"gold":30000}'::jsonb,null);
  perform fauxlore.siege_equipment_api('my/sieges/'||campaign_id||'/equipment','POST','{"kind":"ladders","quantity":5}'::jsonb,null);
  perform fauxlore.siege_equipment_api('my/sieges/'||campaign_id||'/equipment','POST','{"kind":"mantlets","quantity":5}'::jsonb,null);
  perform fauxlore.siege_equipment_api('my/sieges/'||campaign_id||'/equipment','POST','{"kind":"trebuchet","quantity":1}'::jsonb,null);
  for attempt in 1..60 loop
    select assault_stage into stage_now from fauxlore.siege_campaigns where id=campaign_id;
    exit when stage_now>=3;
    perform fauxlore.siege_assault_step_api('my/sieges/'||campaign_id||'/assault-step','POST',jsonb_build_object('stage',stage_now+1),null);
  end loop;
  select assault_stage into stage_now from fauxlore.siege_campaigns where id=campaign_id;
  if stage_now<>3 then raise exception 'Assault did not reach stage 3'; end if;
  if (select count(*) from fauxlore.siege_casualties where siege_id=campaign_id)=0 then raise exception 'No casualties recorded'; end if;
  if not exists(select 1 from fauxlore.siege_log where siege_id=campaign_id and kind='assault_step') then raise exception 'No assault log'; end if;
  raise notice 'Siege assault stages passed';
end $test$;
rollback;
