-- Автоматическое подтверждение приказов о передвижении сухопутных армий.
-- Безопасный приказ исполняется сразу; остальные остаются на решении администратора.
begin;

create or replace function fauxlore.military_order_auto_approvable(target_state integer, route_ids integer[])
returns boolean
language sql
stable
security definer
set search_path to ''
as $fn$
select target_state is not null
  and route_ids is not null
  and cardinality(route_ids) between 2 and 100
  and not exists(
    select 1 from fauxlore.military_wars w
    where w.active and (w.attacker_id=target_state or w.defender_id=target_state)
  )
  and not exists(
    select 1
    from unnest(route_ids) r(province_id)
    join fauxlore.provinces p on p.id=r.province_id
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories occupier on occupier.layer='states'
      and lower(occupier.name)=lower(p.occupation)
    where (ov.category_id is not null and ov.category_id<>target_state)
       or (occupier.id is not null and occupier.id<>target_state)
  )
  and not exists(
    select 1
    from fauxlore.military_orders o
    join fauxlore.military_formations f on f.id=o.formation_id
    where o.status='pending'
      and f.active
      and f.domain='land'
      and f.state_id is distinct from target_state
      and o.route && route_ids
      and o.issued_turn=(select turn from fauxlore.game_calendar limit 1)
  )
  and not exists(
    select 1
    from fauxlore.military_formations f
    where f.active
      and f.domain='land'
      and f.state_id is distinct from target_state
      and f.province_id=any(route_ids)
  )
  and not exists(
    select 1
    from fauxlore.garrison_sites g
    where g.fort_level>0
      and g.state_id is distinct from target_state
      and g.province_id=any(route_ids)
  )
$fn$;

revoke all on function fauxlore.military_order_auto_approvable(integer,integer[]) from public,anon,authenticated;

do $migration$
declare
  def text;
  old_text text;
  new_text text;
begin
  def:=pg_get_functiondef('fauxlore.military_order_api(text,bigint,jsonb)'::regprocedure);
  if position('military_order_auto_approvable' in def)=0 then
    old_text:=$old$  if action in ('approve','reject','cancel') then$old$;
    new_text:=$new$  if action<>'preview' then perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_order_api_submit',0)); end if;
  if action in ('approve','reject','cancel') then$new$;
    if position(old_text in def)=0 then raise exception 'military order approve marker not found'; end if;
    def:=replace(def,old_text,new_text);

    old_text:=$old$  if action='preview' then return jsonb_build_object('cost',cost,'limit',limit_value,'destination_id',destination_id,'route',route_ids); end if;$old$;
    new_text:=$new$  if action='preview' then return jsonb_build_object('cost',cost,'limit',limit_value,'destination_id',destination_id,'route',route_ids,
    'auto_approve',formation_row.domain='land' and fauxlore.military_order_auto_approvable(formation_row.state_id,route_ids)); end if;$new$;
    if position(old_text in def)=0 then raise exception 'military order preview marker not found'; end if;
    def:=replace(def,old_text,new_text);

    old_text:=$old$    values(formation_key,formation_row.state_id,route_ids,destination_x,destination_y,cost,actor.id) returning * into order_row;
  insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer)$old$;
    new_text:=$new$    values(formation_key,formation_row.state_id,route_ids,destination_x,destination_y,cost,actor.id) returning * into order_row;
  if formation_row.domain='land' and fauxlore.military_order_auto_approvable(formation_row.state_id,route_ids) then
    update fauxlore.military_formations set province_id=destination_id,position_x=destination_x,position_y=destination_y where id=formation_key;
    update fauxlore.military_orders set status='approved',reviewed_by=actor.id,reviewed_at=now() where id=order_row.id;
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer)
      select s.account_id,'military_order','Приказ о передвижении','Приказ подтверждён автоматически: формирование перемещено.',
        route_ids,'military'
      from fauxlore.account_states s where s.state_id=formation_row.state_id;
    return jsonb_build_object('id',order_row.id,'status','approved','auto_approved',true,'cost',cost,'limit',limit_value);
  end if;
  insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer)$new$;
    if position(old_text in def)=0 then raise exception 'military order auto-approval marker not found'; end if;
    def:=replace(def,old_text,new_text);

    old_text:=$old$  return jsonb_build_object('id',order_row.id,'status','pending','cost',cost,'limit',limit_value);$old$;
    new_text:=$new$  return jsonb_build_object('id',order_row.id,'status','pending','auto_approved',false,'cost',cost,'limit',limit_value);$new$;
    if position(old_text in def)=0 then raise exception 'military order pending return marker not found'; end if;
    def:=replace(def,old_text,new_text);
    execute def;
  end if;
end $migration$;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-17','2026.12.17.2','Автоподтверждение приказов армии',
  'Приказ о передвижении сухопутной армии теперь подтверждается автоматически и исполняется сразу, если государство не участвует в активной войне, а маршрут проходит только по своим или нейтральным провинциям без чужих армий, чужих приказов о передвижении и чужих фортов или крепостей. Если есть любое из этих препятствий, приказ ожидает решения администратора. Флотилии пока подтверждаются вручную.',
  'mechanics'
where not exists(select 1 from fauxlore.changelog_entries where title='Автоподтверждение приказов армии');

notify pgrst,'reload schema';

commit;
