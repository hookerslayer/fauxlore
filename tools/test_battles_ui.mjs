// Контракт клиента сражений: RPC разрешены во всех слоях, карта и отчёт
// используют только серверные данные, а история и уведомления ведут в бой.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const must = (source, needle, message) => assert.ok(source.includes(needle), message);
const api = read('supabase-api.js');
const client = read('vps-postgrest-client.js');
const bridge = read('vps/postgrest_bridge.py');
for (const rpc of [
  'military_battle_map_api',
  'military_battle_state_api',
  'military_battle_report_api',
  'military_battle_admin_api',
  'military_loss_history_api',
]) {
  must(client, `'${rpc}'`, `RPC ${rpc} не разрешён в vps-postgrest-client.js`);
  must(bridge, `'${rpc}'`, `RPC ${rpc} не разрешён в серверном мосте`);
}
for (const fn of [
  'militaryBattleMapApi',
  'militaryBattleStateApi',
  'militaryBattleReportApi',
  'militaryBattleAdminApi',
  'militaryLossHistoryApi',
]) {
  must(api, `export async function ${fn}`, `нет клиентской обёртки ${fn}`);
}
must(api, 'db.rpc(\'military_battle_report_api\',{action,battle_key:battleId,payload})', 'неверные аргументы отчёта');
must(api, 'db.rpc(\'military_battle_admin_api\',{action,battle_key:battleId,payload})',
  'неверные аргументы административного действия сражения');
must(api, 'db.rpc(\'military_loss_history_api\',{action:\'history\',formation_key:formationId,payload})',
  'неверные аргументы истории потерь');
must(api, 'db.rpc(\'military_battle_map_api\')', 'карта не вызывает компактный RPC сражений');
must(api, 'db.rpc(\'military_battle_state_api\',{target_state:stateId||null})',
  'нет государственно-ограниченной обёртки активных боёв');

const battle = read('army-battles-ui.js');
must(battle, "militaryBattleReportApi('report'", 'отчёт не запрашивается серверным API');
must(battle, "militaryBattleReportApi('list'", 'список боёв не запрашивается серверным API');
must(battle, 'data-battle-show-map', 'нет перехода «Показать на карте»');
must(battle, 'retreat_province_name', 'отчёт не показывает направление отступления');
must(battle, 'battle-die', 'нет кубиков раундов');
must(battle, 'aria-label=', 'нет доступных подписей у визуальных данных');
must(battle, 'map:battle-selected', 'карта не передаёт выбор боя');
for (const needle of ['battleAdminMarkup', 'data-battle-admin', 'data-battle-coefficients',
  'data-battle-resolve', "militaryBattleAdminApi('set_coefficients'", "militaryBattleAdminApi('resolve'",
  "militaryBattleAdminApi('assign_sides'", 'data-battle-side-form', 'data-battle-group-side',
  'data-battle-sides', '_power_coefficient', 'SIDE_KEYS'])
  must(battle, needle, `нет административного управления сражением: ${needle}`);
for (const phrase of ['Доп. коэффициент перевеса', 'Завершить расчёт сейчас', 'Сохранить коэффициенты',
  'Применить стороны', 'Третья сторона'])
  must(battle, phrase, `в административной карточке боя нет подписи: ${phrase}`);
for (const phrase of ['Победа', 'Поражение', 'Ожидает расчёта', 'Нужно определить стороны', 'Прямые людские потери'])
  must(battle, phrase, `в отчёте нет обязательной подписи: ${phrase}`);

const military = read('military-ui.js');
must(military, "'Сражения'", 'в военном разделе нет вкладки «Сражения»');
must(military, 'renderBattlesPanel', 'вкладка не подключает панель сражений');
must(military, 'data-open-formation-battle', 'в таблице армий нет перехода к активному бою');
must(military, 'battleByFormation', 'таблица армий не отмечает замороженные формирования');
must(military, 'militaryBattleStateApi(stateId)', 'таблица армий должна читать только бои выбранного государства');
assert.ok(!military.includes('militaryBattleMapApi'), 'государственная вкладка не должна читать мировой RPC карты');
must(military, "from './ui-core.js?v=", 'военный раздел не импортирует общее состояние ui');
const formations = read('army-formations-ui.js');
must(formations, 'battle-freeze-notice', 'карточка на карте не объясняет заморозку');
must(formations, 'ui.visibleBattles', 'карточка не читает бои из военного снимка');

const viewer = read('viewer-military-ui.js');
must(viewer, 'militaryBattleMapApi()', 'карта не загружает значки боёв');
must(viewer, 'mapBattles = battleData?.battles', 'ответ карты о боях не сохраняется');
must(viewer, 'export function pickBattle', 'карта не умеет выбирать бой');
const labels = read('viewer-labels-ui.js');
must(labels, 'drawBattleBadges', 'нет отрисовки боевых значков');
must(labels, 'battleHitTargets', 'значок не получает область нажатия');
const input = read('viewer-input-ui.js');
must(input, 'pickBattle(x, y)', 'клик по карте не проверяет бой');
must(input, "'map:battle-selected'", 'клик по бою не открывает карточку');
const core = read('ui-core.js');
must(core, 'pendingBattleId: null', 'нет состояния глубокой ссылки на бой');

const ui = read('ui.js');
must(ui, "import './army-battles-ui.js?v=", 'модуль сражений не подключён к интерфейсу');
must(ui, "params.get('battle')", 'адрес не сохраняет выбранный бой');
const advanceStart = ui.indexOf("$('advance-turn').onclick");
const advanceEnd = ui.indexOf("$('close-drawer').onclick", advanceStart);
const advance = ui.slice(advanceStart, advanceEnd);
assert.ok(advanceStart > 0 && advanceEnd > advanceStart, 'Не найден обработчик смены хода');
must(advance, "emit('map:refresh')",
  'После расчёта хода карта не перезапрашивает значки, поэтому завершённый бой мог остаться на экране');
const account = read('account-ui.js');
must(account, "item?.target_battle_id", 'уведомление не ведёт в сражение');
must(account, "'ui:open-battle'", 'нет моста перехода из уведомления');
const history = read('army-exhaustion-ui.js');
must(history, 'militaryLossHistoryApi(', 'история не читает бои через объединённый API');
must(history, 'data-loss-battle', 'нет перехода из истории потерь в отчёт');

const css = read('retro.css');
for (const cls of ['.battle-status', '.battle-die', '.battle-report-sides', '.battle-list-table', '.battle-round-sides',
  '.battle-admin-panel', '.battle-admin-coefficients', '.battle-admin-side-form', '.battle-round-third',
  '--battle-side-count'])
  must(css, cls, `нет стиля ${cls}`);
must(labels, 'third_state_name', 'значок боя не учитывает третью сторону');
must(labels, 'third_color', 'значок боя не рисует цвет третьей стороны');
must(css, '@media(max-width:760px)', 'нет мобильной раскладки сражений');
console.log('PASS: UI сражений подключён: карта, список, отчёт, кубики, история и уведомления');
