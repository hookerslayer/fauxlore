-- Этап 1: схема и теневые данные для трёх ячеек ресурсов и новых типов.
-- Живые механики пока не переключаются: province_type, слой resources и
-- economy_parameters остаются прежними до этапа 2, иначе производство и
-- торговля сломаются раньше, чем код научится читать новые таблицы.

create table if not exists fauxlore.province_type_rules(
  province_type text primary key,
  control_cap smallint not null check (control_cap between 0 and 100),
  dev_limit_weight numeric not null check (dev_limit_weight between 0 and 1),
  slot1_factor numeric not null check (slot1_factor between 0 and 1),
  slot2_factor numeric not null check (slot2_factor between 0 and 1),
  slot3_factor numeric not null check (slot3_factor between 0 and 1),
  tax_efficiency numeric not null check (tax_efficiency between 0 and 1),
  population_growth_bonus numeric not null,
  auto_development numeric not null default 0,
  max_development integer,
  city_slot boolean not null default false,
  rural_share numeric not null,
  urban_share numeric not null
);
alter table fauxlore.province_type_rules enable row level security;
revoke all on fauxlore.province_type_rules from public,anon,authenticated;

insert into fauxlore.province_type_rules
  (province_type,control_cap,dev_limit_weight,slot1_factor,slot2_factor,slot3_factor,tax_efficiency,
   population_growth_bonus,auto_development,max_development,city_slot,rural_share,urban_share)
values
  ('Колония',10,0,.5,0,0,0,.30,0,null,false,1,0),
  ('Поселение',20,.5,1,0,0,.30,.30,1,125,false,1,0),
  ('Городок',50,.75,1,.35,0,.50,.10,.5,150,false,.8,.2),
  ('Город',100,1,1,.35,.1,.65,-.10,0,null,true,.65,.35),
  ('Столица',100,0,1,.35,.1,.70,0,0,null,true,.5,.5)
on conflict(province_type) do update set
  control_cap=excluded.control_cap,dev_limit_weight=excluded.dev_limit_weight,
  slot1_factor=excluded.slot1_factor,slot2_factor=excluded.slot2_factor,slot3_factor=excluded.slot3_factor,
  tax_efficiency=excluded.tax_efficiency,population_growth_bonus=excluded.population_growth_bonus,
  auto_development=excluded.auto_development,max_development=excluded.max_development,
  city_slot=excluded.city_slot,rural_share=excluded.rural_share,urban_share=excluded.urban_share;

create table if not exists fauxlore.province_resources_slot(
  province_id integer not null references fauxlore.provinces(id) on delete cascade,
  slot smallint not null check (slot between 1 and 3),
  resource_id integer not null,
  primary key(province_id,slot)
);
alter table fauxlore.province_resources_slot enable row level security;
revoke all on fauxlore.province_resources_slot from public,anon,authenticated;

create table if not exists fauxlore.province_resource_region(
  province_id integer primary key references fauxlore.provinces(id) on delete cascade,
  region_id smallint not null check (region_id between 0 and 5)
);
alter table fauxlore.province_resource_region enable row level security;
revoke all on fauxlore.province_resource_region from public,anon,authenticated;

create table if not exists fauxlore.resource_region_profile(
  region_id smallint not null check (region_id between 1 and 5),
  resource_id integer not null,
  multiplier numeric not null check (multiplier >= 0),
  primary key(region_id,resource_id)
);
alter table fauxlore.resource_region_profile enable row level security;
revoke all on fauxlore.resource_region_profile from public,anon,authenticated;

-- Предложение типов для этапа 2: миграция не меняет province_type сразу.
create table if not exists fauxlore.province_type_proposal(
  province_id integer primary key references fauxlore.provinces(id) on delete cascade,
  province_type text not null references fauxlore.province_type_rules(province_type)
);
alter table fauxlore.province_type_proposal enable row level security;
revoke all on fauxlore.province_type_proposal from public,anon,authenticated;

-- Профили регионов: 2 визитных (2.5) и 2 подавленных (0) ресурса на регион.
insert into fauxlore.resource_region_profile(region_id,resource_id,multiplier)
select v.region_id,c.id,v.multiplier
from (values
  (1,'Металлы',2.5),(1,'Мех',2.5),(1,'Сахар',0),(1,'Чай',0),
  (2,'Сахар',2.5),(2,'Кофе',2.5),(2,'Металлы',0),(2,'Мех',0),
  (3,'Мех',2.5),(3,'Красители',2.5),(3,'Сахар',0),(3,'Чай',0),
  (4,'Хлопок',2.5),(4,'Красители',2.5),(4,'Металлы',0),(4,'Соль',0),
  (5,'Металлы',2.5),(5,'Соль',2.5),(5,'Хлопок',0),(5,'Сахар',0)
) as v(region_id,resource_name,multiplier)
join fauxlore.map_categories c on c.layer='resources' and c.name=v.resource_name
on conflict(region_id,resource_id) do update set multiplier=excluded.multiplier;

notify pgrst,'reload schema';
