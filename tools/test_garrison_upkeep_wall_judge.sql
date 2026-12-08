-- Проверяет удвоенное содержание укреплений и портов, надбавку за
-- недозаполненный гарнизон региона, Судью в постах Стены и престиж в снимке.
-- Запускается на копии базы: всё выполняется в транзакции с откатом.
begin;

do $test$
declare
  v_province integer; v_state integer; v_capacity integer; v_units integer;
  v_region numeric; v_city numeric; v_filled numeric; v_troops numeric;
  v_port_state integer; v_ports integer; v_port_upkeep numeric; v_expected numeric;
  v_author integer; v_judge_name text; v_judge_is_admin boolean; v_post_id bigint;
  v_plain_author integer; v_admin_name text;
  v_snapshot jsonb; v_prestige numeric; v_expected_prestige numeric;
begin
  -- 1. Недозаполненный гарнизон региона: содержание укреплений в 1,5 раза выше.
  select v.province_id, v.category_id into v_province, v_state
    from fauxlore.province_values v
    join fauxlore.provinces p on p.id = v.province_id and p.province_type = 'Регион'
   where v.layer = 'states'
     and not exists(select 1 from fauxlore.garrison_sites g where g.province_id = v.province_id)
   order by v.province_id limit 1;
  if v_province is null then raise exception 'Не найдена провинция региона без гарнизона'; end if;

  insert into fauxlore.garrison_sites(province_id, state_id, fort_level, wall_level)
    values (v_province, v_state, 2, 0);
  v_region := fauxlore.garrison_site_upkeep(v_province);
  update fauxlore.provinces set province_type = 'Городская' where id = v_province;
  v_city := fauxlore.garrison_site_upkeep(v_province);
  update fauxlore.provinces set province_type = 'Регион' where id = v_province;
  if v_region is null or v_city is null then raise exception 'Содержание укреплений не рассчитано'; end if;
  if abs(v_region - 1.5 * v_city) > 2 then
    raise exception 'Надбавка за пустой гарнизон неверна: регион=%, город=%', v_region, v_city;
  end if;

  -- 2. Гарнизон, заполненный на 30%, надбавку не получает.
  v_capacity := fauxlore.garrison_capacity(v_province);
  if v_capacity is null or v_capacity <= 0 then raise exception 'Вместимость гарнизона не определена'; end if;
  v_units := ceil(v_capacity * 0.3)::integer;
  insert into fauxlore.garrison_units(province_id, unit_id, quantity)
    select v_province, c.id, v_units from fauxlore.military_unit_catalog c order by c.id limit 1;
  v_filled := fauxlore.garrison_site_upkeep(v_province);
  v_troops := fauxlore.garrison_troop_upkeep(v_province);
  if abs((v_filled - v_troops) - v_city) > 2 then
    raise exception 'Надбавка осталась при гарнизоне 30%%: заполненный=%, город=%', v_filled, v_city;
  end if;

  -- 3. Базовое содержание порта 400 G: проверяем государство без модификаторов портов.
  select p.state_id, count(*) into v_port_state, v_ports
    from (select coalesce(m.state_id, b.state_id) state_id
            from fauxlore.map_markers m
            left join fauxlore.military_port_builds b on b.marker_id = m.id
           where m.type = 'port') p
   where p.state_id is not null
     and fauxlore.state_permanent_modifier_total(p.state_id, array['port_upkeep'], null, null) = 0
     and not exists(select 1 from fauxlore.admin_modifier_assignments a
                    where a.state_id = p.state_id and a.modifier_key = 'port_upkeep' and a.target_scope = 'marker')
   group by p.state_id having count(*) = 1
   order by p.state_id limit 1;
  if v_port_state is null then raise exception 'Не найдено государство с одним портом без модификаторов'; end if;
  v_port_upkeep := fauxlore.port_upkeep(v_port_state);
  v_expected := v_ports * floor(400 * fauxlore.state_cost_multiplier(v_port_state));
  if v_port_upkeep <> v_expected then
    raise exception 'Содержание порта=% вместо %', v_port_upkeep, v_expected;
  end if;

  -- 4. Судья автора поста: с назначенным судьёй и без него (администратор).
  select a.id into v_author from fauxlore.accounts a
    join fauxlore.judge_assignments j on j.player_id = a.id
   where a.role = 'player' order by a.id limit 1;
  select a.id into v_plain_author from fauxlore.accounts a
   where a.role = 'player'
     and not exists(select 1 from fauxlore.judge_assignments j where j.player_id = a.id)
   order by a.id limit 1;
  if v_author is null or v_plain_author is null then raise exception 'Не найдены игроки для проверки судьи'; end if;
  insert into fauxlore.wall_posts(account_id, body, needs_verdict) values (v_author, 'TEST-JUDGE-POST', false) returning id into v_post_id;
  insert into fauxlore.wall_posts(account_id, body, needs_verdict) values (v_plain_author, 'TEST-NOJUDGE-POST', false) returning id into v_post_id;
  select (p->>'judge') into v_judge_name from jsonb_array_elements(
    fauxlore.wall_api('list', jsonb_build_object('limit', 1000))) p
   where p->>'body' = 'TEST-JUDGE-POST' limit 1;
  if v_judge_name is null then raise exception 'Судья не попал в список Стены'; end if;
  if v_judge_name <> (select string_agg(j.nickname, ', ' order by j.nickname)
                        from fauxlore.judge_assignments ja join fauxlore.accounts j on j.id = ja.judge_id
                       where ja.player_id = v_author) then
    raise exception 'Неверный судья поста: %', v_judge_name;
  end if;
  select (p->>'judge'), (p->>'judge_is_admin')::boolean into v_admin_name, v_judge_is_admin
    from jsonb_array_elements(fauxlore.wall_api('list', jsonb_build_object('limit', 1000))) p
   where p->>'body' = 'TEST-NOJUDGE-POST' limit 1;
  if v_admin_name is distinct from (select nickname from fauxlore.accounts where role = 'admin' order by id limit 1) then
    raise exception 'Без судьи не показан администратор: %', v_admin_name;
  end if;
  if v_judge_is_admin is not true then raise exception 'Признак администратора не выставлен'; end if;

  -- 5. Престиж государства в снимке модификаторов.
  perform set_config('request.jwt.claim.sub',
    (select auth_user_id::text from fauxlore.accounts where role = 'admin' and auth_user_id is not null order by id limit 1), true);
  v_snapshot := fauxlore.admin_modifiers_api('snapshot', '{}'::jsonb);
  select (s->>'prestige')::numeric into v_prestige
    from jsonb_array_elements(v_snapshot->'states') s limit 1;
  select sp.prestige into v_expected_prestige
    from fauxlore.state_profiles sp
   where sp.state_id = ((v_snapshot->'states')->0->>'id')::integer;
  if v_prestige is null or v_expected_prestige is null or v_prestige <> v_expected_prestige then
    raise exception 'Престиж в снимке=% вместо %', v_prestige, v_expected_prestige;
  end if;

  raise notice 'Garrison upkeep, wall judge and prestige checks passed';
end $test$;

rollback;
