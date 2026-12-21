// Контракт «Мастерская → Потери → конкретная армия»: RPC доступен через мост
// и production-клиент, UI не распределяет потери сам, сервер использует общий
// вычет населения и сохраняет ручное списание в единой истории потерь.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const admin = read('admin-ui.js');
const api = read('supabase-api.js');
const bridge = read('vps/postgrest_bridge.py');
const client = read('vps-postgrest-client.js');
const schema = read('supabase/schema.sql');
const migration = read('supabase/migrations/20261221132300_state_army_loss_api.sql');
const historyMigration = read('supabase/migrations/20261221132400_state_army_loss_history.sql');
const historyUi = read('army-exhaustion-ui.js');

for (const source of [bridge, client]) {
  assert.ok(source.includes("'state_army_loss_api'"), 'RPC потерь армии не разрешён в allowlist');
}
assert.ok(api.includes('export async function armyLossApi'), 'Нет клиентской обёртки потерь армии');
assert.ok(api.includes("db.rpc('state_army_loss_api'"), 'Обёртка не вызывает RPC потерь армии');
assert.ok(admin.includes('armyLossApi,'), 'Мастерская не импортирует обёртку потерь армии');
assert.ok(admin.includes("armyLossApi('armies'"), 'Вкладка «Потери» не загружает армии государства');
assert.ok(admin.includes("armyLossApi('loss'"), 'Вкладка «Потери» не применяет потери к армии');
assert.ok(admin.includes('name="formation_id"'), 'Вкладка «Потери» не содержит выбор армии');
assert.ok(admin.includes('Без привязки к армии'), 'Нужен вариант общих потерь населения без армии');
assert.ok(admin.includes('вычитаются из её пехоты и кавалерии'), 'UI должен объяснять, что меняется в армии');
assert.ok(admin.includes('population_after'), 'Результат армии должен показывать итог населения государства');

const start = admin.indexOf('export async function renderAdminPopulationLosses');
const end = admin.indexOf('export async function renderAdminDevelopmentLimit', start);
const block = admin.slice(start, end);
assert.ok(block.length > 0, 'Не найден блок вкладки «Потери»');
assert.ok(!/remainder|base_loss|loss_amount|unit_losses|Math\.floor\(/.test(block),
  'Клиент не должен распределять потери по частям самостоятельно');
assert.ok(block.includes('in_pending_battle'), 'UI должен учитывать замороженные армии');

assert.ok(migration.includes('apply_state_population_loss'), 'Потери армии не используют общий вычет населения');
assert.ok(migration.includes('military_formation_in_pending_battle'), 'Нет запрета менять замороженную армию');
assert.ok(migration.includes("u.category in ('Пехота','Кавалерия')"), 'Нет явного серверного критерия людских потерь');
assert.ok(migration.includes('judge_can_review(actor.id,target_state)'), 'Нет серверной проверки доступа');
assert.ok(migration.includes('row_number() over(order by remainder desc,unit_id)'),
  'Распределение потерь по частям не использует наибольшие остатки');
assert.ok(migration.includes("source='Потери армии: '||f.name") ||
  migration.includes("'Потери армии: '||f.name"), 'Ручные потери не подписаны в событиях населения');
assert.ok(schema.includes('CREATE TABLE fauxlore.military_formation_loss_adjustments'), 'Нет журнала ручных потерь');
assert.ok(schema.includes('CREATE FUNCTION public.state_army_loss_api'), 'Нет публичной функции потерь армии');
assert.ok(historyMigration.includes("'source','manual'"), 'Ручные потери не входят в единую историю');
assert.ok(historyUi.includes('manual'), 'Диалог истории не различает ручные потери');
assert.ok(historyUi.includes('Ручное списание администратором.'), 'История не подписывает ручные потери');

console.log('PASS: ручные потери армии подключены через сервер и единую историю');
