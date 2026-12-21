-- Автоматический расчёт сражений, отступление, гибель командиров и списание
-- людских потерь в население тем же путём, что и истощение.
begin;

create or replace function fauxlore.military_battle_destroy_formation(p_formation_id bigint)
returns void language plpgsql security definer set search_path='' as $$
declare f fauxlore.military_formations; passenger fauxlore.military_formations;
begin
  select * into f from fauxlore.military_formations where id=p_formation_id for update;
  if not found then return; end if;
  if f.domain='naval' then
    for passenger in select * from fauxlore.military_formations
      where transported_by=f.id and active order by id for update
    loop
      delete from fauxlore.military_formation_units where formation_id=passenger.id;
      update fauxlore.military_formations
        set active=false,transported_by=null,leader_id=null,
            crew_current=case when domain='naval' then 0 else crew_current end
        where id=passenger.id;
    end loop;
  end if;
  delete from fauxlore.military_formation_units where formation_id=p_formation_id;
  update fauxlore.military_formations
    set active=false,transported_by=null,leader_id=null,
        crew_current=case when domain='naval' then 0 else crew_current end
    where id=p_formation_id;
end $$;
revoke all on function fauxlore.military_battle_destroy_formation(bigint) from public,anon,authenticated;

create or replace function fauxlore.military_battle_land_retreat(
  p_battle_id bigint,p_loser_state integer
) returns integer language plpgsql stable security definer set search_path='' as $$
declare b fauxlore.military_battles; v_dest integer; v_pref integer;
begin
  select * into b from fauxlore.military_battles where id=p_battle_id;
  if not found or b.domain<>'land' then return null; end if;
  v_pref:=case when b.attacker_state_id=p_loser_state then b.attacker_origin_province_id else null end;
  with adjacent as (
    select (n.value)::integer pid
    from fauxlore.map_adjacency a
    cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->b.province_id::text,'[]'::jsonb)) n(value)
    where a.singleton
  ), candidates as (
    select p.id,p.center,
      coalesce(
        (select c.id from fauxlore.map_categories c
          where c.layer='states' and p.occupation is not null and lower(c.name)=lower(p.occupation) limit 1),
        (select pv.category_id from fauxlore.province_values pv
          where pv.province_id=p.id and pv.layer='states' limit 1)
      ) controller
    from adjacent a join fauxlore.provinces p on p.id=a.pid
    where p.kind='land'
  )
  select c.id into v_dest
  from candidates c
  where (c.controller is null or c.controller=p_loser_state)
    and not exists(
      select 1 from fauxlore.military_formations f
      where f.active and f.domain='land' and f.province_id=c.id and f.state_id is not null
        and fauxlore.military_states_at_war(p_loser_state,f.state_id)
    )
    and not exists(
      select 1 from fauxlore.military_battles mb
      where mb.province_id=c.id and mb.domain='land' and mb.id<>p_battle_id
        and mb.status in ('pending','needs_admin')
    )
  order by case when c.id=v_pref then 0 when c.controller=p_loser_state then 1 else 2 end,c.id
  limit 1;
  return v_dest;
end $$;
revoke all on function fauxlore.military_battle_land_retreat(bigint,integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_naval_retreat(
  p_battle_id bigint,p_loser_state integer
) returns table(province_id integer,x double precision,y double precision)
language plpgsql stable security definer set search_path='' as $$
declare b fauxlore.military_battles; rec record;
begin
  select * into b from fauxlore.military_battles where id=p_battle_id;
  if not found or b.domain<>'naval' then return; end if;
  for rec in
    with candidates as (
      select b.province_id sea_id
      union
      select (n.value)::integer
      from fauxlore.map_adjacency a
      cross join lateral jsonb_array_elements_text(coalesce(a.neighbors->b.province_id::text,'[]'::jsonb)) n(value)
      where a.singleton
    ), ports as (
      select c.sea_id,p.marker_id,p.x,p.y
      from candidates c
      join fauxlore.provinces sp on sp.id=c.sea_id and sp.kind='sea'
      cross join lateral fauxlore.military_accessible_port(p_loser_state,c.sea_id) p
    )
    select p.sea_id,p.x,p.y
    from ports p
    where not exists(
      select 1 from fauxlore.military_formations f
      where f.active and f.domain='naval' and f.province_id=p.sea_id and f.state_id is not null
        and fauxlore.military_states_at_war(p_loser_state,f.state_id)
    )
      and not exists(
        select 1 from fauxlore.military_battles mb
        where mb.province_id=p.sea_id and mb.domain='naval' and mb.id<>p_battle_id
          and mb.status in ('pending','needs_admin')
      )
    order by case when p.sea_id=b.province_id then 0 else 1 end,p.x,p.y,p.marker_id
    limit 1
  loop
    province_id:=rec.sea_id; x:=rec.x; y:=rec.y; return next; return;
  end loop;
end $$;
revoke all on function fauxlore.military_battle_naval_retreat(bigint,integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_finalize_losses(p_battle_id bigint)
returns void language plpgsql security definer set search_path='' as $$
declare
  rec record; v_final_units jsonb; v_unit_losses jsonb;
  v_land_people integer; v_sailors integer; v_hulls integer; v_combat_loss integer; v_people integer;
begin
  for rec in
    select p.formation_id,p.domain,p.initial_units,p.initial_crew,p.passenger,
           f.crew_current
    from fauxlore.military_battle_participants p
    left join fauxlore.military_formations f on f.id=p.formation_id
    where p.battle_id=p_battle_id
  loop
    select coalesce(jsonb_agg(jsonb_build_object(
      'unit_id',fu.unit_id,'name',u.name,'quantity',fu.quantity,
      'archetype',coalesce(cp.archetype,u.category)
    ) order by fu.unit_id),'[]'::jsonb)
    into v_final_units
    from fauxlore.military_formation_units fu
    join fauxlore.military_unit_catalog u on u.id=fu.unit_id
    left join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
    where fu.formation_id=rec.formation_id and fu.quantity>0;

    select coalesce(jsonb_agg(jsonb_build_object(
      'unit_id',u.id,'name',u.name,'archetype',coalesce(cp.archetype,u.category),
      'domain',u.domain,
      'lost',(e->>'quantity')::integer-coalesce(fu.quantity,0),
      'is_combat',coalesce(cp.power,0)>0
    ) order by u.id)
      filter (where (e->>'quantity')::integer-coalesce(fu.quantity,0)>0),'[]'::jsonb)
    into v_unit_losses
    from jsonb_array_elements(coalesce(rec.initial_units,'[]'::jsonb)) e
    join fauxlore.military_unit_catalog u on u.id=(e->>'unit_id')::bigint
    left join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
    left join fauxlore.military_formation_units fu
      on fu.formation_id=rec.formation_id and fu.unit_id=u.id;

    select coalesce(sum((x->>'lost')::integer),0) into v_land_people
      from jsonb_array_elements(v_unit_losses) x where x->>'domain'='land';
    select coalesce(sum((x->>'lost')::integer),0) into v_combat_loss
      from jsonb_array_elements(v_unit_losses) x where (x->>'is_combat')::boolean;
    select coalesce(sum((x->>'lost')::integer),0) into v_hulls
      from jsonb_array_elements(v_unit_losses) x where x->>'domain'='naval';
    v_sailors:=case when rec.domain='naval'
      then greatest(0,coalesce(rec.initial_crew,0)-coalesce(rec.crew_current,0)) else 0 end;
    v_people:=case when rec.domain='naval' then v_sailors else v_land_people end;
    update fauxlore.military_battle_participants
      set final_units=v_final_units,final_crew=rec.crew_current,
          losses=jsonb_build_object(
            'people_lost',v_people,'sailors_lost',v_sailors,'hulls_lost',v_hulls,
            'combat_models_lost',v_combat_loss,'unit_losses',v_unit_losses)
      where battle_id=p_battle_id and formation_id=rec.formation_id;
  end loop;
end $$;
revoke all on function fauxlore.military_battle_finalize_losses(bigint) from public,anon,authenticated;

create or replace function fauxlore.military_battle_resolve_one(p_battle_id bigint)
returns integer language plpgsql security definer set search_path='' as $$
declare
  b fauxlore.military_battles; prm fauxlore.military_battle_parameters;
  v_prev text; v_round integer; v_max integer; v_rounds_done integer:=0;
  v_landform text; v_relief text; v_weather_mult numeric; v_open_sea boolean; v_assault numeric;
  v_morale_a numeric:=100; v_morale_b numeric:=100;
  v_eff_a numeric; v_eff_b numeric; v_die_a smallint; v_die_b smallint;
  v_luck_a numeric; v_luck_b numeric; v_share_a numeric; v_share_b numeric;
  v_raw_a numeric; v_raw_b numeric; v_loss_a integer; v_loss_b integer;
  v_total_a integer; v_total_b integer; v_hold_a integer; v_hold_b integer;
  v_winner_side text; v_loser_side text; v_winner_state integer; v_loser_state integer;
  v_rem integer; v_tf bigint; v_tu bigint; v_side text; v_loss_side integer;
  v_details jsonb; v_ma_before numeric; v_mb_before numeric;
  v_round_count integer:=0; v_dest integer; v_rx double precision; v_ry double precision;
  v_current_crew integer; v_f_active boolean; v_chance numeric; v_roll numeric; v_died boolean;
  v_year_now integer; v_turn_now integer; v_province_name text;
  rec record;
begin
  select * into b from fauxlore.military_battles where id=p_battle_id for update;
  if not found or b.status<>'pending' then return 0; end if;
  if b.attacker_state_id is null or b.defender_state_id is null then return 0; end if;
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_battle',0));
  select * into prm from fauxlore.military_battle_parameters where singleton;
  v_max:=prm.max_rounds;
  select year,turn into v_year_now,v_turn_now from fauxlore.game_calendar where singleton;
  select p.name,p.landform,p.relief into v_province_name,v_landform,v_relief
    from fauxlore.provinces p where p.id=b.province_id;
  v_assault:=case when b.domain='land' then fauxlore.military_battle_assault_penalty(b.province_id) else 0 end;
  v_weather_mult:=case when b.domain='naval'
    then fauxlore.military_battle_weather_multiplier(b.province_id,b.year,b.turn) else 1 end;
  v_open_sea:=case when b.domain='naval' then fauxlore.military_open_sea(b.province_id) else false end;

  if to_regclass('pg_temp.mb_forms') is null then
    create temp table pg_temp.mb_forms(
      formation_id bigint primary key,side text,state_id integer,domain text,
      formation_name text,commander_id bigint,commander_name text,passenger boolean,
      readiness numeric,commander_bonus numeric,maneuver_mult numeric
    ) on commit drop;
  end if;
  if to_regclass('pg_temp.mb_unit') is null then
    create temp table pg_temp.mb_unit(
      formation_id bigint,unit_id bigint,side text,unit_name text,archetype text,qty integer,
      power numeric,loss_weight numeric,anti_cavalry_bonus numeric,round_power numeric,
      primary key(formation_id,unit_id)
    ) on commit drop;
  end if;
  if to_regclass('pg_temp.mb_threat') is null then
    create temp table pg_temp.mb_threat(
      side text,archetype text,weight numeric,share numeric
    ) on commit drop;
  end if;
  if to_regclass('pg_temp.mb_target') is null then
    create temp table pg_temp.mb_target(
      formation_id bigint,unit_id bigint,side text,qty integer,weight numeric,
      exact numeric,loss integer
    ) on commit drop;
  end if;
  truncate pg_temp.mb_forms,pg_temp.mb_unit,pg_temp.mb_threat,pg_temp.mb_target;

  -- Пассажиры флотилий не сражаются, но их судьба входит в отчёт и потери.
  for rec in
    select a.id,fp.side
    from fauxlore.military_battle_participants fp
    join fauxlore.military_formations fleet on fleet.id=fp.formation_id
      and fleet.domain='naval' and fleet.active
    join fauxlore.military_formations a on a.transported_by=fleet.id and a.active
    where fp.battle_id=b.id and not fp.passenger
    order by a.id
  loop
    perform fauxlore.military_battle_add_participant(b.id,rec.id,rec.side,true);
  end loop;

  update fauxlore.military_battle_participants p
    set formation_name=f.name,
        state_name=coalesce(sc.name,p.state_name),
        commander_id=case when f.active then f.leader_id else p.commander_id end,
        initial_units=coalesce((
          select jsonb_agg(jsonb_build_object(
            'unit_id',fu.unit_id,'name',u.name,'quantity',fu.quantity,
            'archetype',coalesce(cp.archetype,u.category)
          ) order by fu.unit_id)
          from fauxlore.military_formation_units fu
          join fauxlore.military_unit_catalog u on u.id=fu.unit_id
          left join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
          where fu.formation_id=p.formation_id and fu.quantity>0
        ),'[]'::jsonb),
        initial_crew=f.crew_current
    from fauxlore.military_formations f
    left join fauxlore.map_categories sc on sc.layer='states' and sc.id=f.state_id
    where f.id=p.formation_id and p.battle_id=b.id;
  update fauxlore.military_battle_participants p set commander_name=l.name
    from fauxlore.military_leaders l
    where l.id=p.commander_id and p.battle_id=b.id;
  update fauxlore.military_battle_participants p set initial_combat_models=coalesce((
    select sum((e->>'quantity')::integer)
    from jsonb_array_elements(p.initial_units) e
    join fauxlore.military_unit_combat_profiles cp on cp.unit_id=(e->>'unit_id')::bigint
    where cp.power>0
  ),0) where p.battle_id=b.id;

  insert into pg_temp.mb_forms
    (formation_id,side,state_id,domain,formation_name,commander_id,commander_name,passenger,readiness,commander_bonus,maneuver_mult)
  select p.formation_id,p.side,p.state_id,p.domain,p.formation_name,p.commander_id,p.commander_name,
    p.passenger,1,1,1
  from fauxlore.military_battle_participants p where p.battle_id=b.id;
  update pg_temp.mb_forms mf set
    commander_bonus=1+0.05*(
      coalesce((l.skills->>(case when mf.domain='land' then 'Огонь' else 'Залп' end))::numeric,0)+
      coalesce((l.skills->>'Натиск')::numeric,0)),
    maneuver_mult=greatest(0.82,1-0.03*least(6,greatest(0,coalesce(
      (l.skills->>(case when mf.domain='land' then 'Маневренность' else 'Навигация' end))::numeric,0))))
  from fauxlore.military_leaders l
  where l.id=mf.commander_id and l.status='active' and l.domain=mf.domain;
  update pg_temp.mb_forms mf set readiness=
    case when mf.domain<>'naval' then 1::numeric else coalesce((
      select least(1,greatest(0,coalesce(f.crew_current,0)::numeric/
        nullif(sum(fu.quantity::bigint*u.recruit_cost),0)))
      from fauxlore.military_formations f
      join fauxlore.military_formation_units fu on fu.formation_id=f.id
      join fauxlore.military_unit_catalog u on u.id=fu.unit_id and u.domain='naval'
      where f.id=mf.formation_id
      group by f.crew_current
    ),0) end;

  insert into pg_temp.mb_unit
    (formation_id,unit_id,side,unit_name,archetype,qty,power,loss_weight,anti_cavalry_bonus,round_power)
  select mf.formation_id,fu.unit_id,mf.side,u.name,cp.archetype,fu.quantity,
    cp.power*mf.readiness*mf.commander_bonus*
      (case when mf.side='attacker' and mf.domain='land' then 1-v_assault else 1 end)*
      (case when mf.domain='land'
        then fauxlore.military_battle_local_terrain_multiplier(v_landform,v_relief,cp.archetype)
        else (1+case when not v_open_sea then cp.coastal_bonus else 0 end)*v_weather_mult end),
    cp.loss_weight,cp.anti_cavalry_bonus,0
  from pg_temp.mb_forms mf
  join fauxlore.military_formation_units fu on fu.formation_id=mf.formation_id and fu.quantity>0
  join fauxlore.military_unit_catalog u on u.id=fu.unit_id
  join fauxlore.military_unit_combat_profiles cp on cp.unit_id=u.id
  where not mf.passenger and cp.power>0;

  select coalesce(sum(u.qty),0)::integer,
         coalesce(sum(u.qty) filter(where u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)::integer
    into v_total_a,v_hold_a from pg_temp.mb_unit u where u.side='attacker';
  select coalesce(sum(u.qty),0)::integer,
         coalesce(sum(u.qty) filter(where u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)::integer
    into v_total_b,v_hold_b from pg_temp.mb_unit u where u.side='defender';
  if b.domain='naval' then v_hold_a:=v_total_a; v_hold_b:=v_total_b; end if;

  if v_hold_a=0 or v_hold_b=0 then
    if v_hold_a=0 and v_hold_b=0 then
      if v_total_a=0 and v_total_b=0 then
        update fauxlore.military_battles set status='cancelled',resolved_at=now(),
          resolved_year=v_year_now,resolved_turn=v_turn_now where id=b.id;
        perform set_config('fauxlore.battle_internal',v_prev,true);
        return 0;
      end if;
      select coalesce(sum(u.qty*u.power),0) into v_eff_a from pg_temp.mb_unit u where u.side='attacker';
      select coalesce(sum(u.qty*u.power),0) into v_eff_b from pg_temp.mb_unit u where u.side='defender';
      v_winner_side:=case when v_eff_a>v_eff_b then 'attacker'
        when v_eff_b>v_eff_a then 'defender' else 'defender' end;
    elsif v_hold_a=0 then v_winner_side:='defender';
    else v_winner_side:='attacker'; end if;
  else
    for v_round in 1..v_max loop
      v_rounds_done:=v_round;
      delete from pg_temp.mb_threat;
      insert into pg_temp.mb_threat(side,archetype,weight,share)
      select side,archetype,sum(qty*loss_weight),
        sum(qty*loss_weight)/nullif(sum(sum(qty*loss_weight)) over(partition by side),0)
      from pg_temp.mb_unit where qty>0 group by side,archetype;
      v_die_a:=fauxlore.military_battle_roll_d6(b.id,v_round,'attacker');
      v_die_b:=fauxlore.military_battle_roll_d6(b.id,v_round,'defender');
      v_luck_a:=fauxlore.military_battle_round_luck(v_die_a);
      v_luck_b:=fauxlore.military_battle_round_luck(v_die_b);
      update pg_temp.mb_unit set round_power=power*v_luck_a where side='attacker';
      update pg_temp.mb_unit set round_power=power*v_luck_b where side='defender';
      select coalesce(sum(u.qty*u.round_power*coalesce((
        select sum(th.share*(coalesce(mu.multiplier,1)+
          case when th.archetype='cavalry' then u.anti_cavalry_bonus else 0 end))
        from pg_temp.mb_threat th
        left join fauxlore.military_unit_matchups mu
          on mu.attacker_archetype=u.archetype and mu.defender_archetype=th.archetype
        where th.side='defender'
      ),0)),0) into v_eff_a
      from pg_temp.mb_unit u where u.side='attacker' and u.qty>0;
      select coalesce(sum(u.qty*u.round_power*coalesce((
        select sum(th.share*(coalesce(mu.multiplier,1)+
          case when th.archetype='cavalry' then u.anti_cavalry_bonus else 0 end))
        from pg_temp.mb_threat th
        left join fauxlore.military_unit_matchups mu
          on mu.attacker_archetype=u.archetype and mu.defender_archetype=th.archetype
        where th.side='attacker'
      ),0)),0) into v_eff_b
      from pg_temp.mb_unit u where u.side='defender' and u.qty>0;
      if coalesce(v_eff_a,0)+coalesce(v_eff_b,0)<=0 then
        v_winner_side:=case when v_total_a>=v_total_b then 'attacker' else 'defender' end;
        exit;
      end if;
      v_share_a:=v_eff_a/(v_eff_a+v_eff_b); v_share_b:=1-v_share_a;
      select prm.casualty_rate*v_share_b*coalesce(sum(u.qty*mf.maneuver_mult) filter(where u.side='attacker'),0),
             prm.casualty_rate*v_share_a*coalesce(sum(u.qty*mf.maneuver_mult) filter(where u.side='defender'),0)
        into v_raw_a,v_raw_b
      from pg_temp.mb_unit u join pg_temp.mb_forms mf on mf.formation_id=u.formation_id
      where u.qty>0;
      v_loss_a:=least(v_total_a,greatest(0,floor(v_raw_a+0.5)::integer));
      v_loss_b:=least(v_total_b,greatest(0,floor(v_raw_b+0.5)::integer));

      truncate pg_temp.mb_target;
      insert into pg_temp.mb_target(formation_id,unit_id,side,qty,weight,exact,loss)
      select u.formation_id,u.unit_id,u.side,u.qty,
        u.qty*u.loss_weight*mf.maneuver_mult*coalesce((
          select sum(a.qty*a.round_power*(coalesce(mu.multiplier,1)+
            case when u.archetype='cavalry' then a.anti_cavalry_bonus else 0 end))
          from pg_temp.mb_unit a
          left join fauxlore.military_unit_matchups mu
            on mu.attacker_archetype=a.archetype and mu.defender_archetype=u.archetype
          where a.side=case when u.side='attacker' then 'defender' else 'attacker' end and a.qty>0
        ),0),0,0
      from pg_temp.mb_unit u
      join pg_temp.mb_forms mf on mf.formation_id=u.formation_id
      where u.qty>0;

      foreach v_side in array array['attacker','defender']::text[] loop
        v_loss_side:=case when v_side='attacker' then v_loss_a else v_loss_b end;
        update pg_temp.mb_target t set exact=case when s.sumw>0 then v_loss_side*t.weight/s.sumw else 0 end,loss=0
        from (select coalesce(sum(weight),0) sumw from pg_temp.mb_target where side=v_side) s
        where t.side=v_side;
        update pg_temp.mb_target set loss=least(qty,floor(exact)::integer)
          where side=v_side and weight>0;
        v_rem:=v_loss_side-coalesce((select sum(loss) from pg_temp.mb_target where side=v_side),0);
        while v_rem>0 loop
          select t.formation_id,t.unit_id into v_tf,v_tu from pg_temp.mb_target t
            where t.side=v_side and t.loss<t.qty and t.weight>0
            order by t.exact-t.loss desc,t.unit_id,t.formation_id limit 1;
          if not found then exit; end if;
          update pg_temp.mb_target set loss=loss+1 where formation_id=v_tf and unit_id=v_tu;
          v_rem:=v_rem-1;
        end loop;
      end loop;

      select jsonb_build_object(
        'attacker',coalesce(jsonb_agg(jsonb_build_object(
          'formation_id',formation_id,'unit_id',unit_id,'lost',loss
        ) order by formation_id,unit_id) filter (where side='attacker' and loss>0),'[]'::jsonb),
        'defender',coalesce(jsonb_agg(jsonb_build_object(
          'formation_id',formation_id,'unit_id',unit_id,'lost',loss
        ) order by formation_id,unit_id) filter (where side='defender' and loss>0),'[]'::jsonb)
      ) into v_details from pg_temp.mb_target;

      delete from fauxlore.military_formation_units fu using pg_temp.mb_target t
        where t.loss>0 and fu.formation_id=t.formation_id and fu.unit_id=t.unit_id and fu.quantity=t.loss;
      update fauxlore.military_formation_units fu set quantity=fu.quantity-t.loss
        from pg_temp.mb_target t
        where t.loss>0 and fu.formation_id=t.formation_id and fu.unit_id=t.unit_id and fu.quantity>t.loss;
      update pg_temp.mb_unit u set qty=u.qty-t.loss
        from pg_temp.mb_target t
        where t.loss>0 and u.formation_id=t.formation_id and u.unit_id=t.unit_id;

      v_ma_before:=v_morale_a; v_mb_before:=v_morale_b;
      v_morale_a:=greatest(0,v_morale_a-prm.morale_damage*v_share_b);
      v_morale_b:=greatest(0,v_morale_b-prm.morale_damage*v_share_a);
      insert into fauxlore.military_battle_rounds(
        battle_id,round_no,attacker_die,defender_die,attacker_luck,defender_luck,
        attacker_power,defender_power,attacker_share,
        morale_attacker_before,morale_defender_before,morale_attacker_after,morale_defender_after,
        attacker_losses,defender_losses,details
      ) values(
        b.id,v_round,v_die_a,v_die_b,v_luck_a,v_luck_b,v_eff_a,v_eff_b,v_share_a,
        v_ma_before,v_mb_before,v_morale_a,v_morale_b,v_loss_a,v_loss_b,v_details
      );
      v_round_count:=v_round;

      select coalesce(sum(u.qty),0)::integer,
             coalesce(sum(u.qty) filter(where u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)::integer
        into v_total_a,v_hold_a from pg_temp.mb_unit u where u.side='attacker' and u.qty>0;
      select coalesce(sum(u.qty),0)::integer,
             coalesce(sum(u.qty) filter(where u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)::integer
        into v_total_b,v_hold_b from pg_temp.mb_unit u where u.side='defender' and u.qty>0;
      if b.domain='naval' then v_hold_a:=v_total_a; v_hold_b:=v_total_b; end if;
      if v_hold_a=0 or v_hold_b=0 or v_morale_a<=0 or v_morale_b<=0 then
        if (v_hold_a=0 or v_morale_a<=0) and (v_hold_b=0 or v_morale_b<=0) then
          v_winner_side:=case when v_eff_a>v_eff_b then 'attacker'
            when v_eff_b>v_eff_a then 'defender' else 'defender' end;
        elsif v_hold_a=0 or v_morale_a<=0 then v_winner_side:='defender';
        else v_winner_side:='attacker'; end if;
        exit;
      end if;
    end loop;
    if v_winner_side is null then
      if v_morale_a>v_morale_b then v_winner_side:='attacker';
      elsif v_morale_b>v_morale_a then v_winner_side:='defender';
      elsif v_eff_a>v_eff_b then v_winner_side:='attacker';
      elsif v_eff_b>v_eff_a then v_winner_side:='defender';
      else v_winner_side:='defender'; end if;
    end if;
  end if;

  v_winner_state:=case when v_winner_side='attacker' then b.attacker_state_id else b.defender_state_id end;
  v_loser_side:=case when v_winner_side='attacker' then 'defender' else 'attacker' end;
  v_loser_state:=case when v_loser_side='attacker' then b.attacker_state_id else b.defender_state_id end;

  if b.domain='land' then
    v_dest:=fauxlore.military_battle_land_retreat(b.id,v_loser_state);
    if v_dest is not null then
      for rec in
        select distinct p.formation_id
        from fauxlore.military_battle_participants p
        join fauxlore.military_formations f on f.id=p.formation_id
        where p.battle_id=b.id and p.side=v_loser_side and not p.passenger and f.active
          and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
      loop
        update fauxlore.military_formations f
          set province_id=v_dest,
              position_x=(select (p.center->>0)::double precision from fauxlore.provinces p where p.id=v_dest),
              position_y=(select (p.center->>1)::double precision from fauxlore.provinces p where p.id=v_dest)
          where f.id=rec.formation_id;
      end loop;
    else
      for rec in
        select distinct p.formation_id from fauxlore.military_battle_participants p
        join fauxlore.military_formations f on f.id=p.formation_id
        where p.battle_id=b.id and p.side=v_loser_side and not p.passenger and f.active
      loop
        perform fauxlore.military_battle_destroy_formation(rec.formation_id);
      end loop;
    end if;
  else
    select r.province_id,r.x,r.y into v_dest,v_rx,v_ry
      from fauxlore.military_battle_naval_retreat(b.id,v_loser_state) r limit 1;
    if v_dest is not null then
      for rec in
        select distinct p.formation_id from fauxlore.military_battle_participants p
        join fauxlore.military_formations f on f.id=p.formation_id
        where p.battle_id=b.id and p.side=v_loser_side and not p.passenger and f.active
          and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
      loop
        update fauxlore.military_formations set province_id=v_dest,position_x=v_rx,position_y=v_ry
          where id=rec.formation_id;
      end loop;
    else
      for rec in
        select distinct p.formation_id from fauxlore.military_battle_participants p
        join fauxlore.military_formations f on f.id=p.formation_id
        where p.battle_id=b.id and p.side=v_loser_side and not p.passenger and f.active
      loop
        perform fauxlore.military_battle_destroy_formation(rec.formation_id);
      end loop;
    end if;
  end if;

  -- Пустые формирования (включая потопленные флотилии с пассажирами) уходят из игры.
  for rec in
    select distinct p.formation_id from fauxlore.military_battle_participants p
    join fauxlore.military_formations f on f.id=p.formation_id
    where p.battle_id=b.id and not p.passenger and f.active
      and not exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
  loop
    perform fauxlore.military_battle_destroy_formation(rec.formation_id);
  end loop;

  perform fauxlore.military_battle_finalize_losses(b.id);

  for rec in
    select p.*,coalesce(f.active,false) f_active
    from fauxlore.military_battle_participants p
    left join fauxlore.military_formations f on f.id=p.formation_id
    where p.battle_id=b.id and p.commander_id is not null
    order by p.formation_id
  loop
    if exists(select 1 from fauxlore.military_leaders l where l.id=rec.commander_id and l.status='active')
       and v_round_count>0
       and not (rec.passenger and rec.f_active) then
      if not rec.f_active then v_chance:=prm.death_chance_destroyed;
      else
        v_chance:=case when rec.side=v_winner_side then prm.death_chance_win else prm.death_chance_lose end;
        if coalesce(rec.initial_combat_models,0)>0
           and coalesce((rec.losses->>'combat_models_lost')::numeric,0)>=rec.initial_combat_models*prm.heavy_loss_threshold then
          v_chance:=v_chance+prm.death_chance_heavy_penalty;
        end if;
      end if;
      v_chance:=least(1,greatest(0,v_chance));
      v_roll:=fauxlore.military_battle_seeded_fraction(
        'fauxlore:battle:death:'||b.id::text||':'||rec.commander_id::text||':'||rec.formation_id::text);
      v_died:=v_roll<v_chance;
      update fauxlore.military_battle_participants
        set commander_death_chance=v_chance,commander_death_roll=v_roll,
            commander_fate=case when v_died then 'dead' else 'survived' end
        where battle_id=b.id and formation_id=rec.formation_id;
      if v_died then
        update fauxlore.military_leaders set status='dead' where id=rec.commander_id and status='active';
        update fauxlore.military_formations set leader_id=null
          where id=rec.formation_id and leader_id=rec.commander_id;
      end if;
    end if;
  end loop;

  update fauxlore.military_battles
    set status='resolved',winner_state_id=v_winner_state,resolved_at=now(),
        resolved_year=v_year_now,resolved_turn=v_turn_now
    where id=b.id;

  for rec in
    select p.state_id,p.side,coalesce(sum((p.losses->>'people_lost')::bigint),0) people_lost
    from fauxlore.military_battle_participants p
    where p.battle_id=b.id group by p.state_id,p.side
  loop
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer,target_battle_id)
    select distinct ast.account_id,'military_battle',
      case when rec.state_id=v_winner_state then 'Победа в бою за '||v_province_name
           else 'Поражение в бою за '||v_province_name end,
      'Бой завершён. Прямые потери государства: '||rec.people_lost||' чел.',
      array[b.province_id],'military',b.id
    from fauxlore.account_states ast
    where ast.layer='states' and ast.state_id=rec.state_id;
  end loop;

  perform set_config('fauxlore.battle_internal',v_prev,true);
  return 1;
end $$;
revoke all on function fauxlore.military_battle_resolve_one(bigint) from public,anon,authenticated;

create or replace function fauxlore.resolve_military_encounters(year_value integer,turn_value integer)
returns integer language plpgsql security definer set search_path='' as $$
declare
  v_prev text; rec record; v_count integer:=0; v_total bigint; v_cal_year integer; v_cal_turn integer;
begin
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_battle',0));
  select year,turn into v_cal_year,v_cal_turn from fauxlore.game_calendar where singleton;

  -- Догоняющая сверка: столкновение могло возникнуть после объявления войны
  -- или ручной перестановки без нового приказа.
  for rec in
    select f.province_id,f.domain from fauxlore.military_formations f
    where f.active and f.state_id is not null
    group by f.province_id,f.domain having count(distinct f.state_id)>=2
    order by f.domain,f.province_id
  loop
    perform fauxlore.military_battle_sync_contacts(rec.province_id,rec.domain,null,null);
  end loop;

  for rec in
    select b.id from fauxlore.military_battles b
    where b.status='pending' order by b.id for update
  loop
    v_count:=v_count+fauxlore.military_battle_resolve_one(rec.id);
  end loop;

  for rec in
    select p.state_id,sum((p.losses->>'people_lost')::bigint) total
    from fauxlore.military_battles b
    join fauxlore.military_battle_participants p on p.battle_id=b.id
    where b.status='resolved' and not b.population_loss_applied
    group by p.state_id
  loop
    v_total:=coalesce(rec.total,0);
    if v_total>0 and exists(select 1 from fauxlore.state_profiles sp where sp.state_id=rec.state_id) then
      perform fauxlore.apply_state_population_loss(rec.state_id,v_total,'Сражение',null);
    end if;
  end loop;
  update fauxlore.military_battles
    set population_loss_applied=true,
        resolved_year=coalesce(resolved_year,v_cal_year),
        resolved_turn=coalesce(resolved_turn,v_cal_turn)
    where status='resolved' and not population_loss_applied;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  return v_count;
end $$;
revoke all on function fauxlore.resolve_military_encounters(integer,integer) from public,anon,authenticated;

notify pgrst,'reload schema';
commit;
