// Guard-тест «Мастерская → Потери»: вкладка доступна администратору и судье,
// расчёт и распределение остаются только в SQL, RPC подключён во всех слоях.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read=path=>fs.readFileSync(new URL(`../${path}`,import.meta.url),'utf8');
const ui=read('ui.js');
const api=read('supabase-api.js');
const bridge=read('vps/postgrest_bridge.py');
const client=read('vps-postgrest-client.js');
const schema=read('supabase/schema.sql');
const migration=read('supabase/migrations/20261220132000_population_losses.sql');

const adminTabs=ui.slice(ui.indexOf('const MASTER_TABS_ADMIN'),ui.indexOf('const MASTER_TABS_JUDGE'));
const judgeTabs=ui.slice(ui.indexOf('const MASTER_TABS_JUDGE'),ui.indexOf('async function ensureJudgeAccess'));
assert.ok(adminTabs.includes("['losses','Потери']"),'Администратор не видит вкладку «Потери»');
assert.ok(judgeTabs.includes("['losses','Потери']"),'Судья не видит вкладку «Потери»');
assert.ok(ui.includes('data-master-losses')&&ui.includes('renderAdminPopulationLosses'),'Вкладка «Потери» не подключена');

const start=ui.indexOf('async function renderAdminPopulationLosses');
const end=ui.indexOf('async function renderAdminDevelopmentLimit',start);
assert.ok(start>=0&&end>start,'Не найдена панель потерь');
const block=ui.slice(start,end);
assert.ok(block.includes("populationLossApi('snapshot')"),'Панель не загружает государства с сервера');
assert.ok(block.includes("populationLossApi('loss'"),'Панель не отправляет потери на сервер');
assert.ok(!/remainder|base_loss|loss_amount|Math\.floor\(/.test(block),'Клиент не должен распределять потери по провинциям');

assert.ok(api.includes("db.rpc('state_population_loss_api'"),'Нет обёртки RPC потерь');
assert.ok(bridge.includes("'state_population_loss_api'"),'RPC потерь не разрешён в мосте');
assert.ok(client.includes("'state_population_loss_api'"),'RPC потерь не включён в production-клиенте');
assert.ok(schema.includes('CREATE FUNCTION fauxlore.state_population_loss_api'),'Нет функции потерь в снимке схемы');
assert.ok(schema.includes('CREATE FUNCTION public.state_population_loss_api'),'Нет публичной обёртки потерь');
assert.ok(migration.includes('row_number() over(order by remainder desc,id)'),'Распределение потерь не использует наибольшие остатки');
assert.ok(migration.includes('state_land_totals'),'Потери не используют каноническое население государства');
assert.ok(migration.includes('judge_can_review(actor.id,target_state)'),'Нет серверной проверки доступа судьи');

const consumers=['ui.js','viewer.js','wall.js','military-ui.js','garrison-ui.js','neutral-forces-ui.js','local-events.js','admin-rollback-ui.js'];
const tags=new Set();
for(const file of consumers){
  const code=read(file);
  for(const match of code.matchAll(/supabase-api\.js\?v=([^'"]+)/g)) tags.add(match[1]);
}
assert.equal(tags.size,1,'Импорты supabase-api.js должны использовать один общий ключ кэша');

console.log('Population loss UI and RPC wiring checks passed');
