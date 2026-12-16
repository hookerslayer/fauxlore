-- Проверяет серверный расчёт минимальной ставки колонизации и доступ к снимку
-- модификаторов. Запускается на копии базы: всё выполняется в транзакции с откатом.
begin;

do $test$
declare
  uid uuid;
  judge_uid uuid;
  state_target integer;
  province_id integer;
  cost_mod numeric;
  gold_base integer;
  result jsonb;
  rejected boolean := false;
  error_message text;
begin
  select s.state_id into state_target
    from fauxlore.state_profiles s
   where fauxlore.state_permanent_modifier_total(s.state_id, array['colonization_cost'], null, null) > 0
   order by s.state_id limit 1;
  if state_target is null then raise exception 'Нет государства с модификатором стоимости колонизации'; end if;
  cost_mod := fauxlore.state_permanent_modifier_total(state_target, array['colonization_cost'], null, null);
  gold_base := floor(2400 * greatest(0, 1 + cost_mod))::integer;
  if gold_base <= 2400 then raise exception 'Тест требует минимальную ставку выше 2400'; end if;

  select a.auth_user_id into uid
    from fauxlore.accounts a
    join fauxlore.account_states s on s.account_id = a.id and s.layer = 'states' and s.state_id = state_target
    join auth.identities i on i.user_id = a.auth_user_id and i.provider = 'google'
   where a.auth_user_id is not null and a.role <> 'admin'
   order by a.id limit 1;
  if uid is null then raise exception 'У государства % нет игрока с Google-входом', state_target; end if;
  perform set_config('request.jwt.claim.sub', uid::text, true);

  -- Лимит двух попыток за ход не должен мешать проверке минимальной ставки.
  delete from fauxlore.colonization_attempts a
   using fauxlore.game_calendar g
   where a.state_id = state_target and a.year = g.year and a.turn = g.turn;

  select p.id into province_id from fauxlore.provinces p
   where p.kind = 'land'
     and not exists(select 1 from fauxlore.province_values v where v.province_id = p.id and v.layer = 'states')
     and not exists(select 1 from fauxlore.map_markers m where m.province_id = p.id and m.state_id is null)
     and exists(select 1 from fauxlore.map_adjacency a
                join lateral jsonb_array_elements_text(a.neighbors -> p.id::text) n(value) on true
                join fauxlore.province_values v on v.province_id = n.value::integer and v.layer = 'states' and v.category_id = state_target
                where a.singleton = true)
   order by p.id limit 1;
  if province_id is null then raise exception 'Нет нейтральной соседней провинции у государства %', state_target; end if;

  result := fauxlore.colonization_api('modifiers', state_target,
    jsonb_build_object('province_id', province_id, 'sea', false));
  if coalesce((result ->> 'gold_base')::integer, 0) <> gold_base then
    raise exception 'modifiers вернул gold_base=%, ожидалось %', result ->> 'gold_base', gold_base;
  end if;
  if coalesce((result ->> 'recruits_min')::integer, 0) <> 50 then
    raise exception 'modifiers вернул recruits_min=%', result ->> 'recruits_min';
  end if;
  if coalesce((result ->> 'gold_cost')::integer, 0) <> floor(gold_base * fauxlore.state_cost_multiplier(state_target))::integer then
    raise exception 'modifiers вернул неверный gold_cost=%', result ->> 'gold_cost';
  end if;

  begin
    result := fauxlore.colonization_api('preview', state_target,
      jsonb_build_object('province_id', province_id, 'sea', false, 'gold', 1200, 'recruits', 50, 'route', '[]'::jsonb));
  exception when sqlstate '22023' then
    rejected := true;
    error_message := sqlerrm;
  end;
  if not rejected then raise exception 'preview на ставку ниже минимума не отклонён'; end if;
  if error_message <> format('Минимум для миссии: %s G и 50 рекрутов', gold_base) then
    raise exception 'Неожиданный текст отказа: %', error_message;
  end if;

  result := fauxlore.colonization_api('preview', state_target,
    jsonb_build_object('province_id', province_id, 'sea', false, 'gold', gold_base, 'recruits', 50, 'route', '[]'::jsonb));
  if coalesce((result ->> 'gold_base')::integer, 0) <> gold_base then
    raise exception 'preview вернул gold_base=%, ожидалось %', result ->> 'gold_base', gold_base;
  end if;

  select a.auth_user_id into judge_uid
    from fauxlore.accounts a
    join fauxlore.judge_assignments j on j.judge_id = a.id
    join auth.identities i on i.user_id = a.auth_user_id and i.provider = 'google'
   where a.role = 'player' and a.auth_user_id is not null
   order by a.id limit 1;
  if judge_uid is not null then
    perform set_config('request.jwt.claim.sub', judge_uid::text, true);
    result := fauxlore.admin_modifiers_api('snapshot', '{}'::jsonb);
    if result is null or jsonb_typeof(result -> 'states') <> 'array' then
      raise exception 'Судья не получил снимок государств';
    end if;
  end if;

  select a.auth_user_id into uid
    from fauxlore.accounts a
    join auth.identities i on i.user_id = a.auth_user_id and i.provider = 'google'
   where a.auth_user_id is not null and a.role = 'player'
     and not exists(select 1 from fauxlore.judge_assignments j where j.judge_id = a.id)
   order by a.id limit 1;
  if uid is null then raise exception 'Нет игрока без роли судьи'; end if;
  perform set_config('request.jwt.claim.sub', uid::text, true);
  result := fauxlore.admin_modifiers_api('snapshot', '{}'::jsonb);
  if coalesce(jsonb_array_length(result -> 'states'), -1) <> 0 then
    raise exception 'Игрок без роли судьи получил непустой снимок государств';
  end if;
  if coalesce(jsonb_array_length(result -> 'definitions'), -1) <> 0 then
    raise exception 'Игрок без роли судьи получил каталог модификаторов';
  end if;

  raise notice 'Colonization gold base and judge snapshot checks passed';
end $test$;

rollback;
