import assert from 'node:assert/strict';
import {readViewerSource, viewerIncludes} from './viewer-sources.mjs';
import {readUiModule, readUiSource, uiIncludes} from './ui-sources.mjs';
import {readViewerCss} from './css-sources.mjs';

const ui = readUiSource();
const viewer = readViewerSource();
const trade = readUiModule('trade-proposal-ui.js');
const tradeUi = readUiModule('trade-ui.js');
const css = readViewerCss();

// Повторный клик по выбранной провинции убирает её (и следующие за ней) из маршрута.
assert.ok(uiIncludes(trade, 'if (ui.tradeRoutePick.ids.includes(id))'), 'выбранная провинция должна отменяться повторным кликом');
assert.ok(uiIncludes(trade, 'ui.tradeRoutePick.ids = ui.tradeRoutePick.ids.slice(0, index);'), 'отмена провинции должна обрезать маршрут до неё');
assert.ok(!uiIncludes(ui, 'Нельзя повторно включать провинцию в маршрут.'), 'старый запрет повторного клика должен быть удалён');
assert.ok(uiIncludes(trade, 'ui.tradeRoutePick.hasSea = ui.tradeRoutePick.ids.some('), 'после отмены морской провинции лимит должен пересчитываться');

// Панель на карте: вернуться к договору с сохранением маршрута или отменить маршрут.
assert.ok(uiIncludes(trade, 'data-trade-route-back'), 'на карте должна быть кнопка возврата к договору');
assert.ok(uiIncludes(trade, 'Вернуться к договору'), 'кнопка возврата должна быть подписана');
assert.ok(uiIncludes(trade, 'data-trade-route-cancel'), 'на карте и в форме должна быть кнопка отмены маршрута');
assert.ok(uiIncludes(trade, 'renderTradeRoutePanel'), 'панель маршрута должна рисоваться на карте');
assert.ok(uiIncludes(trade, "window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));"), 'возврат должен снимать подсветку карты без потери tradeRoutePick');
assert.ok(uiIncludes(trade, 'showStatus(\'Выбор маршрута приостановлен. Данные договора сохранены.\''), 'возврат должен сообщать, что данные сохранены');

// Продолжение маршрута: выбор из формы передаёт уже выбранные провинции обратно карте.
assert.ok(uiIncludes(trade, 'Продолжить маршрут на карте'), 'форма должна предлагать продолжить начатый маршрут');
assert.ok(uiIncludes(trade, 'detail: {active: true, ids: [...pick.ids]}'), 'возобновление должно передавать уже выбранные провинции');
assert.ok(viewerIncludes(viewer, 'Array.isArray(e.detail?.ids)'), 'карта должна принимать ids из события возобновления');
assert.ok(viewerIncludes(viewer, 'tradeRouteIds=(e.detail?.ids||[]).map(Number)'), 'карта должна подсвечивать переданные провинции');
assert.ok(uiIncludes(trade, 'data-trade-route-progress'), 'в форме должен показываться незавершённый маршрут');
assert.ok(uiIncludes(trade, 'ui.tradeRoutePick = null;'), 'смена государства должна сбрасывать несовместимый выбор маршрута');

// Доступность ресурсов: один запрос на государство, ошибка не превращается в max=0.
assert.ok(uiIncludes(trade, 'tradeAvailabilityLoads.has(key)'), 'одновременные загрузки доступности одного государства должны объединяться');
assert.ok(uiIncludes(trade, 'tradeAvailabilityLoaded(stateId)'), 'раньше загрузки нельзя показывать «Доступно: 0»');
assert.ok(uiIncludes(trade, 'Не удалось загрузить доступное количество'), 'ошибка загрузки должна показываться явно');
assert.ok(!uiIncludes(trade, 'note.textContent = name ? `Доступно: ${qty.toLocaleString'), 'нельзя подставлять 0 вместо ошибки загрузки');
assert.ok(uiIncludes(trade, 'input.removeAttribute(\'max\')'), 'ошибка загрузки не должна оставлять max=0');
assert.ok(uiIncludes(trade, 'if (selectedName && !loaded) void refreshAvailability(side);'), 'выбор ресурса после ошибки должен повторить запрос');
assert.ok(uiIncludes(tradeUi, 'delete ui.tradeAvailability[Number(stateId)];'), 'смена доли ресурса должна сбрасывать кэш доступности');
assert.ok(uiIncludes(css, '.trade-route-panel{'), 'у панели маршрута должны быть стили');
assert.ok(uiIncludes(css, '@media(max-width:760px){.trade-route-panel{'), 'панель маршрута должна быть адаптирована под телефон');

console.log('Trade route editing and availability UI: OK');
