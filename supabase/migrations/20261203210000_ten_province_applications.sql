-- New player states choose ten provinces. Historical accepted applications keep
-- their five provinces, so the database constraint accepts 5 or 10; the
-- registration RPC requires exactly ten for every new application.
alter table fauxlore.state_applications
  drop constraint if exists state_applications_province_ids_check;
alter table fauxlore.state_applications
  add constraint state_applications_province_ids_check
  check (cardinality(province_ids) in (5,10));

do $migration$
declare
  definition text;
begin
  definition := pg_get_functiondef('fauxlore.registration_api(text,text,jsonb,uuid)'::regprocedure);
  definition := replace(definition,
    'jsonb_array_length(body->''province_ids'')<>5',
    'jsonb_array_length(body->''province_ids'')<>10');
  definition := replace(definition, 'distinct_count<>5', 'distinct_count<>10');
  definition := replace(definition,
    'and p.kind=''land'')<>5',
    'and p.kind=''land'')<>10');
  definition := replace(definition,
    'v.layer=''trade'')<>5',
    'v.layer=''trade'')<>10');
  definition := replace(definition,
    'Выберите ровно пять провинций',
    'Выберите ровно десять провинций');
  definition := replace(definition,
    'Столица должна находиться в одной из пяти выбранных провинций',
    'Столица должна находиться в одной из десяти выбранных провинций');
  execute definition;

  definition := pg_get_functiondef('fauxlore.validate_state_application_connectivity()'::regprocedure);
  definition := replace(definition, 'reached_count<>5', 'reached_count<>10');
  definition := replace(definition,
    'Пять провинций должны соседствовать напрямую или через одну морскую провинцию',
    'Десять провинций должны соседствовать напрямую или через одну морскую провинцию');
  execute definition;
end
$migration$;

notify pgrst,'reload schema';
