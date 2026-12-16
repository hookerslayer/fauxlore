-- Проверяет: вердикт по посту выносится государству автора поста, а не выбранному вручную,
-- черновик вердикта сохраняется и удаляется после публикации; старый mass-API также
-- привязывает вердикт к государству автора. Запускается в транзакции с откатом.
begin;

do $test$
declare
  v_admin_id bigint; v_admin_uid uuid;
  v_player_author bigint; v_player_state integer;
  v_post bigint; v_post2 bigint; v_post3 bigint;
  v_other_state integer;
  v_created jsonb; v_draft jsonb; v_list_item jsonb;
  v_saved_state integer; v_saved2 integer; v_draft_count integer;
  v_blocked boolean := false;
  v_error text;
begin
  select a.id, a.auth_user_id into v_admin_id, v_admin_uid
    from fauxlore.accounts a
    join auth.identities i on i.user_id = a.auth_user_id and i.provider = 'google'
    join auth.users u on u.id = a.auth_user_id and u.email_confirmed_at is not null
   where a.role = 'admin' and a.auth_user_id is not null
     and coalesce(i.identity_data->>'email_verified', '') = 'true'
     and lower(a.email) = lower(u.email)
   order by a.id limit 1;
  if v_admin_uid is null then raise exception 'Не найден администратор с подтверждённым Google-входом'; end if;

  select s.id, s.state_id into v_player_author, v_player_state
    from (select a.id, st.state_id
            from fauxlore.account_states st
            join fauxlore.accounts a on a.id = st.account_id
           where st.layer = 'states' and a.role = 'player'
           order by a.id, st.state_id limit 1) s;
  if v_player_state is null then raise exception 'Не найдено государство игрока для теста'; end if;

  insert into fauxlore.wall_posts(account_id, state_id, body)
    values (v_player_author, v_player_state, 'Тестовый пост для проверки вердикта') returning id into v_post;
  insert into fauxlore.wall_posts(account_id, state_id, body)
    values (v_player_author, v_player_state, 'Второй тестовый пост для проверки вердикта') returning id into v_post2;
  insert into fauxlore.wall_posts(account_id, state_id, body)
    values (v_admin_id, null, 'Тестовый пост администратора без государства') returning id into v_post3;

  select c.id into v_other_state
    from fauxlore.map_categories c
   where c.layer = 'states' and c.id <> v_player_state
   order by c.id limit 1;
  if v_other_state is null then raise exception 'Нет второго государства для проверки'; end if;

  perform set_config('request.jwt.claim.sub', v_admin_uid::text, true);

  -- 1. Список отдаёт state_id поста; администратор может вынести вердикт.
  select p into v_list_item
    from jsonb_array_elements(fauxlore.wall_api('list', jsonb_build_object('filter','state','state_key','s:'||v_player_state,'limit',1000))) p
   where (p->>'id')::bigint = v_post;
  if v_list_item is null or (v_list_item->>'state_id')::integer <> v_player_state then
    raise exception 'Список не отдал государство поста: %', v_list_item; end if;
  if coalesce((v_list_item->>'can_verdict')::boolean, false) is not true then
    raise exception 'Администратор не может вынести вердикт по посту'; end if;

  -- 2. Черновик сохраняется и читается.
  perform fauxlore.wall_api('save_verdict_draft', jsonb_build_object(
    'post_id', v_post, 'body', 'Черновик вердикта', 'treasury_expense', 0, 'prestige_expense', 0,
    'modifiers', jsonb_build_array(jsonb_build_object('choice','1','value','50','scope','state','target','','duration','','search',''))));
  v_draft := fauxlore.wall_api('get_verdict_draft', jsonb_build_object('post_id', v_post));
  if coalesce(v_draft->>'body', '') <> 'Черновик вердикта' or jsonb_array_length(coalesce(v_draft->'modifiers', '[]'::jsonb)) <> 1 then
    raise exception 'Черновик не сохранён: %', v_draft; end if;

  -- 3. Вердикт всегда относится к государству автора поста, даже если в payload передан другой state_id.
  v_created := fauxlore.wall_api('verdict', jsonb_build_object('post_id', v_post, 'state_id', v_other_state,
    'body', 'Проверочный вердикт', 'treasury_expense', 0, 'prestige_expense', 0, 'modifiers', '[]'::jsonb));
  select state_id into v_saved_state from fauxlore.wall_verdicts where post_id = v_post;
  if v_saved_state is distinct from v_player_state then raise exception 'Вердикт сохранён не государству автора: %', v_saved_state; end if;
  if (v_created->>'state_id')::integer <> v_player_state then raise exception 'Ответ API вернул чужое государство: %', v_created; end if;
  select count(*) into v_draft_count from fauxlore.wall_verdict_drafts where post_id = v_post;
  if v_draft_count <> 0 then raise exception 'Черновик не удалён после вердикта'; end if;

  -- 4. Старый mass-API тоже выносит вердикт государству автора.
  perform fauxlore.wall_verdict_many(jsonb_build_object('post_id', v_post2, 'state_ids', jsonb_build_array(v_other_state),
    'body', 'Проверочный вердикт', 'treasury_expense', 0, 'prestige_expense', 0, 'modifiers', '[]'::jsonb));
  select state_id into v_saved2 from fauxlore.wall_verdicts where post_id = v_post2;
  if v_saved2 is distinct from v_player_state then raise exception 'wall_verdict_many сохранил не государство автора: %', v_saved2; end if;

  -- 5. Пост без государства вердикт не получает.
  begin
    perform fauxlore.wall_api('verdict', jsonb_build_object('post_id', v_post3, 'body', 'Вердикт без государства',
      'treasury_expense', 0, 'prestige_expense', 0, 'modifiers', '[]'::jsonb));
  exception when sqlstate '22023' then
    get stacked diagnostics v_error = message_text;
    if v_error <> 'У поста нет государства для вердикта' then raise exception 'Неожиданная ошибка: %', v_error; end if;
    v_blocked := true;
  end;
  if not v_blocked then raise exception 'Вердикт по посту без государства не отклонён'; end if;

  raise notice 'Wall verdict state and draft checks passed';
end $test$;

rollback;
