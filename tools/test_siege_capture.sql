begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' and auth_user_id is not null limit 1),true);
do $test$
declare created jsonb; campaign_id bigint;
begin
  created:=fauxlore.siege_api('my/sieges','POST','{"province_id":1433,"attacker_state_id":1}'::jsonb,null);
  campaign_id:=(created->>'id')::bigint;
  insert into fauxlore.garrison_units(province_id,unit_id,quantity) values(1433,1,10)
    on conflict (province_id,unit_id) do update set quantity=10;
  update fauxlore.siege_campaigns set status='captured' where id=campaign_id;
  perform fauxlore.siege_capture(campaign_id);
  if exists(select 1 from fauxlore.garrison_units where province_id=1433) then raise exception 'Garrison was not cleared'; end if;
  if not exists(select 1 from fauxlore.map_markers where province_id=1433 and state_id=1) then raise exception 'Marker not transferred'; end if;
  if not exists(select 1 from fauxlore.province_values pv join fauxlore.map_categories mc on mc.id=pv.category_id
    where pv.province_id=1433 and mc.layer='states' and mc.id=1) then raise exception 'Province state not transferred'; end if;
  raise notice 'Siege capture transfer passed';
end $test$;
rollback;
