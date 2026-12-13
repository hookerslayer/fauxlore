-- После успешной колонизации провинция сразу становится Поселением, без
-- промежуточного типа «Колония» на четыре хода. Существующие созревающие
-- колонии переводим в Поселение этой же миграцией; провинции с ещё идущими
-- миссиями остаются Колониями до завершения (их проверяет test_slot_output).

begin;

do $migration$
declare
  fn text;
begin
  fn := pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);

  if position('province_class=''Колония'', colony_turns_remaining=4' in fn) = 0 then
    raise exception 'В функции колонизации не найден ожидаемый код завершения';
  end if;

  fn := replace(
    fn,
    'update fauxlore.provinces set province_class=''Колония'', colony_turns_remaining=4 where id=m.province_id;',
    'update fauxlore.provinces set province_class=''Поселение'', colony_turns_remaining=null where id=m.province_id;'
  );

  if position('Колония основана' in fn) = 0 then
    raise exception 'В уведомлении о колонизации не найден ожидаемый текст';
  end if;

  fn := replace(
    fn,
    '''colonization_completed'',''Колония основана'',''Провинция ''||(select name from fauxlore.provinces where id=m.province_id)||'' теперь принадлежит государству и стала колонией.''',
    '''colonization_completed'',''Поселение основано'',''Провинция ''||(select name from fauxlore.provinces where id=m.province_id)||'' теперь принадлежит государству и стала поселением.'''
  );

  execute fn;

  update fauxlore.provinces
  set province_class = 'Поселение',
      colony_turns_remaining = null
  where province_class = 'Колония'
    and colony_turns_remaining is not null;
end
$migration$;

commit;
