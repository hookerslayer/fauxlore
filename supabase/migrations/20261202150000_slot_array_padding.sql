-- Ячейки ресурсов передаются массивом фиксированной длины 3 с null для пустых слотов.
create or replace function public.fauxlore_resource_slots()
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_object_agg(t.province_id::text,t.slots),'{}'::jsonb)
  from (
    select s.province_id,jsonb_build_array(
      max(s.name) filter (where s.slot=1),
      max(s.name) filter (where s.slot=2),
      max(s.name) filter (where s.slot=3)
    ) slots
    from (
      select s.province_id,s.slot,c.name
      from fauxlore.province_resources_slot s
      join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    ) s
    group by s.province_id
  ) t
$fn$;
revoke all on function public.fauxlore_resource_slots() from public;
grant execute on function public.fauxlore_resource_slots() to fauxlore_rpc, fauxlore_postgrest;

do $migration$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.map_payload()'::regprocedure);
  if position('jsonb_build_array(' in fn)>0 and position('max(c.name) filter (where s.slot=1)' in fn)>0 then
    raise notice 'map_payload already padded';
  else
    fn:=replace(fn,$m$jsonb_agg(c.name order by s.slot)$m$,$m$jsonb_build_array(
        max(c.name) filter (where s.slot=1),
        max(c.name) filter (where s.slot=2),
        max(c.name) filter (where s.slot=3)
      )$m$);
    execute fn;
  end if;
end $migration$;
notify pgrst,'reload schema';
