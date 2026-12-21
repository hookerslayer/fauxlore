-- Боевые профили частей, взаимодействие архетипов и поправки местности.
-- Это данные одного серверного расчёта; клиент их не пересчитывает.
begin;

create table if not exists fauxlore.military_unit_combat_profiles (
  unit_id bigint primary key references fauxlore.military_unit_catalog(id) on delete cascade,
  archetype text not null check (archetype in (
    'melee_infantry','missile_infantry','cavalry','field_artillery',
    'warship','siege_train','logistics'
  )),
  power numeric(12,4) not null check (power >= 0),
  loss_weight numeric(12,4) not null check (loss_weight >= 0),
  anti_cavalry_bonus numeric(8,4) not null default 0 check (anti_cavalry_bonus between 0 and 1),
  coastal_bonus numeric(8,4) not null default 0 check (coastal_bonus between 0 and 2),
  updated_at timestamptz not null default now()
);

create table if not exists fauxlore.military_unit_matchups (
  attacker_archetype text not null check (attacker_archetype in (
    'melee_infantry','missile_infantry','cavalry','field_artillery'
  )),
  defender_archetype text not null check (defender_archetype in (
    'melee_infantry','missile_infantry','cavalry','field_artillery'
  )),
  multiplier numeric(10,4) not null check (multiplier > 0),
  primary key (attacker_archetype, defender_archetype)
);

create table if not exists fauxlore.military_battle_terrain_modifiers (
  terrain_kind text not null check (terrain_kind in ('landform','relief')),
  terrain_value text not null,
  archetype text not null,
  attacker_penalty numeric(8,4) not null default 0 check (attacker_penalty between 0 and 1),
  power_multiplier numeric(10,4) not null default 1 check (power_multiplier > 0),
  primary key (terrain_kind, terrain_value, archetype)
);

insert into fauxlore.military_unit_combat_profiles(unit_id,archetype,power,loss_weight,anti_cavalry_bonus,coastal_bonus)
select u.id,v.archetype,v.power,v.loss_weight,v.anti_cavalry_bonus,v.coastal_bonus
from (values
  ('Копейщик','melee_infantry',1.00,1.00,0.10,0),
  ('Сержант','melee_infantry',1.15,1.00,0,0),
  ('Пикинёр','melee_infantry',1.20,1.00,0.10,0),
  ('Лучник','missile_infantry',1.05,1.00,0,0),
  ('Арбалетчик','missile_infantry',1.20,1.00,0,0),
  ('Пищальник','missile_infantry',1.35,1.00,0,0),
  ('Всадник','cavalry',1.40,1.00,0,0),
  ('Конный сержант','cavalry',1.65,1.00,0,0),
  ('Конный лучник','cavalry',1.45,1.00,0,0),
  ('Рыцарь','cavalry',1.90,1.00,0,0),
  ('Маркитант','logistics',0,0,0,0),
  ('Когг','warship',1.00,1.00,0,0),
  ('Неф','warship',2.00,1.00,0,0),
  ('Галера','warship',1.50,1.00,0,0.25),
  ('Галеас','warship',2.80,1.00,0,0.10),
  ('Требушет','siege_train',0,0,0,0),
  ('Кулеврина','field_artillery',3.00,1.00,0,0),
  ('Лафетное орудие','field_artillery',4.00,1.00,0,0),
  ('Бомбарда','field_artillery',5.00,1.00,0,0),
  ('Таран','siege_train',0,0,0,0),
  ('Осадная башня','siege_train',0,0,0,0)
) v(name,archetype,power,loss_weight,anti_cavalry_bonus,coastal_bonus)
join fauxlore.military_unit_catalog u on u.name=v.name and u.state_id is null
on conflict (unit_id) do nothing;

insert into fauxlore.military_unit_matchups(attacker_archetype,defender_archetype,multiplier) values
  ('melee_infantry','melee_infantry',1.00),
  ('melee_infantry','missile_infantry',1.15),
  ('melee_infantry','cavalry',1.30),
  ('melee_infantry','field_artillery',1.10),
  ('missile_infantry','melee_infantry',1.20),
  ('missile_infantry','missile_infantry',1.00),
  ('missile_infantry','cavalry',0.85),
  ('missile_infantry','field_artillery',1.10),
  ('cavalry','melee_infantry',0.75),
  ('cavalry','missile_infantry',1.35),
  ('cavalry','cavalry',1.00),
  ('cavalry','field_artillery',1.50),
  ('field_artillery','melee_infantry',1.15),
  ('field_artillery','missile_infantry',1.20),
  ('field_artillery','cavalry',0.90),
  ('field_artillery','field_artillery',1.00)
on conflict (attacker_archetype,defender_archetype) do nothing;

-- Строка с archetype='*' задаёт общий штраф штурма позиции; остальные
-- строки задают локальный множитель вклада архетипа для обеих сторон.
insert into fauxlore.military_battle_terrain_modifiers(terrain_kind,terrain_value,archetype,attacker_penalty,power_multiplier) values
  ('landform','none','*',0,1),
  ('landform','forest','*',0.10,1),
  ('landform','marsh','*',0.20,1),
  ('landform','ephemeral_wastes','*',0.05,1),
  ('relief','plains','*',0,1),
  ('relief','hills','*',0.05,1),
  ('relief','mountains','*',0.15,1),
  ('relief','high_mountains','*',0.25,1),
  ('landform','forest','cavalry',0,0.75),
  ('landform','forest','field_artillery',0,0.80),
  ('landform','marsh','cavalry',0,0.65),
  ('landform','marsh','field_artillery',0,0.70),
  ('landform','marsh','melee_infantry',0,0.90),
  ('landform','marsh','missile_infantry',0,0.90),
  ('relief','hills','cavalry',0,0.90),
  ('relief','hills','field_artillery',0,0.95),
  ('relief','mountains','cavalry',0,0.80),
  ('relief','mountains','field_artillery',0,0.85),
  ('relief','mountains','melee_infantry',0,0.95),
  ('relief','high_mountains','cavalry',0,0.65),
  ('relief','high_mountains','field_artillery',0,0.75),
  ('relief','high_mountains','melee_infantry',0,0.90),
  ('relief','high_mountains','missile_infantry',0,0.90)
on conflict (terrain_kind,terrain_value,archetype) do nothing;

alter table fauxlore.military_unit_combat_profiles enable row level security;
alter table fauxlore.military_unit_matchups enable row level security;
alter table fauxlore.military_battle_terrain_modifiers enable row level security;
revoke all on fauxlore.military_unit_combat_profiles,fauxlore.military_unit_matchups,
  fauxlore.military_battle_terrain_modifiers from public,anon,authenticated;

notify pgrst,'reload schema';
commit;
