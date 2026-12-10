-- Проверяет, что смена статуса расы/религии пересчитывает уже идущую
-- ассимиляцию с зачётом прошедших ходов. Всё выполняется в транзакции с откатом.
begin;

do $test$
declare
  v_province integer; v_state integer; v_religion integer; v_official integer;
  v_turns integer;
begin
  if fauxlore.assimilation_duration('Истребление') <> 5
     or fauxlore.assimilation_duration('Невмешательство') <> 30
     or fauxlore.assimilation_duration('Признание') <> 60 then
    raise exception 'Базовые сроки ассимиляции изменились';
  end if;

  select p.id, owner.category_id, rel.category_id, sp.official_religion_id
    into v_province, v_state, v_religion, v_official
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id = p.id and owner.layer = 'states'
    join fauxlore.province_values rel on rel.province_id = p.id and rel.layer = 'religions'
    join fauxlore.state_profiles sp on sp.state_id = owner.category_id
   where p.kind = 'land' and rel.category_id <> coalesce(sp.official_religion_id, -1)
   order by p.id limit 1;
  if v_province is null then raise exception 'Не найдена провинция с неофициальной религией'; end if;

  update fauxlore.state_group_politics set status = 'Невмешательство'
   where state_id = v_state and group_type = 'religion' and group_key = v_religion::text;
  if not found then
    insert into fauxlore.state_group_politics(state_id, group_type, group_key, status)
      values (v_state, 'religion', v_religion::text, 'Невмешательство');
  end if;
  update fauxlore.provinces
     set religion_assimilation_turns = 30,
         religion_assimilation_target_id = v_official,
         religion_assimilation_modifier_applied = 0,
         religion_assimilation_duration_applied = 30
   where id = v_province;

  -- 1. Без смены статуса отсчёт идёт обычным темпом.
  perform fauxlore.process_province_assimilation();
  select religion_assimilation_turns into v_turns from fauxlore.provinces where id = v_province;
  if v_turns <> 29 then raise exception 'Отсчёт при «Невмешательстве»=% вместо 29', v_turns; end if;

  -- 2. «Истребление» засчитывает прошедшие ходы: 29 + 5 - 30 = 4, затем -1.
  update fauxlore.state_group_politics set status = 'Истребление'
   where state_id = v_state and group_type = 'religion' and group_key = v_religion::text;
  perform fauxlore.process_province_assimilation();
  select religion_assimilation_turns into v_turns from fauxlore.provinces where id = v_province;
  if v_turns <> 3 then raise exception 'После «Истребления» остаток=% вместо 3', v_turns; end if;

  -- 3. Досрочное завершение при остатке 1: религия становится официальной.
  update fauxlore.provinces set religion_assimilation_turns = 1 where id = v_province;
  perform fauxlore.process_province_assimilation();
  if not exists(select 1 from fauxlore.province_values
                 where province_id = v_province and layer = 'religions' and category_id = v_official) then
    raise exception 'Ассимиляция не завершилась при остатке 1';
  end if;
  if exists(select 1 from fauxlore.provinces where id = v_province and religion_assimilation_turns is not null) then
    raise exception 'Счётчик не очищен после завершения';
  end if;

  -- 4. «Признание» удлиняет отсчёт: 29 + 60 - 30 = 59, затем -1.
  select p.id, owner.category_id, rel.category_id, sp.official_religion_id
    into v_province, v_state, v_religion, v_official
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id = p.id and owner.layer = 'states'
    join fauxlore.province_values rel on rel.province_id = p.id and rel.layer = 'religions'
    join fauxlore.state_profiles sp on sp.state_id = owner.category_id
   where p.kind = 'land' and rel.category_id <> coalesce(sp.official_religion_id, -1)
   order by p.id desc limit 1;
  update fauxlore.state_group_politics set status = 'Признание'
   where state_id = v_state and group_type = 'religion' and group_key = v_religion::text;
  if not found then
    insert into fauxlore.state_group_politics(state_id, group_type, group_key, status)
      values (v_state, 'religion', v_religion::text, 'Признание');
  end if;
  update fauxlore.provinces
     set religion_assimilation_turns = 29,
         religion_assimilation_target_id = v_official,
         religion_assimilation_modifier_applied = 0,
         religion_assimilation_duration_applied = 30
   where id = v_province;
  perform fauxlore.process_province_assimilation();
  select religion_assimilation_turns into v_turns from fauxlore.provinces where id = v_province;
  if v_turns <> 58 then raise exception 'После «Признания» остаток=% вместо 58', v_turns; end if;

  raise notice 'Assimilation status recalculation checks passed';
end $test$;

rollback;
