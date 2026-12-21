-- Индексы для государственно-ограниченных выборок боёв:
-- активные бои выбранного государства и его история для списка/отчётов.
begin;

create index if not exists military_battles_active_attacker_idx
  on fauxlore.military_battles(attacker_state_id, id desc)
  where status in ('pending','needs_admin');
create index if not exists military_battles_active_defender_idx
  on fauxlore.military_battles(defender_state_id, id desc)
  where status in ('pending','needs_admin');
create index if not exists military_battles_defender_history_idx
  on fauxlore.military_battles(defender_state_id, year desc, turn desc, id desc);

notify pgrst,'reload schema';
commit;
