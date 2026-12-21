// Контракт клиента Истощения: новый RPC должен быть разрешён во всех слоях
// клиентского allowlist, иначе сервер ответит, а интерфейс молча получит null.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const postgrest = read('vps-postgrest-client.js');
assert.match(postgrest, /'military_exhaustion_api'/, 'RPC не разрешён в vps-postgrest-client.js');

const api = read('supabase-api.js');
assert.match(api, /export async function militaryExhaustionApi/, 'нет клиентской обёртки militaryExhaustionApi');
assert.match(api, /db\.rpc\('military_exhaustion_api'/, 'обёртка не вызывает military_exhaustion_api');

const viewer = read('viewer-military-ui.js');
assert.ok(viewer.includes("'formation_preview'"), 'карта не запрашивает прогноз стоянки');
assert.ok(viewer.includes("'route_preview'"), 'маршрут не запрашивает прогноз потерь');
assert.ok(viewer.includes('draft.exhaustionMap = data'), 'прогноз стоянки не сохраняется для отрисовки');
assert.ok(viewer.includes('forecast.exhaustion = exhaustion'), 'прогноз марша не передаётся панели');

const labels = read('viewer-labels-ui.js');
assert.ok(labels.includes('militaryMoveDraft?.exhaustionMap?.losses'), 'подписи не читают прогноз');
assert.ok(labels.includes('lossByProvince'), 'нет раскладки процентов по провинциям');

const formations = read('army-formations-ui.js');
assert.ok(formations.includes('forecast.exhaustion.loss_percent'), 'панель маршрута не показывает процент');
assert.ok(formations.includes('История потерь'), 'нет кнопки истории на карточке');

const military = read('military-ui.js');
assert.ok(military.includes('data-exhaustion-history'), 'нет кнопки истории в таблице армий');
const history = read('army-exhaustion-ui.js');
assert.ok(history.includes('militaryLossHistoryApi('), 'диалог не читает объединённую историю потерь');
assert.ok(history.includes('data-loss-battle'), 'в истории нет перехода к отчёту сражения');

const bridge = read('vps/postgrest_bridge.py');
assert.ok(bridge.includes("'military_exhaustion_api'"), 'RPC не разрешён в серверном мосте');
console.log('PASS: Истощение подключено во всех клиентских allowlist, карте, маршруте и истории');
