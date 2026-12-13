// Рост развития на ход и его показ в «Провинциях» считаются одной функцией
// state_development_growth_rows. Ресурс берётся из слотов провинции, кэп — по
// классу (Поселение/Городок), условия лояльности учитываются как при ходе.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const migration = read('supabase/migrations/20261213190000_development_growth_source.sql');
const schema = read('supabase/schema.sql');

// 1. Миграция вводит общий помощник и переводит на него обе стороны.
assert.ok(migration.includes('create or replace function fauxlore.state_development_growth_rows(target_state integer)'),
  'Миграция не создаёт общий расчёт роста');
assert.ok(migration.includes("revoke all on function fauxlore.state_development_growth_rows(integer) from public;"),
  'Помощник доступен всем ролям');

// 2. Источник ресурса — слоты, а не устаревший слой province_values.
const helper = migration.split('create or replace function public.state_development_growth_api')[0];
assert.ok(helper.includes('fauxlore.province_resources_slot'), 'Ресурс берётся не из слотов провинции');
assert.ok(!helper.includes("rv.layer='resources'"), 'Расчёт всё ещё смотрит в province_values.resources');
assert.ok(helper.includes('order by s.slot desc'), 'Не выбирается ресурс старшего слота');

// 3. Кэп по классу и условия лояльности сохранены.
assert.ok(helper.includes("c.province_class in ('Поселение','Городок')"), 'Кэп не учитывает класс провинции');
assert.ok(helper.includes('state_permanent_modifier_total_ctx'), 'Условия лояльности не передаются');
assert.ok(helper.includes('effective_estate_loyalties'), 'Лояльность сословий не читается');

// 4. API только перечисляет строки помощника.
assert.ok(migration.includes('select * from fauxlore.state_development_growth_rows(target_state)'),
  'API считает рост отдельно от помощника');

// 5. Снимок схемы совпадает с миграцией.
assert.ok(schema.includes('CREATE FUNCTION fauxlore.state_development_growth_rows(target_state integer)'),
  'В снимке схемы нет помощника');
assert.ok(schema.includes('select * from fauxlore.state_development_growth_rows(st.state_id)'),
  'Триггер хода не использует помощник');
assert.ok(!schema.includes('growth numeric; cap numeric'), 'В снимке остался старый расчёт API');
assert.ok(/REVOKE ALL ON FUNCTION fauxlore\.state_development_growth_rows\(target_state integer\) FROM PUBLIC;/.test(schema),
  'В снимке нет отзыва прав на помощника');

console.log('PASS: рост развития считается одним кодом для хода и таблицы');
