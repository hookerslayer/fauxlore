-- Break the remaining recursive path through effective_province_control.
-- Base resource balances must not read permanent modifiers that themselves
-- depend on resource balance status.
do $migration$
declare
  definition text;
begin
  definition := pg_get_functiondef('fauxlore.effective_province_control(integer,integer)'::regprocedure);
  definition := replace(definition,
    'FUNCTION fauxlore.effective_province_control(',
    'FUNCTION fauxlore.effective_province_control_base(');
  definition := replace(definition,
    'fauxlore.state_permanent_modifier_total(',
    'fauxlore.state_permanent_modifier_total_base(');
  execute definition;

  definition := pg_get_functiondef('fauxlore.province_slot_output_base(integer)'::regprocedure);
  definition := replace(definition,
    'fauxlore.effective_province_control(',
    'fauxlore.effective_province_control_base(');
  execute definition;
end
$migration$;

revoke all on function fauxlore.effective_province_control_base(integer,integer) from public,anon,authenticated;

notify pgrst,'reload schema';
