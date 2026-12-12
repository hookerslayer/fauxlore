-- 2026.12.12: приказы нейтральных армий (state_id is null).
alter table fauxlore.military_orders alter column state_id drop not null;
notify pgrst,'reload schema';
