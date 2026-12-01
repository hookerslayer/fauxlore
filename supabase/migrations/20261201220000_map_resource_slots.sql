-- Этап 2.2j: три ячейки ресурсов в снимке карты.
do $migration$
declare fn text; old_expr text; new_expr text;
begin
  fn:=pg_get_functiondef('fauxlore.map_payload()'::regprocedure);
  if position('resource_slots' in fn)>0 then raise notice 'already present'; return; end if;
  old_expr:=$m$jsonb_set(jsonb_set(result,'{provinces}',provinces),'{categories}',categories) - 'economy_config'$m$;
  new_expr:=$m$(jsonb_set(jsonb_set(result,'{provinces}',provinces),'{categories}',categories) || jsonb_build_object('resource_slots',coalesce((
    select jsonb_object_agg(s.province_id::text,s.slots)
    from (
      select s.province_id,jsonb_agg(c.name order by s.slot) slots
      from fauxlore.province_resources_slot s
      join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
      group by s.province_id
    ) s
  ),'{}'::jsonb))) - 'economy_config'$m$;
  if position(old_expr in fn)=0 then raise exception 'map_payload return changed'; end if;
  execute replace(fn,old_expr,new_expr);
end $migration$;
notify pgrst,'reload schema';
