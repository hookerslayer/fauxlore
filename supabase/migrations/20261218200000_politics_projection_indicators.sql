-- state_politics_projection уже считает state_indicators, но возвращал только derived/
-- system_effects. Отдаём indicators из того же вызова, чтобы snapshot не делал
-- второй тяжёлый state_indicators для вкладки «Политика»/«Обзор».

do $do$
declare
  def text;
begin
  def := pg_get_functiondef('fauxlore.state_politics_projection(integer)'::regprocedure);
  if position(E'''system_effects'', system_effects\n  );' in def) = 0 then
    raise exception 'state_politics_projection: не найден ожидаемый return';
  end if;
  def := replace(def,
    E'''system_effects'', system_effects\n  );',
    E'''system_effects'', system_effects,\n    ''indicators'', ind\n  );');
  execute def;
end $do$;
