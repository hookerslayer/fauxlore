begin;
select set_config('request.jwt.claim.sub',(select auth_user_id::text from fauxlore.accounts where role='admin' limit 1),true);
set local role authenticated;
select 'preview' as step, (fauxlore.raid_preview(1375,39)->>'chance') chance, (fauxlore.raid_preview(1375,39)->>'remaining_raids') remaining;
select 'execute' as step, fauxlore.raid_execute(1375,39,gen_random_uuid()) result;
reset role;
update fauxlore.military_formations set raid_success_turn=(select turn from fauxlore.game_calendar where singleton),raid_success_count=3,raid_blocked_turn=null where id=39;
set local role authenticated;
do $$
begin
  perform fauxlore.raid_execute(1375,39,gen_random_uuid());
  raise exception 'ожидалась блокировка лимита';
exception when sqlstate '22023' then
  raise notice 'limit block ok: %',sqlerrm;
end $$;
reset role;
select 'losses' as step, fauxlore.raid_apply_formation_losses(39,10);
select 'garrison losses' as step, fauxlore.raid_apply_garrison_losses(1375,10);
select 'events' as step, count(*) from fauxlore.raid_events;
rollback;
