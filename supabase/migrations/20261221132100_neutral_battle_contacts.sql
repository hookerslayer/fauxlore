-- Нейтральные полевые формирования враждебны армиям государств по умолчанию
-- и участвуют в автоматических встречах. Гарнизоны и осады не меняются.
begin;

create or replace function fauxlore.military_battle_contact_formations(
  p_province_id integer,p_domain text
) returns table (formation_id bigint,state_id integer)
language sql stable security definer set search_path='' as $fn$
  select f.id,f.state_id
  from fauxlore.military_formations f
  where f.active and f.province_id=p_province_id and f.domain=p_domain
    and (p_domain<>'land' or f.transported_by is null)
    and exists(
      select 1
      from fauxlore.military_formation_units fu
      join fauxlore.military_unit_catalog u on u.id=fu.unit_id
      join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
      where fu.formation_id=f.id and fu.quantity>0 and cp.power>0
        and ((p_domain='naval' and cp.archetype='warship') or
             (p_domain='land' and cp.archetype in (
               'melee_infantry','missile_infantry','cavalry','field_artillery')))
    )
$fn$;
revoke all on function fauxlore.military_battle_contact_formations(integer,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_sync_contacts(
  p_province_id integer,p_domain text,p_actor_state_id integer default null,p_previous_province_id integer default null
) returns bigint language plpgsql security definer set search_path='' as $fn$
declare
  b fauxlore.military_battles;
  v_states integer[];
  v_neutral boolean:=false;
  v_state_side integer;
  v_att integer; v_def integer; v_controller integer;
  v_side text; v_battle_id bigint;
  v_conflict boolean:=false; v_status text; v_prev integer; v_province_name text;
  rec record;
begin
  if p_province_id is null or p_domain not in ('land','naval') then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_battle',0));
  select array_agg(distinct cf.state_id order by cf.state_id) filter (where cf.state_id is not null),
         coalesce(bool_or(cf.state_id is null),false)
    into v_states,v_neutral
    from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf;
  if v_states is null then v_states:=array[]::integer[]; end if;
  select * into b from fauxlore.military_battles
    where province_id=p_province_id and domain=p_domain and status in ('pending','needs_admin')
    order by id desc limit 1 for update;
  if found then
    if b.attacker_state_id is null or b.defender_state_id is null then
      v_state_side:=coalesce(b.attacker_state_id,b.defender_state_id);
      v_conflict:=exists(select 1 from unnest(v_states) s where s<>v_state_side);
    else
      v_conflict:=v_neutral or exists(
        select 1 from unnest(v_states) s
        where s not in (b.attacker_state_id,b.defender_state_id)
          and (fauxlore.military_states_at_war(s,b.attacker_state_id) or
               fauxlore.military_states_at_war(s,b.defender_state_id))
      );
    end if;
    v_status:=case when v_conflict then 'needs_admin' else 'pending' end;
    if b.status<>v_status then update fauxlore.military_battles set status=v_status where id=b.id; end if;
    for rec in
      select cf.formation_id,cf.state_id from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
    loop
      v_side:=null;
      if rec.state_id is null then
        if b.attacker_state_id is null then v_side:='attacker';
        elsif b.defender_state_id is null then v_side:='defender';
        end if;
      elsif rec.state_id=b.attacker_state_id then v_side:='attacker';
      elsif rec.state_id=b.defender_state_id then v_side:='defender';
      end if;
      if v_side is not null then
        perform fauxlore.military_battle_add_participant(b.id,rec.formation_id,v_side,false);
      end if;
    end loop;
    return b.id;
  end if;

  if not v_neutral and cardinality(v_states)<2 then return null; end if;
  if v_neutral and cardinality(v_states)<1 then return null; end if;
  v_controller:=fauxlore.military_battle_effective_controller(p_province_id);
  v_att:=null; v_def:=null;
  if v_neutral then
    if p_actor_state_id is not null and p_actor_state_id<>0 and p_actor_state_id=any(v_states) then
      v_state_side:=p_actor_state_id;
    elsif v_controller is not null and v_controller=any(v_states) then
      v_state_side:=v_controller;
    else
      select min(s) into v_state_side from unnest(v_states) s;
    end if;
    if p_actor_state_id=0 then
      v_att:=null; v_def:=v_state_side;
    elsif p_actor_state_id is not null and p_actor_state_id=v_state_side then
      v_att:=v_state_side; v_def:=null;
    elsif v_controller is not null and v_controller=v_state_side then
      v_att:=null; v_def:=v_state_side;
    else
      v_att:=v_state_side; v_def:=null;
    end if;
    v_conflict:=cardinality(v_states)>1;
  else
    if p_actor_state_id is not null and p_actor_state_id=any(v_states)
       and exists(select 1 from unnest(v_states) s where fauxlore.military_states_at_war(p_actor_state_id,s)) then
      v_att:=p_actor_state_id;
    elsif v_controller is not null and v_controller=any(v_states)
          and exists(select 1 from unnest(v_states) s where fauxlore.military_states_at_war(v_controller,s)) then
      v_att:=v_controller;
    else
      select s into v_att from unnest(v_states) s
        where exists(select 1 from unnest(v_states) t where fauxlore.military_states_at_war(s,t))
        order by s limit 1;
    end if;
    if v_att is null then return null; end if;
    select s into v_def from unnest(v_states) s
      where fauxlore.military_states_at_war(v_att,s)
      order by case when s=v_controller then 0 else 1 end,s limit 1;
    v_conflict:=exists(
      select 1 from unnest(v_states) s
      where s not in (v_att,v_def)
        and (fauxlore.military_states_at_war(s,v_att) or fauxlore.military_states_at_war(s,v_def))
    );
  end if;
  v_status:=case when v_conflict then 'needs_admin' else 'pending' end;
  v_prev:=case
    when p_actor_state_id=0 and v_att is null then p_previous_province_id
    when p_actor_state_id is not null and p_actor_state_id<>0 and v_att=p_actor_state_id
      then p_previous_province_id
    else null end;
  insert into fauxlore.military_battles(
    province_id,domain,year,turn,status,attacker_state_id,defender_state_id,
    attacker_origin_province_id,terrain_assault_penalty,terrain_snapshot,origin
  )
  select p_province_id,p_domain,c.year,c.turn,v_status,v_att,v_def,
    v_prev,case when p_domain='land' then fauxlore.military_battle_assault_penalty(p_province_id) else 0 end,
    jsonb_build_object('landform',p.landform,'relief',p.relief,
      'weather',(select w.weather from fauxlore.province_weather w where w.province_id=p_province_id and w.year=c.year and w.turn=c.turn)),
    case when p_actor_state_id is not null then 'contact_move' else 'contact_sync' end
  from fauxlore.game_calendar c join fauxlore.provinces p on p.id=p_province_id
  where c.singleton
  returning id into v_battle_id;
  for rec in
    select cf.formation_id,cf.state_id from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
  loop
    v_side:=null;
    if rec.state_id is null then
      if v_att is null then v_side:='attacker';
      elsif v_def is null then v_side:='defender';
      end if;
    elsif rec.state_id=v_att then v_side:='attacker';
    elsif rec.state_id=v_def then v_side:='defender';
    end if;
    if v_side is not null then
      perform fauxlore.military_battle_add_participant(v_battle_id,rec.formation_id,v_side,false);
    end if;
  end loop;
  select p.name into v_province_name from fauxlore.provinces p where p.id=p_province_id;
  if v_status='pending' then
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer,target_battle_id)
    select distinct ast.account_id,'military_battle','Бой за '||v_province_name||' ожидает расчёта',
      'Бой за '||v_province_name||' ожидает автоматического расчёта в конце хода.',
      array[p_province_id],'military',v_battle_id
    from fauxlore.account_states ast
    where ast.layer='states' and ast.state_id in (v_att,v_def);
  end if;
  return v_battle_id;
end $fn$;
revoke all on function fauxlore.military_battle_sync_contacts(integer,text,integer,integer) from public,anon,authenticated;

do $patch$
declare fn text; old_text text; new_text text;
begin
  fn:=pg_get_functiondef('fauxlore.military_battle_add_participant(bigint,bigint,text,boolean)'::regprocedure);
  old_text:=$old$coalesce(v_state_name,'—')$old$;
  new_text:=$new$coalesce(v_state_name,case when f.state_id is null then 'Нейтральные силы' else '—' end)$new$;
  if position(old_text in fn)=0 then raise exception 'add_participant neutral label marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.military_battle_contact_trigger()'::regprocedure);
  old_text:='NEW.province_id,NEW.domain,NEW.state_id';
  new_text:='NEW.province_id,NEW.domain,coalesce(NEW.state_id,0)';
  if position(old_text in fn)=0 then raise exception 'contact trigger actor marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.military_accessible_port(integer,integer)'::regprocedure);
  old_text:=$old$marker.state_id=state_value or coalesce(occupier.id,owner_state.id)=state_value$old$;
  new_text:=$new$marker.state_id is not distinct from state_value or coalesce(occupier.id,owner_state.id) is not distinct from state_value$new$;
  if position(old_text in fn)=0 then raise exception 'accessible port neutral marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$case when marker.state_id=state_value then 0 else 1 end$old$;
  new_text:=$new$case when marker.state_id is not distinct from state_value then 0 else 1 end$new$;
  if position(old_text in fn)=0 then raise exception 'accessible port order marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.military_battle_land_retreat(bigint,integer)'::regprocedure);
  old_text:=$old$b.attacker_state_id=p_loser_state$old$;
  new_text:=$new$b.attacker_state_id is not distinct from p_loser_state$new$;
  if position(old_text in fn)=0 then raise exception 'land retreat origin marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$where f.active and f.domain='land' and f.province_id=c.id and f.state_id is not null
        and fauxlore.military_states_at_war(p_loser_state,f.state_id)$old$;
  new_text:=$new$where f.active and f.domain='land' and f.province_id=c.id
        and (case when p_loser_state is null then f.state_id is not null
                  else f.state_id is null or fauxlore.military_states_at_war(p_loser_state,f.state_id) end)$new$;
  if position(old_text in fn)=0 then raise exception 'land retreat hostile marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.military_battle_naval_retreat(bigint,integer)'::regprocedure);
  old_text:=$old$where f.active and f.domain='naval' and f.province_id=p.sea_id and f.state_id is not null
        and fauxlore.military_states_at_war(p_loser_state,f.state_id)$old$;
  new_text:=$new$where f.active and f.domain='naval' and f.province_id=p.sea_id
        and (case when p_loser_state is null then f.state_id is not null
                  else f.state_id is null or fauxlore.military_states_at_war(p_loser_state,f.state_id) end)$new$;
  if position(old_text in fn)=0 then raise exception 'naval retreat hostile marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.military_battle_resolve_one(bigint)'::regprocedure);
  old_text:=$old$if b.attacker_state_id is null or b.defender_state_id is null then return 0; end if;$old$;
  new_text:=$new$if b.attacker_state_id is null and b.defender_state_id is null then return 0; end if;$new$;
  if position(old_text in fn)=0 then raise exception 'resolver neutral guard marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.resolve_military_encounters(integer,integer)'::regprocedure);
  old_text:=$old$where f.active and f.state_id is not null
    group by f.province_id,f.domain having count(distinct f.state_id)>=2$old$;
  new_text:=$new$where f.active
    group by f.province_id,f.domain
    having count(distinct f.state_id)>=2
       or (count(*) filter(where f.state_id is null)>0 and count(distinct f.state_id)>=1)$new$;
  if position(old_text in fn)=0 then raise exception 'encounter catchup neutral marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('public.military_battle_report_api(text,bigint,jsonb)'::regprocedure);
  old_text:=$old$'attacker_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.attacker_state_id),$old$;
  new_text:=$new$'attacker_state_name',(case when b.attacker_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.attacker_state_id) end),$new$;
  if position(old_text in fn)=0 then raise exception 'report attacker name marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$'defender_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.defender_state_id),$old$;
  new_text:=$new$'defender_state_name',(case when b.defender_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.defender_state_id) end),$new$;
  if position(old_text in fn)=0 then raise exception 'report defender name marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$'winner_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.winner_state_id),$old$;
  new_text:=$new$'winner_state_name',(case when b.winner_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.winner_state_id) end),$new$;
  if position(old_text in fn)=0 then raise exception 'report winner name marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$'winner_side',case when b.winner_state_id=b.attacker_state_id then 'attacker'
        when b.winner_state_id=b.defender_state_id then 'defender' else null end,$old$;
  new_text:=$new$'winner_side',case when b.status='resolved' then case when b.winner_state_id is not distinct from b.attacker_state_id then 'attacker'
        when b.winner_state_id is not distinct from b.defender_state_id then 'defender' else null end else null end,$new$;
  if position(old_text in fn)=0 then raise exception 'report winner side marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$(select c.name from fauxlore.map_categories c
            where c.layer='states' and c.id=case when mb.attacker_state_id=target_state
              then mb.defender_state_id else mb.attacker_state_id end) opponent_name,$old$;
  new_text:=$new$coalesce((select c.name from fauxlore.map_categories c
            where c.layer='states' and c.id=case when mb.attacker_state_id=target_state
              then mb.defender_state_id else mb.attacker_state_id end),'Нейтральные силы') opponent_name,$new$;
  if position(old_text in fn)=0 then raise exception 'report opponent name marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('public.military_battle_map_api()'::regprocedure);
  old_text:=$old$'attacker_state_id',b.attacker_state_id,'attacker_state_name',att.name,'attacker_color',att.color,$old$;
  new_text:=$new$'attacker_state_id',b.attacker_state_id,'attacker_state_name',case when b.attacker_state_id is null then 'Нейтральные силы' else att.name end,'attacker_color',att.color,$new$;
  if position(old_text in fn)=0 then raise exception 'map attacker name marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$'defender_state_id',b.defender_state_id,'defender_state_name',def.name,'defender_color',def.color,$old$;
  new_text:=$new$'defender_state_id',b.defender_state_id,'defender_state_name',case when b.defender_state_id is null then 'Нейтральные силы' else def.name end,'defender_color',def.color,$new$;
  if position(old_text in fn)=0 then raise exception 'map defender name marker not found'; end if;
  fn:=replace(fn,old_text,new_text);
  old_text:=$old$    'winner_side',case when b.winner_state_id=b.attacker_state_id then 'attacker'
      when b.winner_state_id=b.defender_state_id then 'defender' else null end,$old$;
  new_text:=$new$    'winner_side',case when b.status='resolved' then case when b.winner_state_id is not distinct from b.attacker_state_id then 'attacker'
      when b.winner_state_id is not distinct from b.defender_state_id then 'defender' else null end else null end,$new$;
  if position(old_text in fn)=0 then raise exception 'map winner side marker not found'; end if;
  execute replace(fn,old_text,new_text);
end $patch$;

notify pgrst,'reload schema';
commit;
