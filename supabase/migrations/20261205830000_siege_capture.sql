begin;
create or replace function fauxlore.siege_capture(target_siege bigint)
returns void language plpgsql security definer set search_path='' as $fn$
declare c fauxlore.siege_campaigns;
begin
  select * into c from fauxlore.siege_campaigns where id=target_siege;
  if not found then return; end if;
  update fauxlore.map_markers set state_id=c.attacker_state_id where province_id=c.province_id;
  delete from fauxlore.province_values pv using fauxlore.map_categories mc
    where pv.category_id=mc.id and pv.province_id=c.province_id and mc.layer='states';
  insert into fauxlore.province_values(province_id,category_id)
    select c.province_id,mc.id from fauxlore.map_categories mc where mc.layer='states' and mc.id=c.attacker_state_id
    on conflict do nothing;
  update fauxlore.garrison_sites set state_id=c.attacker_state_id where province_id=c.province_id;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
    values(c.id,c.month_index,'system','capture','Крепость перешла атакующему');
end $fn$;
revoke all on function fauxlore.siege_capture(bigint) from public,anon,authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;$old$,
    $new$    if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;
    if actor.role<>'admin' and body->>'side'='attacker' and not campaign.attacker_state_id=any(state_ids) then
      raise sqlstate '42501' using message='Нет доступа к стороне атакующего'; end if;
    if actor.role<>'admin' and body->>'side'='defender' then
      if campaign.defender_state_id is null or not campaign.defender_state_id=any(state_ids) then
        raise sqlstate '42501' using message='Нет доступа к стороне защитника'; end if;
    end if;$new$);
  fn:=replace(fn,$old$      status=case when success and stage_value=3 then 'captured' else status end,$old$,$new$      status=case when success and stage_value=3 then 'captured' else status end,$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$  perform fauxlore.siege_apply_step_losses(siege_id_value,stage_value);$old$,
    $new$  perform fauxlore.siege_apply_step_losses(siege_id_value,stage_value);
  if success and stage_value=3 then perform fauxlore.siege_capture(siege_id_value); end if;$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$  if success and campaign.reserved_prestige>0 then$old$,
    $new$  if success then perform fauxlore.siege_capture(siege_id_value); end if;
  if success and campaign.reserved_prestige>0 then$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
