-- Read-only API сражений и единой истории потерь; перевод активных проверок
-- заморозки на общий серверный helper вместо старого judge-поля participants.
begin;

create or replace function public.military_battle_report_api(
  action text,battle_key bigint default null,payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  b fauxlore.military_battles;
  target_state integer;
  v_payload jsonb:=coalesce(payload,'{}'::jsonb);
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Требуется вход'; end if;
  if action='report' then
    if battle_key is null then raise sqlstate '22023' using message='Не указан бой'; end if;
    select * into b from fauxlore.military_battles where id=battle_key;
    if not found then raise sqlstate 'P0002' using message='Сражение не найдено'; end if;
    if actor.role<>'admin' and not exists(
      select 1 from fauxlore.account_states ast
      where ast.account_id=actor.id and ast.state_id in (b.attacker_state_id,b.defender_state_id)
    ) then raise sqlstate '42501' using message='Нет доступа к сражению'; end if;
    return jsonb_build_object(
      'id',b.id,'province_id',b.province_id,
      'province_name',(select p.name from fauxlore.provinces p where p.id=b.province_id),
      'domain',b.domain,'status',b.status,'year',b.year,'turn',b.turn,
      'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
      'attacker_state_id',b.attacker_state_id,'defender_state_id',b.defender_state_id,
      'attacker_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.attacker_state_id),
      'defender_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.defender_state_id),
      'winner_state_id',b.winner_state_id,
      'winner_state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.winner_state_id),
      'winner_side',case when b.winner_state_id=b.attacker_state_id then 'attacker'
        when b.winner_state_id=b.defender_state_id then 'defender' else null end,
      'terrain',jsonb_build_object(
        'assault_penalty',b.terrain_assault_penalty,
        'landform',b.terrain_snapshot->>'landform','relief',b.terrain_snapshot->>'relief',
        'weather',b.terrain_snapshot->>'weather'),
      'participants',coalesce((
        select jsonb_agg(jsonb_build_object(
          'formation_id',p.formation_id,'formation_name',p.formation_name,
          'state_id',p.state_id,'state_name',p.state_name,'side',p.side,'passenger',p.passenger,
          'domain',p.domain,'commander_id',p.commander_id,'commander_name',p.commander_name,
          'initial_units',p.initial_units,'final_units',p.final_units,
          'current_units',coalesce((
            select jsonb_agg(jsonb_build_object(
              'unit_id',fu.unit_id,'name',u.name,'quantity',fu.quantity,
              'archetype',coalesce(cp.archetype,u.category)
            ) order by fu.unit_id)
            from fauxlore.military_formation_units fu
            join fauxlore.military_unit_catalog u on u.id=fu.unit_id
            left join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
            where fu.formation_id=p.formation_id and fu.quantity>0
          ),'[]'::jsonb),
          'initial_crew',p.initial_crew,'final_crew',p.final_crew,
          'initial_combat_models',p.initial_combat_models,'losses',p.losses,
          'commander_fate',p.commander_fate,'commander_death_chance',p.commander_death_chance,
          'commander_death_roll',p.commander_death_roll
        ) order by case p.side when 'attacker' then 0 else 1 end,p.passenger,p.formation_id)
        from fauxlore.military_battle_participants p
        where p.battle_id=b.id
      ),'[]'::jsonb),
      'rounds',coalesce((
        select jsonb_agg((to_jsonb(r)-'battle_id'-'id') order by r.round_no)
        from fauxlore.military_battle_rounds r where r.battle_id=b.id
      ),'[]'::jsonb)
    );
  elsif action='list' then
    target_state:=nullif(v_payload->>'state_id','')::integer;
    if target_state is null then
      select ast.state_id into target_state from fauxlore.account_states ast
        where ast.account_id=actor.id order by ast.state_id limit 1;
    end if;
    if target_state is null then raise sqlstate '22023' using message='Не выбрано государство'; end if;
    if actor.role<>'admin' and not exists(
      select 1 from fauxlore.account_states ast where ast.account_id=actor.id and ast.state_id=target_state
    ) then raise sqlstate '42501' using message='Нет доступа к государству'; end if;
    return jsonb_build_object('state_id',target_state,'battles',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',q.id,'province_id',q.province_id,'province_name',q.province_name,
        'domain',q.domain,'status',q.status,'year',q.year,'turn',q.turn,
        'resolved_year',q.resolved_year,'resolved_turn',q.resolved_turn,
        'opponent_state_id',q.opponent_state_id,'opponent_name',q.opponent_name,
        'own_side',case when q.attacker_state_id=target_state then 'attacker' else 'defender' end,
        'outcome',case when q.status='resolved' then
          case when q.winner_state_id=target_state then 'victory' else 'defeat' end
          else q.status end,
        'people_lost',q.people_lost,'commander_dead',q.commander_dead
      ) order by q.year desc,q.turn desc,q.id desc)
      from (
        select mb.*,pr.name province_name,
          case when mb.attacker_state_id=target_state then mb.defender_state_id else mb.attacker_state_id end opponent_state_id,
          (select c.name from fauxlore.map_categories c
            where c.layer='states' and c.id=case when mb.attacker_state_id=target_state
              then mb.defender_state_id else mb.attacker_state_id end) opponent_name,
          coalesce((select sum((bp.losses->>'people_lost')::bigint)
            from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state),0) people_lost,
          exists(select 1 from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state and bp.commander_fate='dead') commander_dead
        from fauxlore.military_battles mb join fauxlore.provinces pr on pr.id=mb.province_id
        where mb.attacker_state_id=target_state or mb.defender_state_id=target_state
        order by mb.year desc,mb.turn desc,mb.id desc limit 100
      ) q
    ),'[]'::jsonb));
  end if;
  raise sqlstate '22023' using message='Неизвестное действие сражений';
end $$;
revoke all on function public.military_battle_report_api(text,bigint,jsonb) from public,anon;
grant execute on function public.military_battle_report_api(text,bigint,jsonb) to authenticated;

create or replace function public.military_loss_history_api(
  action text,formation_key bigint default null,payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor fauxlore.accounts; f fauxlore.military_formations; cal fauxlore.game_calendar; v_rows jsonb;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Требуется вход'; end if;
  if action<>'history' then raise sqlstate '22023' using message='Неизвестное действие истории потерь'; end if;
  select * into f from fauxlore.military_formations where id=formation_key;
  if not found then raise sqlstate '22023' using message='Формирование не найдено'; end if;
  if actor.role<>'admin' and not exists(
    select 1 from fauxlore.account_states ast where ast.account_id=actor.id and ast.state_id=f.state_id
  ) then raise sqlstate '42501' using message='Нет доступа к формированию'; end if;
  select year,turn into cal.year,cal.turn from fauxlore.game_calendar where singleton;
  select coalesce(jsonb_agg(x.row_data order by x.sort_year desc,x.sort_turn desc,x.happened_at desc,
    x.sort_id desc,x.source_order desc),'[]'::jsonb) into v_rows
  from (
    select e.year sort_year,e.turn sort_turn,e.created_at happened_at,e.id sort_id,0 source_order,
      to_jsonb(e)||jsonb_build_object('source','exhaustion') row_data
    from fauxlore.military_exhaustion_events e where e.formation_id=f.id
    union all
    select coalesce(b.resolved_year,b.year),coalesce(b.resolved_turn,b.turn),
      coalesce(b.resolved_at,b.created_at),b.id,1,
      jsonb_build_object(
        'source','battle','kind','battle','battle_id',b.id,
        'formation_id',p.formation_id,'formation_name',p.formation_name,'domain',p.domain,
        'year',coalesce(b.resolved_year,b.year),'turn',coalesce(b.resolved_turn,b.turn),
        'province_id',b.province_id,'province_name',pr.name,'cause','Бой за '||pr.name,
        'total_loss',coalesce((p.losses->>'people_lost')::integer,0),
        'people_lost',coalesce((p.losses->>'people_lost')::integer,0),
        'eligible_lost',greatest(0,coalesce((p.losses->>'people_lost')::integer,0)-
          coalesce((p.losses->>'sailors_lost')::integer,0)),
        'sailors_lost',coalesce((p.losses->>'sailors_lost')::integer,0),
        'ships_lost',coalesce((p.losses->>'hulls_lost')::integer,0),
        'unit_losses',coalesce((
          select jsonb_agg(jsonb_build_object(
            'unit_id',u->>'unit_id','name',u->>'name','archetype',u->>'archetype',
            'domain',u->>'domain','quantity',(u->>'lost')::integer,'lost',(u->>'lost')::integer
          ) order by (u->>'unit_id')::bigint)
          from jsonb_array_elements(coalesce(p.losses->'unit_losses','[]'::jsonb)) u
          where u->>'domain'='land'
        ),'[]'::jsonb),
        'hull_losses',coalesce((
          select jsonb_agg(jsonb_build_object(
            'name',u->>'name','quantity',(u->>'lost')::integer,'lost',(u->>'lost')::integer
          ) order by (u->>'unit_id')::bigint)
          from jsonb_array_elements(coalesce(p.losses->'unit_losses','[]'::jsonb)) u
          where u->>'domain'='naval'
        ),'[]'::jsonb),
        'loss_percent',null,'occurred_at',coalesce(b.resolved_at,b.created_at)
      ) row_data
    from fauxlore.military_battle_participants p
    join fauxlore.military_battles b on b.id=p.battle_id
    join fauxlore.provinces pr on pr.id=b.province_id
    where p.formation_id=f.id and b.status='resolved'
      and coalesce((p.losses->>'people_lost')::integer,0)>0
  ) x;
  return jsonb_build_object('formation_id',f.id,'formation_name',f.name,'domain',f.domain,
    'year',cal.year,'turn',cal.turn,'rows',v_rows);
end $$;
revoke all on function public.military_loss_history_api(text,bigint,jsonb) from public,anon;
grant execute on function public.military_loss_history_api(text,bigint,jsonb) to authenticated;

do $patch$
declare fn text; old_text text; new_text text;
begin
  fn:=pg_get_functiondef('fauxlore.raid_preview(integer,bigint)'::regprocedure);
  old_text:=$old$if exists(select 1 from fauxlore.military_battles b where b.status='pending'
      and b.participants @> jsonb_build_array(jsonb_build_object('formation_id',target_formation))) then
    raise sqlstate '55000' using message='Армия ожидает решения судьи по сражению';
  end if;$old$;
  new_text:=$new$if fauxlore.military_formation_in_pending_battle(target_formation) then
    raise sqlstate '55000' using message='Формирование участвует в ожидающем сражении';
  end if;$new$;
  if position(old_text in fn)=0 then raise exception 'raid_preview battle guard marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('public.military_transport_api(text,bigint,bigint,integer)'::regprocedure);
  old_text:=$old$if exists(select 1 from fauxlore.military_battles b where b.status='pending' and b.participants @>
    jsonb_build_array(jsonb_build_object('formation_id',army.id))) or
     exists(select 1 from fauxlore.military_battles b where b.status='pending' and b.participants @>
    jsonb_build_array(jsonb_build_object('formation_id',fleet.id))) then
    raise sqlstate '55000' using message='Нельзя менять перевозку во время незавершённого сражения';
  end if;$old$;
  new_text:=$new$if fauxlore.military_formation_in_pending_battle(army.id) or
     fauxlore.military_formation_in_pending_battle(fleet.id) then
    raise sqlstate '55000' using message='Нельзя менять перевозку во время незавершённого сражения';
  end if;$new$;
  if position(old_text in fn)=0 then raise exception 'military_transport_api battle guard marker not found'; end if;
  execute replace(fn,old_text,new_text);
end $patch$;

notify pgrst,'reload schema';
commit;
