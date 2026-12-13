// После успешной колонизации провинция сразу становится Поселением: промежуточного
// типа «Колония» на четыре хода больше нет. «Колония» остаётся только у провинций
// с идущей миссией, поэтому код старта миссии не меняется.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const migration = read('supabase/migrations/20261213180000_colony_is_settlement.sql');
const schema = read('supabase/schema.sql');
const rules = read('docs/fauxlore.md');

// 1. Миграция меняет завершение миссии и убирает четырёхходовую колонию.
assert.ok(migration.includes("province_class=''Поселение'', colony_turns_remaining=null where id=m.province_id;"),
  'Миграция не переводит завершённую колонию в Поселение');
assert.ok(migration.includes("province_class = 'Колония'") && migration.includes('colony_turns_remaining is not null'),
  'Миграция не переводит существующие созревающие колонии');
assert.ok(migration.includes("'Поселение основано'"), 'Уведомление не обновлено');

// 2. Снимок схемы совпадает с миграцией и не содержит старого кода.
assert.ok(schema.includes("province_class='Поселение', colony_turns_remaining=null where id=m.province_id;"),
  'В снимке схемы завершение миссии всё ещё ставит Колонию');
assert.ok(!schema.includes("province_class='Колония', colony_turns_remaining=4"),
  'В снимке схемы остался четырёхходовой тип Колония');
assert.ok(!schema.includes('стала колонией'), 'В снимке схемы остался старый текст уведомления');

// 3. Старт миссии по-прежнему помечает провинцию Колонией — это проверяет test_slot_output.
assert.ok(schema.includes("province_class='Колония',colony_turns_remaining=null where id=target_key;"),
  'Старт миссии перестал помечать провинцию Колонией');

// 4. Правила описывают новое поведение.
assert.ok(rules.includes('сразу становится Поселением'), 'Правила не описывают Поселение после колонизации');
assert.ok(!rules.includes('остаётся Колонией четыре хода'), 'В правилах остался четырёхходовой тип Колония');

console.log('PASS: колонизированная провинция становится Поселением');
