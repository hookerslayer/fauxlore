begin;
alter table fauxlore.siege_campaigns add column if not exists reserved_prestige numeric(14,2) not null default 0;
alter table fauxlore.siege_campaigns add column if not exists reserved_gold numeric(14,2) not null default 0;
alter table fauxlore.siege_campaigns add column if not exists spent_prestige numeric(14,2) not null default 0;
alter table fauxlore.siege_campaigns add column if not exists spent_gold numeric(14,2) not null default 0;

create or replace function fauxlore.siege_action_cost(action_name text,fort_level integer)
returns table(prestige numeric,gold numeric) language sql immutable set search_path='' as $fn$
  select case
    when action_name in ('Начать подкоп') and coalesce(fort_level,0)>=3 then 8::numeric
    when action_name in ('Начать подкоп') then 4::numeric
    when action_name in ('Зажечь стены') then 2::numeric
    when action_name in ('Отравить источники воды') then 3::numeric
    when action_name in ('Ограбить местных') then 6::numeric
    when action_name in ('Выжигание окрестностей') then 8::numeric
    else 0::numeric end,
  case
    when action_name='Укрепить лагерь' then 5000::numeric
    when action_name='Начать подкоп' and coalesce(fort_level,0)>=3 then 6000::numeric
    when action_name='Начать подкоп' then 2000::numeric
    else 0::numeric end
$fn$;
notify pgrst,'reload schema';
commit;
