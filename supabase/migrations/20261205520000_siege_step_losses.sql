begin;
alter table fauxlore.siege_casualties add column if not exists stage smallint not null default 0;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'stage_value integer; roll_value integer; bonus integer; success boolean;','stage_value integer; roll_value integer; bonus integer; success boolean; loss_pct numeric;');
  fn:=replace(fn,$old$  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$old$,
    $new$  loss_pct:=case when stage_value=1 then 3 when stage_value=2 then 8 when success then 12 else 18 end;
  insert into fauxlore.siege_casualties(siege_id,stage,side,unit_name,quantity,lost)
    select siege_id_value,stage_value,'attacker',c.name,u.quantity,floor(u.quantity*loss_pct/100)
    from fauxlore.military_formations f join fauxlore.military_formation_units u on u.formation_id=f.id
    join fauxlore.military_unit_catalog c on c.id=u.unit_id
    where f.id=any(campaign.attacker_formation_ids) and f.active;
  insert into fauxlore.siege_casualties(siege_id,stage,side,unit_name,quantity,lost)
    select siege_id_value,stage_value,'defender',c.name,(x->>'quantity')::integer,floor((x->>'quantity')::numeric*loss_pct/100)
    from jsonb_array_elements(campaign.defender_units) x
    left join fauxlore.military_unit_catalog c on c.id=coalesce((x->>'unit_id')::bigint,0);
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
