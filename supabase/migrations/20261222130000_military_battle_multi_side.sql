-- Трёхсторонние сражения и ручное назначение сторон администратором.
-- Сторона участника — attacker, defender или third; стороны задаются составом
-- military_battle_participants, а не legacy-колонками attacker_state_id/defender_state_id.
-- Коэффициент третьей стороны хранится рядом с двумя прежними.
begin;

alter table fauxlore.military_battles
  add column if not exists third_power_coefficient numeric(6,3) not null default 1,
  add column if not exists winner_side text;
alter table fauxlore.military_battles drop constraint if exists military_battles_third_power_coefficient_check;
alter table fauxlore.military_battles add constraint military_battles_third_power_coefficient_check
  check (third_power_coefficient between 0.1 and 2);
alter table fauxlore.military_battles drop constraint if exists military_battles_winner_side_check;
alter table fauxlore.military_battles add constraint military_battles_winner_side_check
  check (winner_side is null or winner_side in ('attacker','defender','third'));

alter table fauxlore.military_battle_participants drop constraint if exists military_battle_participants_side_check;
alter table fauxlore.military_battle_participants add constraint military_battle_participants_side_check
  check (side in ('attacker','defender','third'));
create index if not exists military_battle_participants_state_idx
  on fauxlore.military_battle_participants(state_id,battle_id);

alter table fauxlore.military_battle_rounds
  add column if not exists sides jsonb not null default '{}'::jsonb;
update fauxlore.military_battle_rounds r
set sides=jsonb_build_object(
  'attacker',jsonb_build_object(
    'die',r.attacker_die,'luck',r.attacker_luck,'power',r.attacker_power,'share',r.attacker_share,
    'morale_before',r.morale_attacker_before,'morale_after',r.morale_attacker_after,
    'losses',r.attacker_losses),
  'defender',jsonb_build_object(
    'die',r.defender_die,'luck',r.defender_luck,'power',r.defender_power,'share',1-r.attacker_share,
    'morale_before',r.morale_defender_before,'morale_after',r.morale_defender_after,
    'losses',r.defender_losses))
where r.sides='{}'::jsonb;

create table if not exists fauxlore.military_battle_retreats (
  battle_id bigint not null references fauxlore.military_battles(id) on delete cascade,
  side text not null check (side in ('attacker','defender','third')),
  province_id integer references fauxlore.provinces(id),
  primary key (battle_id,side)
);
revoke all on table fauxlore.military_battle_retreats from public,anon,authenticated;

update fauxlore.military_battles
set winner_side=case
  when winner_state_id is not distinct from attacker_state_id then 'attacker'
  when winner_state_id is not distinct from defender_state_id then 'defender'
  else null end
where status='resolved' and winner_side is null
  and (winner_state_id is not distinct from attacker_state_id
    or winner_state_id is not distinct from defender_state_id);

insert into fauxlore.military_battle_retreats(battle_id,side,province_id)
select b.id,
  case b.winner_side when 'attacker' then 'defender' else 'attacker' end,
  b.retreat_province_id
from fauxlore.military_battles b
where b.status='resolved' and b.winner_side in ('attacker','defender')
on conflict (battle_id,side) do nothing;


CREATE OR REPLACE FUNCTION fauxlore.military_battle_add_participant(p_battle_id bigint, p_formation_id bigint, p_side text, p_passenger boolean DEFAULT false) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  f fauxlore.military_formations;
  v_state_name text;
  v_commander_name text;
  v_inserted boolean;
begin
  if p_side not in ('attacker','defender','third') then raise sqlstate '22023' using message='Неизвестная сторона сражения'; end if;
  select * into f from fauxlore.military_formations where id=p_formation_id;
  if not found then return false; end if;
  select c.name into v_state_name from fauxlore.map_categories c where c.layer='states' and c.id=f.state_id;
  select l.name into v_commander_name from fauxlore.military_leaders l where l.id=f.leader_id;
  insert into fauxlore.military_battle_participants(
    battle_id,formation_id,state_id,state_name,side,passenger,domain,formation_name,commander_id,commander_name
  ) values(
    p_battle_id,p_formation_id,coalesce(f.state_id,0),coalesce(v_state_name,case when f.state_id is null then 'Нейтральные силы' else '—' end),p_side,p_passenger,
    f.domain,f.name,f.leader_id,v_commander_name
  ) on conflict (battle_id,formation_id) do nothing;
  v_inserted:=found;
  if v_inserted and not p_passenger then
    update fauxlore.military_orders set status='cancelled',reviewed_at=coalesce(reviewed_at,now())
      where formation_id=p_formation_id and status='pending';
  end if;
  return v_inserted;
end $$;

CREATE OR REPLACE FUNCTION fauxlore.military_battle_roll_d6(p_battle_id bigint, p_round integer, p_side text) RETURNS smallint
    LANGUAGE plpgsql IMMUTABLE STRICT
    SET search_path TO ''
    AS $$
begin
  if p_round<1 or p_side not in ('attacker','defender','third') then
    raise sqlstate '22023' using message='Некорректный бросок сражения';
  end if;
  return (1+floor(fauxlore.military_battle_seeded_fraction(
    'fauxlore:battle:d6:'||p_battle_id::text||':'||p_round::text||':'||p_side
  )*6))::smallint;
end $$;

CREATE OR REPLACE FUNCTION fauxlore.military_formation_in_pending_battle(p_formation_id bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists(
    select 1 from fauxlore.military_battle_participants p
    join fauxlore.military_battles b on b.id=p.battle_id
    where p.formation_id=p_formation_id and p.side in ('attacker','defender','third')
      and b.status in ('pending','needs_admin')
  )
$$;

create or replace function fauxlore.military_battle_side_hostile_state(
  p_battle_id bigint,p_side text,p_other_state integer
) returns boolean language plpgsql stable security definer set search_path='' as $$
declare
  v_state_ids integer[];
  v_other_state_ids integer[];
  v_has_neutral boolean;
begin
  select coalesce(array_agg(distinct p.state_id) filter (where p.state_id<>0),array[]::integer[]),
         coalesce(bool_or(p.state_id=0),false)
    into v_state_ids,v_has_neutral
  from fauxlore.military_battle_participants p
  where p.battle_id=p_battle_id and p.side=p_side;
  select coalesce(array_agg(distinct p.state_id) filter (where p.state_id<>0),array[]::integer[])
    into v_other_state_ids
  from fauxlore.military_battle_participants p
  where p.battle_id=p_battle_id and p.side<>p_side;
  if p_other_state is null or p_other_state=0 then
    return not v_has_neutral;
  end if;
  if p_other_state=any(v_state_ids) then return false; end if;
  if p_other_state=any(v_other_state_ids) then return true; end if;
  if v_has_neutral then return true; end if;
  return exists(select 1 from unnest(v_state_ids) s where fauxlore.military_states_at_war(s,p_other_state));
end $$;
revoke all on function fauxlore.military_battle_side_hostile_state(bigint,text,integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_land_retreat_side(p_battle_id bigint,p_loser_side text)
returns integer language plpgsql stable security definer set search_path='' as $$
declare
  b fauxlore.military_battles; v_dest integer; v_pref integer; v_state_ids integer[];
begin
  if p_loser_side is null then return null; end if;
  select * into b from fauxlore.military_battles where id=p_battle_id;
  if not found or b.domain<>'land' then return null; end if;
  select coalesce(array_agg(distinct p.state_id) filter (where p.state_id<>0),array[]::integer[])
    into v_state_ids
  from fauxlore.military_battle_participants p
  where p.battle_id=p_battle_id and p.side=p_loser_side;
  v_pref:=case when p_loser_side='attacker' then b.attacker_origin_province_id else null end;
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
  where (c.controller is null or c.controller=any(v_state_ids))
    and not exists(
      select 1 from fauxlore.military_formations f
      where f.active and f.domain='land' and f.province_id=c.id
        and fauxlore.military_battle_side_hostile_state(p_battle_id,p_loser_side,f.state_id)
    )
    and not exists(
      select 1 from fauxlore.military_battles mb
      where mb.province_id=c.id and mb.domain='land' and mb.id<>p_battle_id
        and mb.status in ('pending','needs_admin')
    )
  order by case when c.id=v_pref then 0 when c.controller=any(v_state_ids) then 1 else 2 end,c.id
  limit 1;
  return v_dest;
end $$;
revoke all on function fauxlore.military_battle_land_retreat_side(bigint,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_naval_retreat_side(p_battle_id bigint,p_loser_side text)
returns table(province_id integer,x double precision,y double precision)
language plpgsql stable security definer set search_path='' as $$
declare
  b fauxlore.military_battles; rec record; v_state_ids integer[]; v_has_neutral boolean;
begin
  if p_loser_side is null then return; end if;
  select * into b from fauxlore.military_battles where id=p_battle_id;
  if not found or b.domain<>'naval' then return; end if;
  select coalesce(array_agg(distinct p.state_id) filter (where p.state_id<>0),array[]::integer[]),
         coalesce(bool_or(p.state_id=0),false)
    into v_state_ids,v_has_neutral
  from fauxlore.military_battle_participants p
  where p.battle_id=p_battle_id and p.side=p_loser_side;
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
      cross join lateral (
        select ap.marker_id,ap.x,ap.y
        from unnest(v_state_ids) s(state_id)
        cross join lateral fauxlore.military_accessible_port(s.state_id,c.sea_id) ap
        union
        select ap.marker_id,ap.x,ap.y
        from fauxlore.military_accessible_port(null,c.sea_id) ap
        where v_has_neutral
      ) p
    )
    select p.sea_id,p.x,p.y
    from ports p
    where not exists(
      select 1 from fauxlore.military_formations f
      where f.active and f.domain='naval' and f.province_id=p.sea_id
        and fauxlore.military_battle_side_hostile_state(p_battle_id,p_loser_side,f.state_id)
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
revoke all on function fauxlore.military_battle_naval_retreat_side(bigint,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_land_retreat(p_battle_id bigint,p_loser_state integer)
returns integer language sql stable security definer set search_path='' as $$
  select fauxlore.military_battle_land_retreat_side(p_battle_id,
    (select p.side from fauxlore.military_battle_participants p
     where p.battle_id=p_battle_id and p.state_id=coalesce(p_loser_state,0)
     order by case p.side when 'attacker' then 1 when 'defender' then 2 else 3 end limit 1))
$$;

create or replace function fauxlore.military_battle_naval_retreat(p_battle_id bigint,p_loser_state integer)
returns table(province_id integer,x double precision,y double precision)
language sql stable security definer set search_path='' as $$
  select * from fauxlore.military_battle_naval_retreat_side(p_battle_id,
    (select p.side from fauxlore.military_battle_participants p
     where p.battle_id=p_battle_id and p.state_id=coalesce(p_loser_state,0)
     order by case p.side when 'attacker' then 1 when 'defender' then 2 else 3 end limit 1))
$$;

CREATE OR REPLACE FUNCTION fauxlore.military_battle_sync_contacts(p_province_id integer, p_domain text, p_actor_state_id integer DEFAULT NULL::integer, p_previous_province_id integer DEFAULT NULL::integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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
    for rec in
      select cf.formation_id,mapped.side
      from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
      join lateral (
        select p.side
        from fauxlore.military_battle_participants p
        where p.battle_id=b.id and p.state_id=coalesce(cf.state_id,0)
        order by case p.side when 'attacker' then 1 when 'defender' then 2 else 3 end
        limit 1
      ) mapped on true
    loop
      perform fauxlore.military_battle_add_participant(b.id,rec.formation_id,rec.side,false);
    end loop;
    with contact as (
      select distinct coalesce(cf.state_id,0) state_id
      from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
    ), mapped as (
      select distinct p.state_id from fauxlore.military_battle_participants p where p.battle_id=b.id
    ), unaligned as (
      select c.state_id from contact c
      where not exists(select 1 from mapped m where m.state_id=c.state_id)
    )
    select
      exists(select 1 from unaligned u where u.state_id=0)
      or exists(
        select 1 from unaligned u
        where u.state_id<>0 and (
          exists(select 1 from fauxlore.military_battle_participants p
            where p.battle_id=b.id and p.state_id=0)
          or exists(select 1 from fauxlore.military_battle_participants p
            where p.battle_id=b.id and p.state_id<>0
              and fauxlore.military_states_at_war(u.state_id,p.state_id))
        )
      )
    into v_conflict;
    v_status:=case when v_conflict then 'needs_admin' else 'pending' end;
    if b.status<>v_status then update fauxlore.military_battles set status=v_status where id=b.id; end if;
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
end $$;

CREATE OR REPLACE FUNCTION fauxlore.military_battle_resolve_one(p_battle_id bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  b fauxlore.military_battles; prm fauxlore.military_battle_parameters;
  v_prev text; v_round integer; v_max integer;
  v_landform text; v_relief text; v_weather_mult numeric; v_open_sea boolean; v_assault numeric;
  v_sides text[]; v_round_active text[]; v_side text;
  v_active_count integer; v_die smallint; v_total_eff numeric; v_share_a numeric;
  v_winner_side text; v_winner_state integer;
  v_loss_side integer; v_rem integer; v_tf bigint; v_tu bigint;
  v_details jsonb; v_round_sides jsonb;
  v_round_count integer:=0; v_dest integer; v_rx double precision; v_ry double precision; v_retreat integer;
  v_f_active boolean; v_chance numeric; v_roll numeric; v_died boolean;
  v_year_now integer; v_turn_now integer; v_province_name text;
  rec record; rec2 record;
begin
  select * into b from fauxlore.military_battles where id=p_battle_id for update;
  if not found or b.status<>'pending' then return 0; end if;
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
  if to_regclass('pg_temp.mb_side') is null then
    create temp table pg_temp.mb_side(
      side text primary key,morale numeric not null default 100,active boolean not null default true,
      eff numeric not null default 0,share numeric not null default 0,opp_share numeric not null default 0,
      total_models integer not null default 0,hold_models integer not null default 0,
      maneuver_total numeric not null default 0,loss integer not null default 0,
      die smallint,luck numeric,morale_before numeric
    ) on commit drop;
  end if;
  if to_regclass('pg_temp.mb_target') is null then
    create temp table pg_temp.mb_target(
      formation_id bigint,unit_id bigint,side text,qty integer,weight numeric,
      exact numeric,loss integer
    ) on commit drop;
  end if;
  truncate pg_temp.mb_forms,pg_temp.mb_unit,pg_temp.mb_side,pg_temp.mb_target;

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
  insert into pg_temp.mb_side(side)
  select distinct side from pg_temp.mb_forms where not passenger;
  select coalesce(array_agg(side order by case side when 'attacker' then 1 when 'defender' then 2 else 3 end),'{}'::text[])
    into v_sides from pg_temp.mb_side;
  if cardinality(v_sides)<2 then
    update fauxlore.military_battles set status='cancelled',resolved_at=now(),
      resolved_year=v_year_now,resolved_turn=v_turn_now where id=b.id;
    perform set_config('fauxlore.battle_internal',v_prev,true);
    return 0;
  end if;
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
      (case mf.side when 'attacker' then b.attacker_power_coefficient
                     when 'defender' then b.defender_power_coefficient
                     else b.third_power_coefficient end)*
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

  update pg_temp.mb_side s set
    total_models=coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0),
    hold_models=case when b.domain='naval'
      then coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0)
      else coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u
        where u.side=s.side and u.qty>0 and u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)
    end,
    maneuver_total=coalesce((
      select sum(u.qty*mf.maneuver_mult)
      from pg_temp.mb_unit u join pg_temp.mb_forms mf on mf.formation_id=u.formation_id
      where u.side=s.side and u.qty>0
    ),0)
  where s.active;

  if exists(select 1 from pg_temp.mb_side where active and hold_models=0) then
    if (select coalesce(sum(total_models),0) from pg_temp.mb_side)=0 then
      update fauxlore.military_battles set status='cancelled',resolved_at=now(),
        resolved_year=v_year_now,resolved_turn=v_turn_now where id=b.id;
      perform set_config('fauxlore.battle_internal',v_prev,true);
      return 0;
    end if;
    update pg_temp.mb_side s set eff=coalesce((
      select sum(u.qty*u.power) from pg_temp.mb_unit u where u.side=s.side
    ),0);
    update pg_temp.mb_side set active=false where active and hold_models=0;
    select count(*) into v_active_count from pg_temp.mb_side where active;
    if v_active_count=0 then
      select side into v_winner_side from pg_temp.mb_side
        order by eff desc,case side when 'defender' then 0 when 'attacker' then 1 else 2 end limit 1;
    elsif v_active_count=1 then
      select side into v_winner_side from pg_temp.mb_side where active;
    end if;
  end if;

  if v_winner_side is null and (select count(*) from pg_temp.mb_side where active)>=2 then
    for v_round in 1..v_max loop
      select array_agg(side) into v_round_active from pg_temp.mb_side where active;
      update pg_temp.mb_side set eff=0,share=0,opp_share=0,loss=0;
      update pg_temp.mb_side s set
        total_models=coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0),
        hold_models=case when b.domain='naval'
          then coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0)
          else coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u
            where u.side=s.side and u.qty>0 and u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)
        end,
        maneuver_total=coalesce((
          select sum(u.qty*mf.maneuver_mult)
          from pg_temp.mb_unit u join pg_temp.mb_forms mf on mf.formation_id=u.formation_id
          where u.side=s.side and u.qty>0
        ),0)
      where s.active;
      foreach v_side in array v_round_active loop
        v_die:=fauxlore.military_battle_roll_d6(b.id,v_round,v_side);
        update pg_temp.mb_side set die=v_die,luck=fauxlore.military_battle_round_luck(v_die),
          morale_before=morale where side=v_side;
      end loop;
      update pg_temp.mb_unit u set round_power=u.power*ms.luck
        from pg_temp.mb_side ms where ms.side=u.side and ms.active;
      foreach v_side in array v_round_active loop
        update pg_temp.mb_side ms set eff=coalesce((
          select sum(u.qty*u.round_power*coalesce((
            select sum(th.weight/nullif(th.total_weight,0)*(coalesce(mu.multiplier,1)+
              case when th.archetype='cavalry' then u.anti_cavalry_bonus else 0 end))
            from (
              select a.archetype,sum(a.qty*a.loss_weight) weight,
                     sum(sum(a.qty*a.loss_weight)) over() total_weight
              from pg_temp.mb_unit a
              join pg_temp.mb_side es on es.side=a.side and es.active
              where a.qty>0 and a.side<>u.side
              group by a.archetype
            ) th
            left join fauxlore.military_unit_matchups mu
              on mu.attacker_archetype=u.archetype and mu.defender_archetype=th.archetype
          ),0))
          from pg_temp.mb_unit u
          where u.side=v_side and u.qty>0
        ),0) where ms.side=v_side;
      end loop;
      select coalesce(sum(eff),0) into v_total_eff from pg_temp.mb_side where active;
      if v_total_eff<=0 then
        select side into v_winner_side from pg_temp.mb_side where active
          order by total_models desc,
            case side when 'attacker' then 0 when 'defender' then 1 else 2 end limit 1;
        exit;
      end if;
      select count(*) into v_active_count from pg_temp.mb_side where active;
      if v_active_count=2 and not exists(select 1 from pg_temp.mb_side where active and side not in ('attacker','defender')) then
        select eff into v_share_a from pg_temp.mb_side where side='attacker';
        v_share_a:=v_share_a/v_total_eff;
        update pg_temp.mb_side set
          share=case when side='attacker' then v_share_a else 1-v_share_a end,
          opp_share=case when side='attacker' then 1-v_share_a else v_share_a end
          where active;
      else
        update pg_temp.mb_side set share=eff/v_total_eff,opp_share=(v_total_eff-eff)/v_total_eff where active;
      end if;
      update pg_temp.mb_side set loss=least(total_models,greatest(0,
        floor(prm.casualty_rate*opp_share*maneuver_total+0.5)::integer)) where active;

      truncate pg_temp.mb_target;
      insert into pg_temp.mb_target(formation_id,unit_id,side,qty,weight,exact,loss)
      select u.formation_id,u.unit_id,u.side,u.qty,
        u.qty*u.loss_weight*mf.maneuver_mult*coalesce((
          select sum(a.qty*a.round_power*(coalesce(mu.multiplier,1)+
            case when u.archetype='cavalry' then a.anti_cavalry_bonus else 0 end))
          from pg_temp.mb_unit a
          join pg_temp.mb_side asd on asd.side=a.side and asd.active
          left join fauxlore.military_unit_matchups mu
            on mu.attacker_archetype=a.archetype and mu.defender_archetype=u.archetype
          where a.side<>u.side and a.qty>0
        ),0),0,0
      from pg_temp.mb_unit u
      join pg_temp.mb_forms mf on mf.formation_id=u.formation_id
      join pg_temp.mb_side us on us.side=u.side and us.active
      where u.qty>0;

      foreach v_side in array v_round_active loop
        select loss into v_loss_side from pg_temp.mb_side where side=v_side;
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

      select coalesce(jsonb_object_agg(ms.side,coalesce(x.arr,'[]'::jsonb)),'{}'::jsonb)
        into v_details
      from pg_temp.mb_side ms
      left join (
        select side,jsonb_agg(jsonb_build_object(
          'formation_id',formation_id,'unit_id',unit_id,'lost',loss
        ) order by formation_id,unit_id) filter (where loss>0) arr
        from pg_temp.mb_target group by side
      ) x on x.side=ms.side
      where ms.side=any(v_round_active);

      delete from fauxlore.military_formation_units fu using pg_temp.mb_target t
        where t.loss>0 and fu.formation_id=t.formation_id and fu.unit_id=t.unit_id and fu.quantity=t.loss;
      update fauxlore.military_formation_units fu set quantity=fu.quantity-t.loss
        from pg_temp.mb_target t
        where t.loss>0 and fu.formation_id=t.formation_id and fu.unit_id=t.unit_id and fu.quantity>t.loss;
      update pg_temp.mb_unit u set qty=u.qty-t.loss
        from pg_temp.mb_target t
        where t.loss>0 and u.formation_id=t.formation_id and u.unit_id=t.unit_id;

      update pg_temp.mb_side set morale=greatest(0,morale-prm.morale_damage*opp_share)
        where active;
      select jsonb_object_agg(side,jsonb_build_object(
        'die',die,'luck',luck,'power',eff,'share',share,
        'morale_before',morale_before,'morale_after',morale,'losses',loss
      )) into v_round_sides from pg_temp.mb_side where active;

      insert into fauxlore.military_battle_rounds(
        battle_id,round_no,attacker_die,defender_die,attacker_luck,defender_luck,
        attacker_power,defender_power,attacker_share,
        morale_attacker_before,morale_defender_before,morale_attacker_after,morale_defender_after,
        attacker_losses,defender_losses,details,sides
      )
      select b.id,v_round,coalesce(a.die,1::smallint),coalesce(d.die,1::smallint),
        coalesce(a.luck,1),coalesce(d.luck,1),a.eff,d.eff,a.share,
        coalesce(a.morale_before,a.morale),coalesce(d.morale_before,d.morale),
        a.morale,d.morale,a.loss,d.loss,v_details,v_round_sides
      from pg_temp.mb_side a cross join pg_temp.mb_side d
      where a.side='attacker' and d.side='defender';
      v_round_count:=v_round;

      update pg_temp.mb_side s set
        total_models=coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0),
        hold_models=case when b.domain='naval'
          then coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u where u.side=s.side and u.qty>0),0)
          else coalesce((select sum(u.qty)::integer from pg_temp.mb_unit u
            where u.side=s.side and u.qty>0 and u.archetype in ('melee_infantry','missile_infantry','cavalry')),0)
        end
      where s.active;
      update pg_temp.mb_side set active=false
        where active and (hold_models=0 or morale<=0);
      select count(*) into v_active_count from pg_temp.mb_side where active;
      if v_active_count<=1 then
        if v_active_count=0 then
          select side into v_winner_side from pg_temp.mb_side
            where side=any(v_round_active)
            order by eff desc,case side when 'defender' then 0 when 'attacker' then 1 else 2 end limit 1;
        else
          select side into v_winner_side from pg_temp.mb_side where active;
        end if;
        exit;
      end if;
    end loop;
    if v_winner_side is null then
      select side into v_winner_side from pg_temp.mb_side where active
        order by morale desc,eff desc,
          case side when 'defender' then 0 when 'attacker' then 1 else 2 end limit 1;
    end if;
  end if;

  -- Отступают все проигравшие стороны: каждая получает свою безопасную провинцию/порт.
  v_retreat:=null;
  for rec in
    select x.side from (
      select distinct side from fauxlore.military_battle_participants
      where battle_id=b.id and side<>v_winner_side
    ) x
    order by case x.side when 'attacker' then 1 when 'defender' then 2 else 3 end
  loop
    v_side:=rec.side;
    v_dest:=null; v_rx:=null; v_ry:=null;
    if b.domain='land' then
      v_dest:=fauxlore.military_battle_land_retreat_side(b.id,v_side);
      if v_dest is not null then
        for rec2 in
          select distinct p.formation_id
          from fauxlore.military_battle_participants p
          join fauxlore.military_formations f on f.id=p.formation_id
          where p.battle_id=b.id and p.side=v_side and not p.passenger and f.active
            and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
        loop
          update fauxlore.military_formations f
            set province_id=v_dest,
                position_x=(select (p.center->>0)::double precision from fauxlore.provinces p where p.id=v_dest),
                position_y=(select (p.center->>1)::double precision from fauxlore.provinces p where p.id=v_dest)
            where f.id=rec2.formation_id;
        end loop;
      else
        for rec2 in
          select distinct p.formation_id from fauxlore.military_battle_participants p
          join fauxlore.military_formations f on f.id=p.formation_id
          where p.battle_id=b.id and p.side=v_side and not p.passenger and f.active
        loop
          perform fauxlore.military_battle_destroy_formation(rec2.formation_id);
        end loop;
      end if;
    else
      select r.province_id,r.x,r.y into v_dest,v_rx,v_ry
        from fauxlore.military_battle_naval_retreat_side(b.id,v_side) r limit 1;
      if v_dest is not null then
        for rec2 in
          select distinct p.formation_id from fauxlore.military_battle_participants p
          join fauxlore.military_formations f on f.id=p.formation_id
          where p.battle_id=b.id and p.side=v_side and not p.passenger and f.active
            and exists(select 1 from fauxlore.military_formation_units fu where fu.formation_id=f.id)
        loop
          update fauxlore.military_formations set province_id=v_dest,position_x=v_rx,position_y=v_ry
            where id=rec2.formation_id;
        end loop;
      else
        for rec2 in
          select distinct p.formation_id from fauxlore.military_battle_participants p
          join fauxlore.military_formations f on f.id=p.formation_id
          where p.battle_id=b.id and p.side=v_side and not p.passenger and f.active
        loop
          perform fauxlore.military_battle_destroy_formation(rec2.formation_id);
        end loop;
      end if;
    end if;
    insert into fauxlore.military_battle_retreats(battle_id,side,province_id)
      values(b.id,v_side,v_dest)
      on conflict (battle_id,side) do update set province_id=excluded.province_id;
    if v_dest is not null and v_retreat is null then v_retreat:=v_dest; end if;
  end loop;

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

  select min(p.state_id) filter (where p.state_id<>0) into v_winner_state
  from fauxlore.military_battle_participants p
  where p.battle_id=b.id and p.side=v_winner_side;

  update fauxlore.military_battles
    set status='resolved',winner_state_id=v_winner_state,winner_side=v_winner_side,
        resolved_at=now(),resolved_year=v_year_now,resolved_turn=v_turn_now,
        retreat_province_id=v_retreat
    where id=b.id;

  for rec in
    select p.state_id,p.side,coalesce(sum((p.losses->>'people_lost')::bigint),0) people_lost
    from fauxlore.military_battle_participants p
    where p.battle_id=b.id group by p.state_id,p.side
  loop
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer,target_battle_id)
    select distinct ast.account_id,'military_battle',
      case when rec.side=v_winner_side then 'Победа в бою за '||v_province_name
           else 'Поражение в бою за '||v_province_name end,
      'Бой завершён. Прямые потери государства: '||rec.people_lost||' чел.',
      array[b.province_id],'military',b.id
    from fauxlore.account_states ast
    where ast.layer='states' and ast.state_id=rec.state_id;
  end loop;

  perform set_config('fauxlore.battle_internal',v_prev,true);
  return 1;
end $function$;

create or replace function public.military_battle_report_api(
  action text,battle_key bigint default null,payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  b fauxlore.military_battles;
  target_state integer;
  v_payload jsonb:=coalesce(payload,'{}'::jsonb);
  v_att_id integer; v_def_id integer; v_third_id integer;
  v_att_name text; v_def_name text; v_third_name text;
  v_winner_name text;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Требуется вход'; end if;
  if action='report' then
    if battle_key is null then raise sqlstate '22023' using message='Не указан бой'; end if;
    select * into b from fauxlore.military_battles where id=battle_key;
    if not found then raise sqlstate 'P0002' using message='Сражение не найдено'; end if;
    if actor.role<>'admin' and not exists(
      select 1 from fauxlore.account_states ast
      join fauxlore.military_battle_participants bp on bp.battle_id=b.id
      where ast.account_id=actor.id and ast.state_id=bp.state_id
    ) then raise sqlstate '42501' using message='Нет доступа к сражению'; end if;
    select
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='attacker'),
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='defender'),
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='third')
      into v_att_id,v_def_id,v_third_id;
    select
      (select string_agg(x.name,', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='attacker') x),
      (select string_agg(x.name,', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='defender') x),
      (select string_agg(x.name,', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='third') x)
      into v_att_name,v_def_name,v_third_name;
    if b.winner_side is not null then
      v_winner_name:=case b.winner_side when 'attacker' then v_att_name
        when 'defender' then v_def_name else v_third_name end;
    else
      v_winner_name:=case when b.winner_state_id is null then 'Нейтральные силы'
        else (select c.name from fauxlore.map_categories c where c.layer='states' and c.id=b.winner_state_id) end;
    end if;
    return jsonb_build_object(
      'id',b.id,'province_id',b.province_id,
      'province_name',(select p.name from fauxlore.provinces p where p.id=b.province_id),
      'domain',b.domain,'status',b.status,'year',b.year,'turn',b.turn,
      'attacker_power_coefficient',b.attacker_power_coefficient,
      'defender_power_coefficient',b.defender_power_coefficient,
      'third_power_coefficient',b.third_power_coefficient,
      'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
      'retreat_province_id',b.retreat_province_id,
      'retreat_province_name',(select rp.name from fauxlore.provinces rp where rp.id=b.retreat_province_id),
      'retreats',coalesce((
        select jsonb_agg(jsonb_build_object(
          'side',r.side,'province_id',r.province_id,'province_name',rp.name
        ) order by case r.side when 'attacker' then 1 when 'defender' then 2 else 3 end)
        from fauxlore.military_battle_retreats r
        left join fauxlore.provinces rp on rp.id=r.province_id
        where r.battle_id=b.id
      ),'[]'::jsonb),
      'attacker_state_id',v_att_id,'defender_state_id',v_def_id,'third_state_id',v_third_id,
      'attacker_state_name',v_att_name,
      'defender_state_name',v_def_name,
      'third_state_name',v_third_name,
      'winner_state_id',b.winner_state_id,
      'winner_state_name',v_winner_name,
      'winner_side',b.winner_side,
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
        ) order by case p.side when 'attacker' then 0 when 'defender' then 1 else 2 end,
          p.passenger,p.formation_id)
        from fauxlore.military_battle_participants p
        where p.battle_id=b.id
      ),'[]'::jsonb),
      'admin_groups',case when actor.role='admin' and b.status in ('pending','needs_admin') then coalesce((
        select jsonb_agg(jsonb_build_object(
          'state_id',g.state_id,'state_name',g.state_name,'side',g.side,'formations',g.formations
        ) order by case when g.state_id is null then 1 else 0 end,g.state_name)
        from (
          select cf.state_id,
            coalesce((select c.name from fauxlore.map_categories c
              where c.layer='states' and c.id=cf.state_id),'Нейтральные силы') state_name,
            (select min(bp.side) from fauxlore.military_battle_participants bp
              where bp.battle_id=b.id and bp.state_id=coalesce(cf.state_id,0)) side,
            jsonb_agg(jsonb_build_object(
              'formation_id',cf.formation_id,'formation_name',f.name
            ) order by f.name,cf.formation_id) formations
          from fauxlore.military_battle_contact_formations(b.province_id,b.domain) cf
          join fauxlore.military_formations f on f.id=cf.formation_id
          group by cf.state_id
        ) g
      ),'[]'::jsonb) else null end,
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
        'own_side',q.own_side,
        'outcome',case when q.status='resolved' then
          case when q.won_by_target then 'victory' else 'defeat' end
          else q.status end,
        'people_lost',q.people_lost,'commander_dead',q.commander_dead
      ) order by q.year desc,q.turn desc,q.id desc)
      from (
        select mb.*,pr.name province_name,
          (select min(bp.state_id) from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id<>target_state and bp.state_id<>0) opponent_state_id,
          coalesce((select string_agg(x.name,', ' order by x.name) from
            (select distinct bp.state_name name from fauxlore.military_battle_participants bp
              where bp.battle_id=mb.id and bp.state_id<>target_state) x),
            'Нейтральные силы') opponent_name,
          (select bp.side from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state
            order by case bp.side when 'attacker' then 1 when 'defender' then 2 else 3 end limit 1) own_side,
          exists(select 1 from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state and bp.side=mb.winner_side) won_by_target,
          coalesce((select sum((bp.losses->>'people_lost')::bigint)
            from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state),0) people_lost,
          exists(select 1 from fauxlore.military_battle_participants bp
            where bp.battle_id=mb.id and bp.state_id=target_state and bp.commander_fate='dead') commander_dead
        from fauxlore.military_battles mb join fauxlore.provinces pr on pr.id=mb.province_id
        where exists(select 1 from fauxlore.military_battle_participants bp
          where bp.battle_id=mb.id and bp.state_id=target_state)
        order by mb.year desc,mb.turn desc,mb.id desc limit 100
      ) q
    ),'[]'::jsonb));
  end if;
  raise sqlstate '22023' using message='Неизвестное действие сражений';
end $$;

create or replace function public.military_battle_map_api()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  v_year integer;
  v_turn integer;
  v_battles jsonb;
begin
  begin
    actor:=fauxlore.current_account();
  exception when sqlstate '28000' or sqlstate '42501' then
    return jsonb_build_object('battles','[]'::jsonb,'calendar',null);
  end;
  if actor.id is null then return jsonb_build_object('battles','[]'::jsonb); end if;
  select year,turn into v_year,v_turn from fauxlore.game_calendar where singleton;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',b.id,'province_id',b.province_id,'province_name',p.name,
    'domain',b.domain,'status',b.status,'year',b.year,'turn',b.turn,
    'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
    'attacker_state_id',sd.att_id,'attacker_state_name',sd.att_name,'attacker_color',att.color,
    'defender_state_id',sd.def_id,'defender_state_name',sd.def_name,'defender_color',def.color,
    'third_state_id',sd.third_id,'third_state_name',sd.third_name,'third_color',thd.color,
    'winner_state_id',b.winner_state_id,
    'winner_side',b.winner_side,
    'participant_formation_ids',coalesce((
      select jsonb_agg(bp.formation_id order by bp.formation_id)
      from fauxlore.military_battle_participants bp
      where bp.battle_id=b.id and not bp.passenger
    ),'[]'::jsonb)
  ) order by case b.status when 'pending' then 0 when 'needs_admin' then 1 else 2 end,b.id desc),'[]'::jsonb)
  into v_battles
  from fauxlore.military_battles b
  join fauxlore.provinces p on p.id=b.province_id
  cross join lateral (
    select
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='attacker') att_id,
      (select string_agg(x.name, ', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='attacker') x) att_name,
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='defender') def_id,
      (select string_agg(x.name, ', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='defender') x) def_name,
      (select min(bp.state_id) filter (where bp.state_id<>0) from fauxlore.military_battle_participants bp
        where bp.battle_id=b.id and bp.side='third') third_id,
      (select string_agg(x.name, ', ' order by x.name) from
        (select distinct bp.state_name name from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.side='third') x) third_name
  ) sd
  left join fauxlore.map_categories att on att.layer='states' and att.id=sd.att_id
  left join fauxlore.map_categories def on def.layer='states' and def.id=sd.def_id
  left join fauxlore.map_categories thd on thd.layer='states' and thd.id=sd.third_id
  where (
      b.status in ('pending','needs_admin')
      or (b.status='resolved' and (
        (b.resolved_year=v_year-1 and b.resolved_turn=v_turn-1)
        or (b.resolved_year=v_year and b.resolved_turn=v_turn)
      ))
    )
    and (
      actor.role='admin'
      or exists(
        select 1 from fauxlore.account_states ast
        join fauxlore.military_battle_participants bp on bp.state_id=ast.state_id
        where ast.account_id=actor.id and bp.battle_id=b.id
      )
    );
  return jsonb_build_object('battles',v_battles,
    'calendar',jsonb_build_object('year',v_year,'turn',v_turn));
end $$;

create or replace function public.military_battle_state_api(target_state integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
begin
  actor:=fauxlore.current_account();
  if target_state is null then raise sqlstate '22023' using message='Не выбрано государство'; end if;
  if not exists(select 1 from fauxlore.state_profiles where state_id=target_state) then
    raise sqlstate '22023' using message='Государство не найдено';
  end if;
  if actor.role<>'admin' and not exists(
    select 1 from fauxlore.account_states
    where account_id=actor.id and state_id=target_state
  ) then
    raise sqlstate '42501' using message='Нет доступа к государству';
  end if;
  return jsonb_build_object(
    'state_id',target_state,
    'battles',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',b.id,
        'province_id',b.province_id,
        'province_name',pr.name,
        'domain',b.domain,
        'status',b.status,
        'participant_formation_ids',coalesce((
          select jsonb_agg(bp.formation_id order by bp.formation_id)
          from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.state_id=target_state and not bp.passenger
        ),'[]'::jsonb)
      ) order by b.id desc)
      from fauxlore.military_battles b
      join fauxlore.provinces pr on pr.id=b.province_id
      where b.status in ('pending','needs_admin')
        and exists(
          select 1 from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.state_id=target_state
        )
    ),'[]'::jsonb)
  );
end $$;

create or replace function public.military_battle_admin_api(
  action text, battle_key bigint default null, payload jsonb default '{}'::jsonb
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  b fauxlore.military_battles;
  v_payload jsonb:=coalesce(payload,'{}'::jsonb);
  v_att numeric; v_def numeric; v_third numeric;
  v_prev text; v_count integer;
  v_assignments jsonb;
  rec record;
begin
  actor:=fauxlore.current_account();
  if actor.id is null or actor.role is distinct from 'admin' then
    raise sqlstate '42501' using message='Нужна роль администратора';
  end if;
  if action is null or action not in ('set_coefficients','assign_sides','resolve') then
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
    v_third:=b.third_power_coefficient;
    if v_payload ? 'attacker_power_coefficient' then
      v_att:=fauxlore.military_battle_parse_coefficient(v_payload->'attacker_power_coefficient');
    end if;
    if v_payload ? 'defender_power_coefficient' then
      v_def:=fauxlore.military_battle_parse_coefficient(v_payload->'defender_power_coefficient');
    end if;
    if v_payload ? 'third_power_coefficient' then
      v_third:=fauxlore.military_battle_parse_coefficient(v_payload->'third_power_coefficient');
    end if;
    update fauxlore.military_battles
      set attacker_power_coefficient=v_att,defender_power_coefficient=v_def,
          third_power_coefficient=v_third
      where id=b.id;
    return jsonb_build_object('ok',true,'id',b.id,'status',b.status,
      'attacker_power_coefficient',v_att,'defender_power_coefficient',v_def,
      'third_power_coefficient',v_third);
  end if;

  if action='assign_sides' then
    if b.status not in ('pending','needs_admin') then
      raise sqlstate '55000' using message='Стороны можно менять только до расчёта сражения';
    end if;
    v_assignments:=v_payload->'assignments';
    if v_assignments is null or jsonb_typeof(v_assignments)<>'array' then
      raise sqlstate '22023' using message='Не передано распределение сторон';
    end if;
    if to_regclass('pg_temp.mb_assign_group') is null then
      create temp table pg_temp.mb_assign_group(
        group_key integer primary key,state_id integer,state_name text
      ) on commit drop;
    end if;
    if to_regclass('pg_temp.mb_assign_input') is null then
      create temp table pg_temp.mb_assign_input(
        group_key integer primary key,side text not null
      ) on commit drop;
    end if;
    truncate pg_temp.mb_assign_group,pg_temp.mb_assign_input;
    insert into pg_temp.mb_assign_group(group_key,state_id,state_name)
    select coalesce(cf.state_id,0),cf.state_id,
      coalesce((select c.name from fauxlore.map_categories c
        where c.layer='states' and c.id=cf.state_id),'Нейтральные силы')
    from fauxlore.military_battle_contact_formations(b.province_id,b.domain) cf
    group by cf.state_id;
    begin
      insert into pg_temp.mb_assign_input(group_key,side)
      select coalesce(nullif(a->>'state_id','')::integer,0),btrim(coalesce(a->>'side',''))
      from jsonb_array_elements(v_assignments) a;
    exception when others then
      raise sqlstate '22023' using message='Некорректное распределение сторон';
    end;
    if exists(select 1 from pg_temp.mb_assign_input i
      where not exists(select 1 from pg_temp.mb_assign_group g where g.group_key=i.group_key)) then
      raise sqlstate '22023' using message='В распределении есть сторона, которой нет в провинции';
    end if;
    if exists(select 1 from pg_temp.mb_assign_input where side not in ('attacker','defender','third')) then
      raise sqlstate '22023' using message='Допустимые стороны: attacker, defender, third';
    end if;
    if exists(select 1 from pg_temp.mb_assign_group g
      where not exists(select 1 from pg_temp.mb_assign_input i where i.group_key=g.group_key)) then
      raise sqlstate '22023' using message='Назначьте сторону каждому контингенту в провинции';
    end if;
    if not exists(select 1 from pg_temp.mb_assign_input where side='attacker')
       or not exists(select 1 from pg_temp.mb_assign_input where side='defender') then
      raise sqlstate '22023' using message='Нужны минимум два лагеря: атакующий и защитник';
    end if;
    delete from fauxlore.military_battle_participants where battle_id=b.id;
    for rec in
      select cf.formation_id,i.side
      from fauxlore.military_battle_contact_formations(b.province_id,b.domain) cf
      join pg_temp.mb_assign_input i on i.group_key=coalesce(cf.state_id,0)
      order by cf.formation_id
    loop
      perform fauxlore.military_battle_add_participant(b.id,rec.formation_id,rec.side,false);
    end loop;
    update fauxlore.military_battles set
      attacker_state_id=(select min(bp.state_id) filter (where bp.state_id<>0)
        from fauxlore.military_battle_participants bp where bp.battle_id=b.id and bp.side='attacker'),
      defender_state_id=(select min(bp.state_id) filter (where bp.state_id<>0)
        from fauxlore.military_battle_participants bp where bp.battle_id=b.id and bp.side='defender'),
      status='pending'
      where id=b.id;
    return jsonb_build_object('ok',true,'id',b.id,'status','pending');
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
    'winner_state_id',b.winner_state_id,'winner_side',b.winner_side,
    'rounds',(select count(*) from fauxlore.military_battle_rounds r where r.battle_id=b.id));
end $$;

notify pgrst,'reload schema';
commit;
