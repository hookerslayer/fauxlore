-- Guardrails for state-scoped military queries and the permanent-modifier cache.
begin;
do $check$
declare
  admin_uid uuid;
  sample_state integer;
  total_land integer;
  result jsonb;
  definition text;
  revision_before text;
  revision_after text;
  cache_revision text;
begin
  if to_regclass('fauxlore.state_permanent_modifier_cache') is null then
    raise exception 'Permanent-modifier cache table is missing';
  end if;

  select auth_user_id into admin_uid
  from fauxlore.accounts
  where role='admin' and auth_user_id is not null
  order by id limit 1;
  if admin_uid is null then
    raise exception 'No admin account for military snapshot contract check';
  end if;

  -- Prefer the state that had a local control modifier: this is the path that
  -- used to expand the military snapshot to every land province on the map.
  select state_id into sample_state
  from fauxlore.admin_modifier_assignments
  where modifier_key='control_modifier_pp'
    and target_scope in ('province','capital','cities','regions','race','religion','marker')
  order by state_id limit 1;
  if sample_state is null then
    select state_id into sample_state
    from fauxlore.state_profiles
    order by state_id limit 1;
  end if;

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',admin_uid,'role','authenticated')::text,true);
  result:=public.military_api('snapshot',sample_state,'{}'::jsonb);
  if not (result ? 'provinces') then
    raise exception 'Military snapshot has no provinces block';
  end if;

  select count(*) into total_land from fauxlore.provinces where kind='land';
  if jsonb_array_length(result->'provinces') >= total_land then
    raise exception 'Military snapshot returns all land provinces: % >= %',
      jsonb_array_length(result->'provinces'), total_land;
  end if;

  definition:=pg_get_functiondef('public.military_api(text,integer,jsonb)'::regprocedure);
  if position('is_admin and p.kind=''land''' in definition)>0 then
    raise exception 'military_api still expands all land provinces for an administrator';
  end if;

  definition:=pg_get_functiondef('fauxlore.state_permanent_modifiers(integer)'::regprocedure);
  if position('state_permanent_modifier_cache' in definition)=0 then
    raise exception 'state_permanent_modifiers does not use the modifier cache';
  end if;
  definition:=pg_get_functiondef('fauxlore.state_permanent_modifiers_base(integer)'::regprocedure);
  if position('state_permanent_modifier_cache' in definition)=0 then
    raise exception 'state_permanent_modifiers_base does not use the modifier cache';
  end if;

  perform fauxlore.state_permanent_modifiers(sample_state);
  select value_json#>>'{}' into revision_before
  from fauxlore._settings where key='live_revision';
  update fauxlore.permanent_modifier_definitions
    set value=value
    where ctid=(select ctid from fauxlore.permanent_modifier_definitions order by ctid limit 1);
  select value_json#>>'{}' into revision_after
  from fauxlore._settings where key='live_revision';
  if revision_after=revision_before then
    raise exception 'Modifier dependency change did not bump live_revision';
  end if;

  perform fauxlore.state_permanent_modifiers(sample_state);
  select revision into cache_revision
  from fauxlore.state_permanent_modifier_cache
  where state_id=sample_state;
  if cache_revision is distinct from (
    select (r->>'data_revision')||':'||(r->>'live_revision') from fauxlore.map_revision() r
  ) then
    raise exception 'Modifier cache revision was not refreshed: %', cache_revision;
  end if;

  raise notice 'State scope and modifier cache contract passed';
end $check$;
rollback;
