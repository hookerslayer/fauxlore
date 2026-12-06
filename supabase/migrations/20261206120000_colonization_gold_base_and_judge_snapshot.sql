-- Минимальная ставка колонизации зависит от модификатора `colonization_cost`
-- («Металлы» и т.п.), поэтому клиент не должен угадывать её сам: сервер отдаёт
-- `gold_base` вместе с модификаторами куба.
-- Игрок без роли судьи получает пустой снимок модификаторов вместо 403:
-- проверка доступа при загрузке страницы не должна выглядеть ошибкой в консоли.

do $migration$
declare
  definition text;
  old_marker text;
  new_marker text;
begin
  definition := pg_get_functiondef('fauxlore.colonization_api(text,integer,jsonb)'::regprocedure);
  old_marker := $old$return jsonb_build_object('modifiers',fauxlore.colonization_dice_modifiers(state_key,target_key,gold_bonus,recruit_bonus,0));$old$;
  if position(old_marker in definition) = 0 then
    raise exception 'Colonization modifiers return marker not found';
  end if;
  new_marker := $new$return jsonb_build_object('modifiers',fauxlore.colonization_dice_modifiers(state_key,target_key,gold_bonus,recruit_bonus,0),
      'gold_base',gold_base,'gold_cost',floor(gold_base*fauxlore.state_cost_multiplier(state_key)),
      'recruits_min',50,'sea',sea_value);$new$;
  definition := replace(definition, old_marker, new_marker);
  execute definition;
end
$migration$;

do $migration$
declare
  definition text;
  old_marker text;
  new_marker text;
begin
  definition := pg_get_functiondef('fauxlore.admin_modifiers_api(text,jsonb)'::regprocedure);
  old_marker := $old$if not exists(select 1 from fauxlore.judge_assignments where judge_id=actor.id) then raise sqlstate '42501' using message='Нет прав судьи'; end if;$old$;
  if position(old_marker in definition) = 0 then
    raise exception 'Judge access marker not found';
  end if;
  new_marker := $new$if not exists(select 1 from fauxlore.judge_assignments where judge_id=actor.id) then
      if action='snapshot' then
        return jsonb_build_object('states','[]'::jsonb,'ports','[]'::jsonb,'groups','[]'::jsonb,
          'provinces','[]'::jsonb,'definitions','[]'::jsonb,'assigned','[]'::jsonb);
      end if;
      raise sqlstate '42501' using message='Нет прав судьи';
    end if;$new$;
  definition := replace(definition, old_marker, new_marker);
  execute definition;
end
$migration$;

notify pgrst, 'reload schema';
