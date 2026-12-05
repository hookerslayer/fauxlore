begin;
create or replace function fauxlore.neutral_fortress_snapshot(province_key integer)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select jsonb_build_object(
    'province_id',m.province_id,'fort_level',coalesce(g.fort_level,0),
    'capacity',fauxlore.garrison_capacity(m.province_id),
    'units',coalesce((select jsonb_agg(jsonb_build_object('unit_id',u.unit_id,'name',c.name,'quantity',u.quantity) order by c.name)
      from fauxlore.garrison_units u join fauxlore.military_unit_catalog c on c.id=u.unit_id
      where u.province_id=m.province_id),'[]'::jsonb),
    'available_units',coalesce((select jsonb_agg(jsonb_build_object('unit_id',c.id,'name',c.name,'category',c.category,'domain',c.domain) order by c.name)
      from fauxlore.military_unit_catalog c where c.active and c.hireable),'[]'::jsonb))
  from fauxlore.map_markers m
  left join fauxlore.garrison_sites g on g.province_id=m.province_id
  where m.province_id=province_key and m.type='fortress' and m.state_id is null
  limit 1
$fn$;

create or replace function fauxlore.neutral_fortress_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; province_key integer; site fauxlore.garrison_sites; level_value integer;
  total_quantity integer; unit_row jsonb; unit_id_value bigint; quantity_value integer;
begin
  if path !~ '^admin/provinces/[0-9]+/neutral-fortress$' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  province_key:=split_part(path,'/',3)::integer;
  if not exists(select 1 from fauxlore.map_markers where province_id=province_key and type='fortress' and state_id is null) then
    raise sqlstate 'P0002' using message='Нейтральная крепость не найдена'; end if;
  if method='GET' then return fauxlore.neutral_fortress_snapshot(province_key); end if;
  if method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  select * into site from fauxlore.garrison_sites where province_id=province_key for update;
  level_value:=coalesce((body->>'fort_level')::integer,coalesce(site.fort_level,0));
  if level_value<0 or level_value>4 then raise sqlstate '22023' using message='Недопустимый уровень крепости'; end if;
  if site.province_id is null then
    insert into fauxlore.garrison_sites(province_id,state_id,fort_level) values(province_key,null,level_value);
  else
    update fauxlore.garrison_sites set state_id=null,fort_level=level_value where province_id=province_key;
  end if;
  delete from fauxlore.garrison_units where province_id=province_key;
  for unit_row in select value from jsonb_array_elements(coalesce(body->'units','[]'::jsonb)) loop
    unit_id_value:=coalesce((unit_row->>'unit_id')::bigint,0);
    quantity_value:=coalesce((unit_row->>'quantity')::integer,0);
    if quantity_value<0 then raise sqlstate '22023' using message='Количество не может быть отрицательным'; end if;
    if quantity_value=0 then continue; end if;
    if not exists(select 1 from fauxlore.military_unit_catalog where id=unit_id_value and active and hireable) then
      raise sqlstate '22023' using message='Неизвестный юнит'; end if;
    insert into fauxlore.garrison_units(province_id,unit_id,quantity) values(province_key,unit_id_value,quantity_value);
  end loop;
  select coalesce(sum(quantity),0) into total_quantity from fauxlore.garrison_units where province_id=province_key;
  if total_quantity>fauxlore.garrison_capacity(province_key) then
    raise exception 'Гарнизон превышает лимит: % / %',total_quantity,fauxlore.garrison_capacity(province_key); end if;
  return fauxlore.neutral_fortress_snapshot(province_key);
end $fn$;
notify pgrst,'reload schema';
commit;
