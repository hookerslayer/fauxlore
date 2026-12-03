-- Base resource balance also needs a base crime/corruption rate calculation.
do $migration$
declare
  definition text;
begin
  definition := pg_get_functiondef('fauxlore.effective_social_rate(integer,text,numeric)'::regprocedure);
  definition := replace(definition,
    'FUNCTION fauxlore.effective_social_rate(',
    'FUNCTION fauxlore.effective_social_rate_base(');
  definition := replace(definition,
    'fauxlore.state_permanent_modifier_total(',
    'fauxlore.state_permanent_modifier_total_base(');
  execute definition;

  definition := pg_get_functiondef('fauxlore.province_slot_output_base(integer)'::regprocedure);
  definition := replace(definition,
    'fauxlore.effective_social_rate(',
    'fauxlore.effective_social_rate_base(');
  execute definition;
end
$migration$;

revoke all on function fauxlore.effective_social_rate_base(integer,text,numeric) from public,anon,authenticated;

notify pgrst,'reload schema';
