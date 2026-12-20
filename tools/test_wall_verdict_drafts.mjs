import {readViewerCss} from './css-sources.mjs';
// Вердикт по посту: адресат — государство автора поста, черновик до публикации,
// стабильная раскладка строки модификатора.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const migration = read('supabase/migrations/20261216100000_wall_verdict_state_drafts.sql');
const schema = read('supabase/schema.sql');
const wall = read('wall.js');
const css = readViewerCss();

assert.ok(migration.includes('create table if not exists fauxlore.wall_verdict_drafts'), 'Нет таблицы черновиков');
assert.ok(migration.includes('post_author bigint;'), 'Миграция не добавляет переменную автора поста');
assert.ok(migration.includes("select p.state_id, p.account_id into verdict_state, post_author"), 'Вердикт не берёт государство из поста');
assert.ok(migration.includes("'get_verdict_draft','save_verdict_draft'"), 'Нет действий черновика');
assert.ok(migration.includes("wall_api('verdict', (payload - 'state_ids') - 'state_id')"), 'Старый mass-API не перенаправлен на государство поста');
assert.ok(schema.includes('CREATE TABLE fauxlore.wall_verdict_drafts'), 'В снимке схемы нет таблицы черновиков');
assert.ok(schema.includes("'state_id',p.state_id"), 'Список постов не отдаёт state_id');

assert.ok(wall.includes("get_verdict_draft"), 'Клиент не загружает черновик');
assert.ok(wall.includes("save_verdict_draft"), 'Клиент не сохраняет черновик');
assert.ok(wall.includes('data-save-draft'), 'Нет кнопки сохранения черновика');
assert.ok(!wall.includes('name="state_ids"'), 'В окне вердикта остался выбор государств');
assert.ok(!wall.includes('form.elements.state_ids'), 'Окно вердикта всё ещё читает выбранные государства');
assert.ok(!wall.includes('wallVerdictManyApi'), 'Клиент всё ещё использует mass-API вердикта');
assert.ok(wall.includes('Вердикт выносится государству, написавшему пост'), 'Нет пояснения о государстве поста');
assert.ok(wall.includes('targetStateId'), 'Цель вердикта не привязана к state_id поста');

for (const rule of ['.wall-effect-row>label:first-child{flex:0 0 220px}', '.wall-effect-row>label:nth-child(2){flex:0 0 250px}', '.wall-effect-row select,.wall-effect-row input{width:100%;min-width:0;max-width:none}']) {
  assert.ok(css.includes(rule), `Нет правила ${rule}`);
}

console.log('PASS: вердикт привязан к государству поста, черновики и стабильная строка модификатора');
