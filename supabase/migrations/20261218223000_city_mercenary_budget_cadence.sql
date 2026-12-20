-- Бюджет городских наёмников не пересчитывается тяжёлым финансовым прогнозом
-- на каждом ходе: достаточно раза в восемь ходов, а лимит рекрутов
-- обновляется дешёвым state_recruitment каждый ход.

create or replace function fauxlore.city_mercenary_ensure_state_budget(
  target_state integer,year_value integer,turn_value integer
) returns jsonb
language plpgsql security definer set search_path=''
as $$
declare
  budget_row fauxlore.city_mercenary_state_budget;
  recruit_limit_value integer;
begin
  select * into budget_row from fauxlore.city_mercenary_state_budget
    where state_id=target_state for update;
  if not found or budget_row.refreshed_turn is null
     or turn_value-budget_row.refreshed_turn>=8 then
    return fauxlore.city_mercenary_refresh_state_budget(target_state);
  end if;
  recruit_limit_value:=greatest(0,coalesce((fauxlore.state_recruitment(target_state)->>'recruit_limit')::integer,0));
  update fauxlore.city_mercenary_state_budget
    set recruit_limit=recruit_limit_value
    where state_id=target_state;
  return jsonb_build_object('cached',true,'capacity_limit',budget_row.capacity_limit,
    'ordinary_income',budget_row.ordinary_income,'ordinary_expense',budget_row.ordinary_expense,
    'free_income',budget_row.free_income,'recruit_limit',recruit_limit_value);
end
$$;

do $patch$
declare
  definition text;
  patched text;
begin
  definition:=pg_get_functiondef('fauxlore.city_mercenary_finish_turn_before()'::regprocedure);
  if position('city_mercenary_ensure_state_budget' in definition)=0 then
    patched:=replace(definition,
      $old$perform fauxlore.city_mercenary_refresh_state_budget(state_row.state_id);$old$,
      $new$perform fauxlore.city_mercenary_ensure_state_budget(state_row.state_id,old.year,old.turn);$new$);
    if patched=definition then
      raise exception 'Не найден вызов refresh_state_budget в city_mercenary_finish_turn_before';
    end if;
    execute patched;
  end if;
end
$patch$;

revoke all on function fauxlore.city_mercenary_ensure_state_budget(integer,integer,integer) from public,anon,authenticated;
