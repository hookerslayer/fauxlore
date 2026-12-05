begin;
create table if not exists fauxlore.siege_campaigns (
  id bigint generated always as identity primary key,
  province_id integer not null references fauxlore.provinces(id) on delete cascade,
  marker_id bigint,
  attacker_state_id integer not null,
  defender_state_id integer,
  attacker_formation_ids bigint[] not null default '{}',
  defender_units jsonb not null default '[]'::jsonb,
  fort_level smallint not null default 0 check (fort_level between 0 and 4),
  start_year integer not null,
  start_turn integer not null,
  month_index smallint not null default 1 check (month_index between 1 and 12),
  attack_morale numeric(6,2) not null default 100,
  defense_morale numeric(6,2) not null default 100,
  attack_supply numeric(6,2) not null default 100,
  defense_supply numeric(6,2) not null default 100,
  breaches smallint not null default 0 check (breaches between 0 and 3),
  gates_broken boolean not null default false,
  status text not null default 'active' check (status in ('active','assault','captured','repelled')),
  judge_approved boolean not null default false,
  created_at timestamp with time zone not null default now(),
  updated_at timestamp with time zone not null default now()
);
create unique index if not exists siege_one_active_per_province on fauxlore.siege_campaigns(province_id) where status in ('active','assault');
create index if not exists siege_attacker_idx on fauxlore.siege_campaigns(attacker_state_id,status);

create table if not exists fauxlore.siege_months (
  id bigint generated always as identity primary key,
  siege_id bigint not null references fauxlore.siege_campaigns(id) on delete cascade,
  month_index smallint not null check (month_index between 1 and 12),
  attacker_action text,
  defender_action text,
  event_roll smallint,
  morale_roll smallint,
  attack_loss numeric(6,2) not null default 0,
  defense_loss numeric(6,2) not null default 0,
  judge_approved boolean not null default false,
  details jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now(),
  unique(siege_id,month_index)
);

create table if not exists fauxlore.siege_log (
  id bigint generated always as identity primary key,
  siege_id bigint not null references fauxlore.siege_campaigns(id) on delete cascade,
  month_index smallint not null check (month_index between 1 and 12),
  actor text not null,
  kind text not null,
  message text not null,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now()
);
create index if not exists siege_log_siege_idx on fauxlore.siege_log(siege_id,id);

alter table fauxlore.siege_campaigns enable row level security;
alter table fauxlore.siege_months enable row level security;
alter table fauxlore.siege_log enable row level security;
revoke all on fauxlore.siege_campaigns,fauxlore.siege_months,fauxlore.siege_log from public,anon,authenticated;
notify pgrst,'reload schema';
commit;
