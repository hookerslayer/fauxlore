-- Карта слотов для сервисной роли проекций (public-обёртка).
create or replace function public.fauxlore_resource_slots()
returns jsonb language sql stable security definer set search_path='' as $fn$
  select coalesce(jsonb_object_agg(s.province_id::text,s.slots),'{}'::jsonb)
  from (
    select s.province_id,jsonb_agg(c.name order by s.slot) slots
    from fauxlore.province_resources_slot s
    join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
    group by s.province_id
  ) s
$fn$;
revoke all on function public.fauxlore_resource_slots() from public;
grant execute on function public.fauxlore_resource_slots() to fauxlore_postgrest;
notify pgrst,'reload schema';
