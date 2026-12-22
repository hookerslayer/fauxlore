-- Администратор может досрочно запустить штатный расчёт ожидающего сражения
-- и задать каждой стороне дополнительный коэффициент перевеса 0,1..2.
-- Коэффициент умножает боевой вклад всех частей стороны в едином расчёте
-- military_battle_resolve_one; значение по умолчанию 1 означает отсутствие влияния.
begin;

alter table fauxlore.military_battles
  add column if not exists attacker_power_coefficient numeric(6,3) not null default 1,
  add column if not exists defender_power_coefficient numeric(6,3) not null default 1;
alter table fauxlore.military_battles drop constraint if exists military_battles_attacker_power_coefficient_check;
alter table fauxlore.military_battles add constraint military_battles_attacker_power_coefficient_check
  check (attacker_power_coefficient between 0.1 and 2);
alter table fauxlore.military_battles drop constraint if exists military_battles_defender_power_coefficient_check;
alter table fauxlore.military_battles add constraint military_battles_defender_power_coefficient_check
  check (defender_power_coefficient between 0.1 and 2);

create or replace function fauxlore.military_battle_parse_coefficient(p_value jsonb)
returns numeric language plpgsql immutable set search_path='' as $$
declare v numeric;
begin
  if p_value is null or jsonb_typeof(p_value)='null' then return 1; end if;
  if jsonb_typeof(p_value) not in ('string','number') then
    raise sqlstate '22023' using message='Коэффициент перевеса должен быть числом от 0,1 до 2';
  end if;
  if btrim(p_value #>> '{}')='' then return 1; end if;
  begin
    v:=btrim(p_value #>> '{}')::numeric;
  exception when others then
    raise sqlstate '22023' using message='Коэффициент перевеса должен быть числом от 0,1 до 2';
  end;
  if v is null or v<0.1 or v>2 then
    raise sqlstate '22023' using message='Коэффициент перевеса должен быть от 0,1 до 2';
  end if;
  return round(v,3);
end $$;
revoke all on function fauxlore.military_battle_parse_coefficient(jsonb) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION fauxlore.military_battle_resolve_one(p_battle_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  b fauxlore.military_battles; prm fauxlore.military_battle_parameters;
  v_prev text; v_round integer; v_max integer; v_rounds_done integer:=0;
  v_landform text; v_relief text; v_weather_mult numeric; v_open_sea boolean; v_assault numeric;
  v_coeff_a numeric:=1; v_coeff_b numeric:=1;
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
  if b.attacker_state_id is null and b.defender_state_id is null then return 0; end if;
  -- Доп. коэффициент перевеса стороны (0,1..2); не задан — 1, без влияния.
  v_coeff_a:=coalesce(b.attacker_power_coefficient,1);
  v_coeff_b:=coalesce(b.defender_power_coefficient,1);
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
      (case when mf.side='attacker' then v_coeff_a else v_coeff_b end)*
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
        resolved_year=v_year_now,resolved_turn=v_turn_now,retreat_province_id=v_dest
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
end $function$;

CREATE OR REPLACE FUNCTION public.military_battle_report_api(action text, battle_key bigint DEFAULT NULL::bigint, payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      'attacker_power_coefficient',b.attacker_power_coefficient,
      'defender_power_coefficient',b.defender_power_coefficient,
      'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
      'retreat_province_id',b.retreat_province_id,
      'retreat_province_name',(select rp.name from fauxlore.provinces rp where rp.id=b.retreat_province_id),
      'attacker_state_id',b.attacker_state_id,'defender_state_id',b.defender_state_id,
      'attacker_state_name',(case when b.attacker_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.attacker_state_id) end),
      'defender_state_name',(case when b.defender_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.defender_state_id) end),
      'winner_state_id',b.winner_state_id,
      'winner_state_name',(case when b.winner_state_id is null then 'Нейтральные силы' else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.winner_state_id) end),
      'winner_side',case when b.status='resolved' then case when b.winner_state_id is not distinct from b.attacker_state_id then 'attacker'
        when b.winner_state_id is not distinct from b.defender_state_id then 'defender' else null end else null end,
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
          coalesce((select c.name from fauxlore.map_categories c
            where c.layer='states' and c.id=case when mb.attacker_state_id=target_state
              then mb.defender_state_id else mb.attacker_state_id end),'Нейтральные силы') opponent_name,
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
end $function$;

create or replace function public.military_battle_admin_api(
  action text, battle_key bigint default null, payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  b fauxlore.military_battles;
  v_payload jsonb:=coalesce(payload,'{}'::jsonb);
  v_att numeric; v_def numeric;
  v_prev text; v_count integer;
  rec record;
begin
  actor:=fauxlore.current_account();
  if actor.id is null or actor.role is distinct from 'admin' then
    raise sqlstate '42501' using message='Нужна роль администратора';
  end if;
  if action is null or action not in ('set_coefficients','resolve') then
    raise sqlstate '22023' using message='Неизвестное действие администратора сражений';
  end if;
  if jsonb_typeof(v_payload)<>'object' then
    raise sqlstate '22023' using message='Некорректные параметры действия';
  end if;
  if battle_key is null then raise sqlstate '22023' using message='Не указан бой'; end if;
  -- Тот же порядок блокировок, что у закрытия хода: календарь, затем военный advisory-lock.
  perform 1 from fauxlore.game_calendar where singleton for update;
  perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_battle',0));
  select * into b from fauxlore.military_battles where id=battle_key for update;
  if not found then raise sqlstate 'P0002' using message='Сражение не найдено'; end if;

  if action='set_coefficients' then
    if b.status not in ('pending','needs_admin') then
      raise sqlstate '55000' using message='Коэффициенты можно менять только до расчёта сражения';
    end if;
    v_att:=b.attacker_power_coefficient;
    v_def:=b.defender_power_coefficient;
    if v_payload ? 'attacker_power_coefficient' then
      v_att:=fauxlore.military_battle_parse_coefficient(v_payload->'attacker_power_coefficient');
    end if;
    if v_payload ? 'defender_power_coefficient' then
      v_def:=fauxlore.military_battle_parse_coefficient(v_payload->'defender_power_coefficient');
    end if;
    update fauxlore.military_battles
      set attacker_power_coefficient=v_att,defender_power_coefficient=v_def
      where id=b.id;
    return jsonb_build_object('ok',true,'id',b.id,'status',b.status,
      'attacker_power_coefficient',v_att,'defender_power_coefficient',v_def);
  end if;

  if b.status='needs_admin' then
    raise sqlstate '55000' using message='Сражение ожидает определения сторон и не рассчитывается автоматически';
  end if;
  if b.status<>'pending' then
    raise sqlstate '55000' using message='Сражение уже завершено или отменено';
  end if;
  v_prev:=coalesce(current_setting('fauxlore.battle_internal',true),'');
  perform set_config('fauxlore.battle_internal','1',true);
  v_count:=fauxlore.military_battle_resolve_one(b.id);
  if v_count<>1 then
    perform set_config('fauxlore.battle_internal',v_prev,true);
    raise sqlstate '55000' using message='Сражение не удалось рассчитать';
  end if;
  -- Людские потери списываются тем же механизмом, что и в конце хода.
  for rec in
    select p.state_id,coalesce(sum((p.losses->>'people_lost')::bigint),0)::bigint total
    from fauxlore.military_battle_participants p
    where p.battle_id=b.id
    group by p.state_id
  loop
    if rec.total>0 and exists(
      select 1 from fauxlore.state_profiles sp where sp.state_id=rec.state_id
    ) then
      perform fauxlore.apply_state_population_loss(rec.state_id,rec.total,'Сражение',null);
    end if;
  end loop;
  update fauxlore.military_battles set population_loss_applied=true where id=b.id;
  perform set_config('fauxlore.battle_internal',v_prev,true);
  select * into b from fauxlore.military_battles where id=battle_key;
  return jsonb_build_object('ok',true,'id',b.id,'status',b.status,
    'winner_state_id',b.winner_state_id,
    'rounds',(select count(*) from fauxlore.military_battle_rounds r where r.battle_id=b.id));
end $$;
revoke all on function public.military_battle_admin_api(text,bigint,jsonb) from public,anon;
grant execute on function public.military_battle_admin_api(text,bigint,jsonb) to authenticated;

notify pgrst,'reload schema';
commit;
