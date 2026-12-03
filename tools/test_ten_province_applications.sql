-- New applications require ten provinces; historical applications may keep five.
begin;

do $check$
declare
  definition text;
  constraint_definition text;
  bad integer;
begin
  select pg_get_constraintdef(oid) into constraint_definition
  from pg_constraint
  where conrelid='fauxlore.state_applications'::regclass
    and conname='state_applications_province_ids_check';
  if constraint_definition is null or position('10' in constraint_definition)=0 then
    raise exception 'Application province constraint does not allow ten';
  end if;

  definition:=pg_get_functiondef('fauxlore.registration_api(text,text,jsonb,uuid)'::regprocedure);
  if position('jsonb_array_length(body->''province_ids'')<>10' in definition)=0 then
    raise exception 'Registration API does not require ten provinces';
  end if;
  if position('distinct_count<>10' in definition)=0 then
    raise exception 'Registration API does not require ten unique provinces';
  end if;
  if position('Выберите ровно десять провинций' in definition)=0 then
    raise exception 'Registration API message was not updated';
  end if;

  definition:=pg_get_functiondef('fauxlore.validate_state_application_connectivity()'::regprocedure);
  if position('reached_count<>10' in definition)=0 then
    raise exception 'Application connectivity does not check ten provinces';
  end if;

  select count(*) into bad
  from fauxlore.state_applications
  where status='Принято' and cardinality(province_ids)<>5;
  if bad>0 then raise exception 'Historical accepted applications changed: %', bad; end if;

  raise notice 'Ten-province application checks passed';
end $check$;

rollback;
