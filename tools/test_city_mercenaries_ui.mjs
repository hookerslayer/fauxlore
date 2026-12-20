import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const api = readFileSync(new URL('../supabase-api.js', import.meta.url), 'utf8');
const ui = readFileSync(new URL('../military-ui.js', import.meta.url), 'utf8');
const transport = readFileSync(new URL('../vps-postgrest-client.js', import.meta.url), 'utf8');
const bridge = readFileSync(new URL('../vps/postgrest_bridge.py', import.meta.url), 'utf8');

assert.ok(api.includes("rpc('military_city_mercenaries_api'"), 'нет клиентской обёртки нового RPC');
assert.ok(transport.includes("'military_city_mercenaries_api'"), 'production-клиент не разрешает новый RPC');
assert.ok(bridge.includes("'military_city_mercenaries_api'"), 'мост не разрешает новый RPC');

assert.ok(ui.includes('cityMercenariesApi'), 'военный раздел не вызывает API городских наёмников');
assert.ok(ui.includes("activeMilitaryTab==='Наёмники'"), 'снимок городских наёмников не привязан к вкладке');
assert.ok(ui.includes('data-hire-city-mercenary'), 'нет кнопки найма городского отряда');
assert.ok(ui.includes('data-dismiss-city-mercenary'), 'нет кнопки расторжения договора');
assert.ok(ui.includes('data-assign-city-leader'), 'нет назначения полководца городскому отряду');
assert.ok(ui.includes('company.can_hire'), 'кнопка найма должна использовать серверный can_hire');
assert.ok(ui.includes('company.hire_price')&&ui.includes('company.upkeep_price'), 'интерфейс должен показывать серверные цены');
assert.ok(ui.includes('company.blocked_reason'), 'интерфейс должен показывать серверную причину блокировки');
assert.ok(ui.includes("cityMercenariesApi('snapshot'"), 'снимок городских наёмников не загружается');

// Расчёт цены и лояльности остаётся только в SQL; клиент форматирует готовые значения.
assert.ok(!ui.includes('1.5+0.02'), 'в military-ui.js появилась копия формулы цены');
assert.ok(!ui.includes('Math.max(1.1'), 'в military-ui.js появился пересчёт минимальной надбавки');

console.log('City mercenaries UI and transport contract: OK');
