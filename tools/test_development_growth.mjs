import {readViewerCss} from './css-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Рост развития на ход и его показ в «Провинциях» считаются одной функцией
// state_development_growth_rows. Ресурс берётся из слотов провинции, кэп — по
// классу (Поселение/Городок), условия лояльности учитываются как при ходе.
// Расовые бонусы (дварфы за металлы, Люди, Полуэльфы) применяются сверх кэпа.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const first = read('supabase/migrations/20261213190000_development_growth_source.sql');
const race = read('supabase/migrations/20261213200000_race_bonus_above_cap.sql');
const schema = read('supabase/schema.sql');

// 1. Общий помощник и права.
assert.ok(first.includes('create or replace function fauxlore.state_development_growth_rows(target_state integer)'),
  'Миграция не создаёт общий расчёт роста');
assert.ok(first.includes("revoke all on function fauxlore.state_development_growth_rows(integer) from public;"),
  'Помощник доступен всем ролям');

// 2. Источник ресурса — слоты, а не устаревший слой province_values.
assert.ok(first.includes('fauxlore.province_resources_slot'), 'Ресурс берётся не из слотов провинции');
assert.ok(!first.includes("rv.layer='resources'"), 'Расчёт всё ещё смотрит в province_values.resources');
assert.ok(first.includes('order by s.slot desc'), 'Не выбирается ресурс старшего слота');

// 3. Кэп по классу и условия лояльности сохранены.
assert.ok(first.includes("c.province_class in ('Поселение','Городок')"), 'Кэп не учитывает класс провинции');
assert.ok(first.includes('state_permanent_modifier_total_ctx'), 'Условия лояльности не передаются');
assert.ok(first.includes('effective_estate_loyalties'), 'Лояльность сословий не читается');

// 4. Расовые бонусы считаются отдельно и добавляются после кэпа.
assert.ok(race.includes('state_permanent_modifier_total_ctx_source'), 'Нет расчёта с фильтром источника');
assert.ok(race.includes("source_kind_filter is null or value->>'source_kind'=source_kind_filter"),
  'Фильтр по источнику не применяется');
assert.ok(race.includes("'race') as race_growth"), 'Расовые бонусы не выделены');
assert.ok(race.includes('+ s.race_growth as growth'), 'Расовый бонус не добавляется сверх кэпа');
assert.ok(race.includes('c.all_growth - c.race_growth as base_growth'), 'Кэп не отделён от расовой части');

// 5. API только перечисляет строки помощника.
assert.ok(first.includes('select * from fauxlore.state_development_growth_rows(target_state)'),
  'API считает рост отдельно от помощника');
assert.ok(race.includes('state_permanent_modifier_total_ctx_source'),
  'В миграции нет источника с фильтром');

// 6. Снимок схемы совпадает с миграциями.
assert.ok(schema.includes('CREATE FUNCTION fauxlore.state_development_growth_rows(target_state integer)'),
  'В снимке схемы нет помощника');
assert.ok(schema.includes('select * from fauxlore.state_development_growth_rows(st.state_id)'),
  'Триггер хода не использует помощник');
assert.ok(schema.includes('CREATE FUNCTION fauxlore.state_permanent_modifier_total_ctx_source('),
  'В снимке схемы нет функции с фильтром источника');
assert.ok(schema.includes('+ s.race_growth as growth'), 'В снимке схемы расовый бонус не добавлен сверх кэпа');
assert.ok(!schema.includes('growth numeric; cap numeric'), 'В снимке остался старый расчёт API');
assert.ok(/REVOKE ALL ON FUNCTION fauxlore\.state_development_growth_rows\(target_state integer\) FROM PUBLIC;/.test(schema),
  'В снимке нет отзыва прав на помощника');

// 7. Кэпы помечены в интерфейсе модификаторов.
const ui = readUiSource();
const css = readViewerCss();
assert.ok(uiIncludes(ui, "item.condition==='Максимум'") && uiIncludes(ui, 'modifier-cap'), 'Кэпы не помечены в таблице');
assert.ok(uiIncludes(ui, 'не более ${formatted}'), 'Значение кэпа не читается как «не более»');
assert.ok(css.includes('.modifier-cap'), 'Нет стиля пометки «потолок»');

console.log('PASS: рост развития считается одним кодом, расовые бонусы выше кэпа');
