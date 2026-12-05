begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint; i integer;
begin
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  for i in 1..12 loop
    update fauxlore.siege_campaigns set attack_morale=100,defense_morale=100,status='active' where id=campaign_id;
    perform fauxlore.siege_api('admin/sieges/'||campaign_id||'/approve','POST','{}'::jsonb,null);
  end loop;
  if (select count(*) from fauxlore.siege_months m where m.siege_id=campaign_id)<>12 then raise exception 'Expected 12 months'; end if;
  if (select siege_year from fauxlore.siege_campaigns where id=campaign_id)<>2 then raise exception 'Expected siege year 2'; end if;
  if (select month_index from fauxlore.siege_campaigns where id=campaign_id)<>1 then raise exception 'Expected month 1 after rollover'; end if;
  raise notice 'Siege 12-month cycle passed';
end $test$;
rollback;
