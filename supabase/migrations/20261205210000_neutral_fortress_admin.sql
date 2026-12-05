begin;
create or replace function fauxlore.neutral_fortress_snapshot(province_key integer)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select jsonb_build_object(
    'province_id',g.province_id,'fort_level',g.fort_level,'capacity',fauxlore.garrison_capacity(g.province_id),
    'units',coalesce((select jsonb_agg(jsonb_build_object('unit_id',u.unit_id,'name',c.name,'quantity',u.quantity) order by c.name)
      from fauxlore.garrison_units u join fauxlore.military_unit_catalog c on c.id=u.unit_id
      where u.province_id=g.province_id),'[]'::jsonb),
    'available_units',coalesce((select jsonb_agg(jsonb_build_object('unit_id',c.id,'name',c.name,'category',c.category,'domain',c.domain) order by c.name)
      from fauxlore.military_unit_catalog c where c.active and c.hireable),'[]'::jsonb))
  from fauxlore.garrison_sites g where g.province_id=province_key and g.state_id is null
$fn$;
revoke all on function fauxlore.neutral_fortress_snapshot(integer) from public,anon,authenticated;

create or replace function fauxlore.neutral_fortress_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; province_key integer; site fauxlore.garrison_sites; level_value integer;
  total_quantity integer; unit_row jsonb; unit_id_value bigint; quantity_value integer;
begin
  if path !~ '^admin/provinces/[0-9]+/neutral-fortress$' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  province_key:=split_part(path,'/',3)::integer;
  select * into site from fauxlore.garrison_sites where province_id=province_key and state_id is null for update;
  if not found then raise sqlstate 'P0002' using message='Нейтральная крепость не найдена'; end if;
  if method='GET' then return fauxlore.neutral_fortress_snapshot(province_key); end if;
  if method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  level_value:=coalesce((body->>'fort_level')::integer,site.fort_level);
  if level_value<0 or level_value>4 then raise sqlstate '22023' using message='Недопустимый уровень крепости'; end if;
  update fauxlore.garrison_sites set fort_level=level_value where province_id=province_key;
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
revoke all on function fauxlore.neutral_fortress_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.neutral_fortress_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^admin/provinces/[0-9]+/neutral-fortress$' then return fauxlore.neutral_fortress_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
