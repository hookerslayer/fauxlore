-- Серверный каркас автоматических сражений: параметры, участники, раунды,
-- контакт, заморозка и защитные триггеры. Расчёт и публичные API — следующей миграцией.
begin;

create table if not exists fauxlore.military_battle_parameters (
  singleton boolean primary key default true check (singleton),
  max_rounds integer not null default 12 check (max_rounds between 1 and 100),
  casualty_rate numeric(10,5) not null default 0.08 check (casualty_rate between 0 and 1),
  morale_damage numeric(10,5) not null default 14 check (morale_damage between 0 and 100),
  dice_pip_step numeric(10,5) not null default 0.02 check (dice_pip_step between 0 and 0.1),
  death_chance_win numeric(10,5) not null default 0.005 check (death_chance_win between 0 and 1),
  death_chance_lose numeric(10,5) not null default 0.02 check (death_chance_lose between 0 and 1),
  death_chance_destroyed numeric(10,5) not null default 0.20 check (death_chance_destroyed between 0 and 1),
  death_chance_heavy_penalty numeric(10,5) not null default 0.005 check (death_chance_heavy_penalty between 0 and 1),
  heavy_loss_threshold numeric(10,5) not null default 0.5 check (heavy_loss_threshold between 0 and 1),
  terrain_penalty_cap numeric(10,5) not null default 0.35 check (terrain_penalty_cap between 0 and 1),
  updated_at timestamptz not null default now()
);
insert into fauxlore.military_battle_parameters(singleton) values(true) on conflict (singleton) do nothing;
alter table fauxlore.military_battle_parameters enable row level security;
revoke all on fauxlore.military_battle_parameters from public,anon,authenticated;

alter table fauxlore.military_battles
  add column if not exists attacker_state_id integer references fauxlore.state_profiles(state_id),
  add column if not exists defender_state_id integer references fauxlore.state_profiles(state_id),
  add column if not exists attacker_origin_province_id integer references fauxlore.provinces(id),
  add column if not exists terrain_assault_penalty numeric(8,4) not null default 0,
  add column if not exists terrain_snapshot jsonb not null default '{}'::jsonb,
  add column if not exists origin text,
  add column if not exists resolved_year integer,
  add column if not exists resolved_turn integer,
  add column if not exists population_loss_applied boolean not null default false;
alter table fauxlore.military_battles drop constraint if exists military_battles_status_check;
alter table fauxlore.military_battles add constraint military_battles_status_check
  check (status = any(array['pending'::text,'needs_admin'::text,'resolved'::text,'cancelled'::text]));
alter table fauxlore.military_battles drop constraint if exists military_battles_province_id_domain_year_turn_key;
create unique index if not exists military_battles_one_active_province_domain
  on fauxlore.military_battles(province_id,domain) where status in ('pending','needs_admin');
create index if not exists military_battles_state_idx
  on fauxlore.military_battles(attacker_state_id,defender_state_id,year desc,turn desc,id desc);

create table if not exists fauxlore.military_battle_participants (
  battle_id bigint not null references fauxlore.military_battles(id) on delete cascade,
  formation_id bigint not null,
  state_id integer not null,
  state_name text not null,
  side text not null check (side in ('attacker','defender')),
  passenger boolean not null default false,
  domain text not null check (domain in ('land','naval')),
  formation_name text not null,
  commander_id bigint,
  commander_name text,
  initial_units jsonb,
  final_units jsonb,
  initial_crew integer,
  final_crew integer,
  initial_combat_models integer,
  losses jsonb not null default '{}'::jsonb,
  commander_death_chance numeric,
  commander_death_roll numeric,
  commander_fate text check (commander_fate in ('dead','survived')),
  joined_at timestamptz not null default now(),
  primary key (battle_id,formation_id)
);
create index if not exists military_battle_participants_formation_idx
  on fauxlore.military_battle_participants(formation_id,battle_id);
alter table fauxlore.military_battle_participants enable row level security;
revoke all on fauxlore.military_battle_participants from public,anon,authenticated;

create table if not exists fauxlore.military_battle_rounds (
  id bigint generated always as identity primary key,
  battle_id bigint not null references fauxlore.military_battles(id) on delete cascade,
  round_no integer not null check (round_no > 0),
  attacker_die smallint not null check (attacker_die between 1 and 6),
  defender_die smallint not null check (defender_die between 1 and 6),
  attacker_luck numeric(12,6) not null,
  defender_luck numeric(12,6) not null,
  attacker_power numeric(20,4) not null,
  defender_power numeric(20,4) not null,
  attacker_share numeric(12,8) not null,
  morale_attacker_before numeric(12,4) not null,
  morale_defender_before numeric(12,4) not null,
  morale_attacker_after numeric(12,4) not null,
  morale_defender_after numeric(12,4) not null,
  attacker_losses integer not null check (attacker_losses >= 0),
  defender_losses integer not null check (defender_losses >= 0),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (battle_id,round_no)
);
alter table fauxlore.military_battle_rounds enable row level security;
revoke all on fauxlore.military_battle_rounds from public,anon,authenticated;

alter table fauxlore.notifications add column if not exists target_battle_id bigint;

create or replace function fauxlore.military_battle_seeded_fraction(p_key text)
returns numeric language sql immutable strict set search_path='' as $$
  select (
    get_byte(h,0)::bigint*16777216 + get_byte(h,1)::bigint*65536 +
    get_byte(h,2)::bigint*256 + get_byte(h,3)::bigint
  )::numeric / 4294967296::numeric
  from (select decode(md5(p_key),'hex') h) decoded
$$;
revoke all on function fauxlore.military_battle_seeded_fraction(text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_roll_d6(p_battle_id bigint,p_round integer,p_side text)
returns smallint language plpgsql immutable strict set search_path='' as $$
begin
  if p_round<1 or p_side not in ('attacker','defender') then
    raise sqlstate '22023' using message='Некорректный бросок сражения';
  end if;
  return (1+floor(fauxlore.military_battle_seeded_fraction(
    'fauxlore:battle:d6:'||p_battle_id::text||':'||p_round::text||':'||p_side
  )*6))::smallint;
end $$;
revoke all on function fauxlore.military_battle_roll_d6(bigint,integer,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_round_luck(p_die smallint)
returns numeric language plpgsql stable strict set search_path='' as $$
declare v_step numeric;
begin
  if p_die not between 1 and 6 then raise sqlstate '22023' using message='Кубик должен быть d6'; end if;
  select dice_pip_step into v_step from fauxlore.military_battle_parameters where singleton;
  return 1+v_step*(p_die-3.5);
end $$;
revoke all on function fauxlore.military_battle_round_luck(smallint) from public,anon,authenticated;

create or replace function fauxlore.military_battle_matchup(p_attacker text,p_defender text)
returns numeric language sql stable security definer set search_path='' as $$
  select coalesce((select multiplier from fauxlore.military_unit_matchups
    where attacker_archetype=p_attacker and defender_archetype=p_defender),1)
$$;
revoke all on function fauxlore.military_battle_matchup(text,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_assault_penalty(p_province_id integer)
returns numeric language sql stable security definer set search_path='' as $$
  select least(
    (select terrain_penalty_cap from fauxlore.military_battle_parameters where singleton),
    coalesce(sum(r.attacker_penalty),0)
  )
  from fauxlore.provinces p
  left join fauxlore.military_battle_terrain_modifiers r
    on r.archetype='*' and (
      (r.terrain_kind='landform' and r.terrain_value=p.landform) or
      (r.terrain_kind='relief' and r.terrain_value=p.relief)
    )
  where p.id=p_province_id
$$;
revoke all on function fauxlore.military_battle_assault_penalty(integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_local_terrain_multiplier(
  p_landform text,p_relief text,p_archetype text
) returns numeric language sql stable security definer set search_path='' as $$
  select exp(coalesce(sum(ln(r.power_multiplier)),0))
  from fauxlore.military_battle_terrain_modifiers r
  where r.archetype=p_archetype and (
    (r.terrain_kind='landform' and r.terrain_value=p_landform) or
    (r.terrain_kind='relief' and r.terrain_value=p_relief)
  )
$$;
revoke all on function fauxlore.military_battle_local_terrain_multiplier(text,text,text) from public,anon,authenticated;

create or replace function fauxlore.military_battle_weather_multiplier(
  p_province_id integer,p_year integer,p_turn integer
) returns numeric language sql stable security definer set search_path='' as $$
  select case w.weather
    when 'storm' then 0.85 when 'heavy_rain' then 0.90 when 'rain' then 0.97
    when 'snow' then 0.93 when 'mud' then 0.90 when 'heat' then 0.98 when 'wind' then 0.99
    else 1
  end
  from (select 1) one
  left join fauxlore.province_weather w
    on w.province_id=p_province_id and w.year=p_year and w.turn=p_turn
$$;
revoke all on function fauxlore.military_battle_weather_multiplier(integer,integer,integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_effective_controller(p_province_id integer)
returns integer language sql stable security definer set search_path='' as $$
  select coalesce(
    (select c.id from fauxlore.map_categories c join fauxlore.provinces p on p.id=p_province_id
      where c.layer='states' and p.occupation is not null and lower(c.name)=lower(p.occupation) limit 1),
    (select v.category_id from fauxlore.province_values v
      where v.province_id=p_province_id and v.layer='states' limit 1)
  )
$$;
revoke all on function fauxlore.military_battle_effective_controller(integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_contact_formations(
  p_province_id integer,p_domain text
) returns table (formation_id bigint,state_id integer)
language sql stable security definer set search_path='' as $$
  select f.id,f.state_id
  from fauxlore.military_formations f
  where f.active and f.province_id=p_province_id and f.domain=p_domain and f.state_id is not null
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
$$;
revoke all on function fauxlore.military_battle_contact_formations(integer,text) from public,anon,authenticated;

create or replace function fauxlore.military_formation_in_pending_battle(p_formation_id bigint)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(
    select 1 from fauxlore.military_battle_participants p
    join fauxlore.military_battles b on b.id=p.battle_id
    where p.formation_id=p_formation_id and p.side in ('attacker','defender')
      and b.status in ('pending','needs_admin')
  )
$$;
revoke all on function fauxlore.military_formation_in_pending_battle(bigint) from public,anon,authenticated;

create or replace function fauxlore.military_battle_add_participant(
  p_battle_id bigint,p_formation_id bigint,p_side text,p_passenger boolean default false
) returns boolean language plpgsql security definer set search_path='' as $$
declare
  f fauxlore.military_formations;
  v_state_name text;
  v_commander_name text;
  v_inserted boolean;
begin
  if p_side not in ('attacker','defender') then raise sqlstate '22023' using message='Неизвестная сторона сражения'; end if;
  select * into f from fauxlore.military_formations where id=p_formation_id;
  if not found then return false; end if;
  select c.name into v_state_name from fauxlore.map_categories c where c.layer='states' and c.id=f.state_id;
  select l.name into v_commander_name from fauxlore.military_leaders l where l.id=f.leader_id;
  insert into fauxlore.military_battle_participants(
    battle_id,formation_id,state_id,state_name,side,passenger,domain,formation_name,commander_id,commander_name
  ) values(
    p_battle_id,p_formation_id,coalesce(f.state_id,0),coalesce(v_state_name,'—'),p_side,p_passenger,
    f.domain,f.name,f.leader_id,v_commander_name
  ) on conflict (battle_id,formation_id) do nothing;
  v_inserted:=found;
  if v_inserted and not p_passenger then
    update fauxlore.military_orders set status='cancelled',reviewed_at=coalesce(reviewed_at,now())
      where formation_id=p_formation_id and status='pending';
  end if;
  return v_inserted;
end $$;
revoke all on function fauxlore.military_battle_add_participant(bigint,bigint,text,boolean) from public,anon,authenticated;

create or replace function fauxlore.military_battle_sync_contacts(
  p_province_id integer,p_domain text,p_actor_state_id integer default null,p_previous_province_id integer default null
) returns bigint language plpgsql security definer set search_path='' as $$
declare
  b fauxlore.military_battles;
  v_states integer[];
  v_att integer; v_def integer; v_controller integer;
  v_side text; v_battle_id bigint; v_created boolean:=false;
  v_conflict boolean:=false; v_status text; v_prev integer; v_province_name text;
  rec record;
begin
  if p_province_id is null or p_domain not in ('land','naval') then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended('fauxlore:military_battle',0));
  select array_agg(distinct cf.state_id order by cf.state_id) into v_states
    from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf;
  select * into b from fauxlore.military_battles
    where province_id=p_province_id and domain=p_domain and status in ('pending','needs_admin')
    order by id desc limit 1 for update;
  if found then
    if v_states is null or cardinality(v_states)<2 then return b.id; end if;
    select exists(
      select 1 from unnest(v_states) s
      where s not in (b.attacker_state_id,b.defender_state_id)
        and (fauxlore.military_states_at_war(s,b.attacker_state_id) or
             fauxlore.military_states_at_war(s,b.defender_state_id))
    ) into v_conflict;
    v_status:=case when v_conflict then 'needs_admin' else 'pending' end;
    if b.status<>v_status then update fauxlore.military_battles set status=v_status where id=b.id; end if;
    for rec in
      select cf.formation_id,cf.state_id from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
      where cf.state_id in (b.attacker_state_id,b.defender_state_id)
    loop
      v_side:=case when rec.state_id=b.attacker_state_id then 'attacker' else 'defender' end;
      perform fauxlore.military_battle_add_participant(b.id,rec.formation_id,v_side,false);
    end loop;
    return b.id;
  end if;
  if v_states is null or cardinality(v_states)<2 then return null; end if;
  v_controller:=fauxlore.military_battle_effective_controller(p_province_id);
  v_att:=null;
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
  v_status:=case when v_conflict then 'needs_admin' else 'pending' end;
  v_prev:=case when v_att=p_actor_state_id then p_previous_province_id else null end;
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
  v_created:=true;
  for rec in
    select cf.formation_id,cf.state_id from fauxlore.military_battle_contact_formations(p_province_id,p_domain) cf
    where cf.state_id in (v_att,v_def)
  loop
    v_side:=case when rec.state_id=v_att then 'attacker' else 'defender' end;
    perform fauxlore.military_battle_add_participant(v_battle_id,rec.formation_id,v_side,false);
  end loop;
  select p.name into v_province_name from fauxlore.provinces p where p.id=p_province_id;
  if v_created and v_status='pending' then
    insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer,target_battle_id)
    select distinct ast.account_id,'military_battle','Бой за '||v_province_name||' ожидает расчёта',
      'Бой за '||v_province_name||' ожидает автоматического расчёта в конце хода.',
      array[p_province_id],'military',v_battle_id
    from fauxlore.account_states ast
    where ast.layer='states' and ast.state_id in (v_att,v_def);
  end if;
  return v_battle_id;
end $$;
revoke all on function fauxlore.military_battle_sync_contacts(integer,text,integer,integer) from public,anon,authenticated;

create or replace function fauxlore.military_battle_contact_trigger() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if coalesce(current_setting('fauxlore.battle_internal',true),'')='1'
     or coalesce(current_setting('fauxlore.exhaustion_internal',true),'')='1' then return null; end if;
  if TG_OP='INSERT' then
    if NEW.active then perform fauxlore.military_battle_sync_contacts(NEW.province_id,NEW.domain,NEW.state_id,null); end if;
    return null;
  end if;
  if OLD.province_id is distinct from NEW.province_id or OLD.domain is distinct from NEW.domain
     or OLD.state_id is distinct from NEW.state_id or OLD.active is distinct from NEW.active
     or OLD.transported_by is distinct from NEW.transported_by then
    if OLD.active then perform fauxlore.military_battle_sync_contacts(OLD.province_id,OLD.domain,null,null); end if;
    if NEW.active then
      perform fauxlore.military_battle_sync_contacts(
        NEW.province_id,NEW.domain,NEW.state_id,
        case when OLD.domain=NEW.domain and OLD.state_id is not distinct from NEW.state_id then OLD.province_id else null end
      );
    end if;
  end if;
  return null;
end $$;
revoke all on function fauxlore.military_battle_contact_trigger() from public,anon,authenticated;
drop trigger if exists military_battle_contact_formations on fauxlore.military_formations;
create trigger military_battle_contact_formations
  after insert or update of province_id,position_x,position_y,state_id,active,transported_by
  on fauxlore.military_formations for each row execute function fauxlore.military_battle_contact_trigger();

create or replace function fauxlore.military_battle_guard_formations() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if coalesce(current_setting('fauxlore.battle_internal',true),'')='1'
     or coalesce(current_setting('fauxlore.exhaustion_internal',true),'')='1' then
    return case when TG_OP='DELETE' then OLD else NEW end;
  end if;
  if TG_OP in ('UPDATE','DELETE') and fauxlore.military_formation_in_pending_battle(OLD.id) then
    raise sqlstate '55000' using message='Формирование участвует в ожидающем сражении и временно заблокировано';
  end if;
  return case when TG_OP='DELETE' then OLD else NEW end;
end $$;
revoke all on function fauxlore.military_battle_guard_formations() from public,anon,authenticated;
drop trigger if exists military_battle_freeze_formations on fauxlore.military_formations;
create trigger military_battle_freeze_formations before update or delete on fauxlore.military_formations
  for each row execute function fauxlore.military_battle_guard_formations();

create or replace function fauxlore.military_battle_guard_units() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_formation bigint;
begin
  if coalesce(current_setting('fauxlore.battle_internal',true),'')='1'
     or coalesce(current_setting('fauxlore.exhaustion_internal',true),'')='1' then
    return case when TG_OP='DELETE' then OLD else NEW end;
  end if;
  v_formation:=case when TG_OP='DELETE' then OLD.formation_id else NEW.formation_id end;
  if fauxlore.military_formation_in_pending_battle(v_formation) then
    raise sqlstate '55000' using message='Состав формирования заморожен до расчёта сражения';
  end if;
  return case when TG_OP='DELETE' then OLD else NEW end;
end $$;
revoke all on function fauxlore.military_battle_guard_units() from public,anon,authenticated;
drop trigger if exists military_battle_freeze_units on fauxlore.military_formation_units;
create trigger military_battle_freeze_units before insert or update or delete on fauxlore.military_formation_units
  for each row execute function fauxlore.military_battle_guard_units();

create or replace function fauxlore.military_battle_guard_order() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if fauxlore.military_formation_in_pending_battle(NEW.formation_id) then
    raise sqlstate '55000' using message='Нельзя отдать приказ формирования в ожидающем сражении';
  end if;
  return NEW;
end $$;
revoke all on function fauxlore.military_battle_guard_order() from public,anon,authenticated;
drop trigger if exists military_battle_guard_new_order on fauxlore.military_orders;
create trigger military_battle_guard_new_order before insert on fauxlore.military_orders
  for each row execute function fauxlore.military_battle_guard_order();

notify pgrst,'reload schema';
commit;
