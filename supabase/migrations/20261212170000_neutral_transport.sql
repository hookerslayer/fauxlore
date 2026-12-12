-- 2026.12.12: перевозка нейтральных армий.
-- Нейтральные армия и флотилия должны быть оба без государства; погрузка
-- разрешена в нейтральном порту с нейтральной территории, высадка — на
-- нейтральный берег.

CREATE OR REPLACE FUNCTION public.military_transport_api(action text, army_key bigint, fleet_key bigint, target_province integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor fauxlore.accounts; army fauxlore.military_formations; fleet fauxlore.military_formations;
  land_row fauxlore.provinces; sea_row fauxlore.provinces; target_row fauxlore.provinces;
  required_capacity bigint; available_capacity bigint; adjacent boolean; owner_key integer; occupier_key integer;
begin
  actor:=fauxlore.current_account();
  if action not in ('embark','disembark') then raise sqlstate '22023' using message='Неизвестное действие перевозки'; end if;
  perform 1 from fauxlore.military_formations where id in (army_key,fleet_key) order by id for update;
  select * into army from fauxlore.military_formations where id=army_key and active and domain='land' for update;
  select * into fleet from fauxlore.military_formations where id=fleet_key and active and domain='naval' for update;
  if not found or army.id is null or fleet.id is null then raise sqlstate '22023' using message='Армия или флотилия не найдены'; end if;
  if (army.state_id is null)<>(fleet.state_id is null) or (army.state_id is not null and army.state_id<>fleet.state_id) then
    raise sqlstate '42501' using message='Армия и флотилия должны быть оба нейтральными или принадлежать одному государству';
  end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states where account_id=actor.id and state_id=army.state_id) then
    raise sqlstate '42501' using message='Нет доступа к этим формированиям';
  end if;
  if exists(select 1 from fauxlore.military_battles b where b.status='pending' and b.participants @>
    jsonb_build_array(jsonb_build_object('formation_id',army.id))) or
     exists(select 1 from fauxlore.military_battles b where b.status='pending' and b.participants @>
    jsonb_build_array(jsonb_build_object('formation_id',fleet.id))) then
    raise sqlstate '55000' using message='Нельзя менять перевозку во время незавершённого сражения';
  end if;
  if exists(select 1 from fauxlore.colonization_missions where status='active' and fleet_id=fleet.id) then
    raise sqlstate '55000' using message='Флотилия занята колонизационной миссией';
  end if;
  if exists(select 1 from fauxlore.military_movement_orders where formation_id in (army.id,fleet.id)) then
    raise sqlstate '55000' using message='Сначала завершите или отмените приказы движения армии и флота';
  end if;
  select * into sea_row from fauxlore.provinces where id=fleet.province_id and kind='sea';
  if not found then raise sqlstate '22023' using message='Флотилия должна находиться в морской провинции'; end if;
  if action='embark' then
    if army.transported_by is not null then raise sqlstate '22023' using message='Армия уже погружена на флот'; end if;
    select * into land_row from fauxlore.provinces where id=army.province_id and kind='land';
    if not found then raise sqlstate '22023' using message='Армия должна находиться на суше'; end if;
    select exists(select 1 from fauxlore.map_adjacency a
      cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->sea_row.id::text,'[]'::jsonb)) n(value)
      where a.singleton and n.value::integer=land_row.id) into adjacent;
    if not adjacent then raise sqlstate '22023' using message='Погрузка доступна только в порту рядом с армией'; end if;
    if fleet.state_id is null then
      if not exists(select 1 from fauxlore.map_markers m where m.province_id=sea_row.id and m.type='port' and m.state_id is null) then
        raise sqlstate '22023' using message='Для нейтральной флотилии нужен нейтральный порт';
      end if;
    elsif not fauxlore.military_port_accessible(fleet.state_id,sea_row.id) then
      raise sqlstate '22023' using message='Погрузка доступна только в порту рядом с армией';
    end if;
    select pv.category_id into owner_key from fauxlore.province_values pv where pv.province_id=land_row.id and pv.layer='states';
    select c.id into occupier_key from fauxlore.map_categories c where c.layer='states' and lower(c.name)=lower(land_row.occupation);
    if army.state_id is null then
      if exists(select 1 from fauxlore.province_values pv where pv.province_id=land_row.id and pv.layer='states') or land_row.occupation is not null then
        raise sqlstate '42501' using message='Нейтральная армия грузится только с нейтральной территории';
      end if;
    elsif coalesce(occupier_key,owner_key)<>army.state_id or fauxlore.effective_province_control(land_row.id,army.state_id)<100 then
      raise sqlstate '42501' using message='Армия должна находиться в полностью контролируемой дружественной провинции';
    end if;
    select coalesce(sum(fu.quantity::bigint*u.recruit_cost),0) into required_capacity
      from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=army.id and u.domain in ('land','siege');
    select coalesce(sum(fu.quantity::bigint*u.capacity),0)*100 into available_capacity
      from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=fleet.id and u.domain='naval';
    select coalesce(sum(passenger.quantity::bigint*unit.recruit_cost),0) into available_capacity
      from fauxlore.military_formations onboard
      join fauxlore.military_formation_units passenger on passenger.formation_id=onboard.id
      join fauxlore.military_unit_catalog unit on unit.id=passenger.unit_id
      where onboard.transported_by=fleet.id and unit.domain in ('land','siege');
    -- The catalog's ship capacity is measured in hundreds of recruit points.
    if required_capacity+available_capacity>(select coalesce(sum(fu.quantity::bigint*u.capacity),0)*100
      from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      where fu.formation_id=fleet.id and u.domain='naval') then
      raise sqlstate '22023' using message='Вместимости кораблей не хватает для этой армии';
    end if;
    update fauxlore.military_formations set transported_by=fleet.id,province_id=fleet.province_id,
      position_x=fleet.position_x,position_y=fleet.position_y where id=army.id;
    delete from fauxlore.military_movement_orders where formation_id=army.id;
    return jsonb_build_object('ok',true,'action',action,'army_id',army.id,'fleet_id',fleet.id,'capacity_used',required_capacity);
  end if;
  if army.transported_by is distinct from fleet.id then raise sqlstate '22023' using message='Эта армия не находится на выбранной флотилии'; end if;
  select * into target_row from fauxlore.provinces where id=target_province and kind='land';
  if not found then raise sqlstate '22023' using message='Выберите сухопутную провинцию для высадки'; end if;
  select exists(select 1 from fauxlore.map_adjacency a
    cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->sea_row.id::text,'[]'::jsonb)) n(value)
    where a.singleton and n.value::integer=target_row.id) into adjacent;
  if not adjacent then raise sqlstate '22023' using message='Высадка возможна только на берегу рядом с флотилией'; end if;
  select pv.category_id into owner_key from fauxlore.province_values pv where pv.province_id=target_row.id and pv.layer='states';
  select c.id into occupier_key from fauxlore.map_categories c where c.layer='states' and lower(c.name)=lower(target_row.occupation);
  if army.state_id is null then
    if exists(select 1 from fauxlore.province_values pv where pv.province_id=target_row.id and pv.layer='states') or target_row.occupation is not null then
      raise sqlstate '42501' using message='Нейтральная армия высаживается только на нейтральный берег';
    end if;
  elsif coalesce(occupier_key,owner_key)<>army.state_id or fauxlore.effective_province_control(target_row.id,army.state_id)<100 then
    raise sqlstate '42501' using message='Высадка возможна только в полностью контролируемой дружественной провинции';
  end if;
  update fauxlore.military_formations set transported_by=null,province_id=target_row.id,
    position_x=(target_row.center->>0)::double precision,position_y=(target_row.center->>1)::double precision where id=army.id;
  return jsonb_build_object('ok',true,'action',action,'army_id',army.id,'fleet_id',fleet.id,'province_id',target_row.id);
end
$function$;

notify pgrst,'reload schema';
