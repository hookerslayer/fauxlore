import {readViewerSource, viewerIncludes} from './viewer-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui = readUiSource();
const viewer = readViewerSource();

assert.ok(!uiIncludes(ui, 'Маршрут ограничен 10 провинциями.'),'в выборе маршрута не должно остаться константы 10');
assert.ok(!uiIncludes(ui, '/10). Выберите следующую соседнюю провинцию.'),'в подсказке не должно остаться жёсткого лимита 10');
assert.ok(uiIncludes(ui, 'land_trade_limit')&&uiIncludes(ui, 'sea_trade_limit'),'выборщик должен получать серверные лимиты земли и моря');
assert.ok(uiIncludes(ui, 'tradeRoutePick.ids.length>=limit'),'выборщик должен ограничивать маршрут серверным лимитом');
assert.ok(uiIncludes(ui, "const hasSea=tradeRoutePick.hasSea||province.kind==='sea'"),'морской маршрут должен переключать лимит на морской');
assert.ok(uiIncludes(ui, '${tradeRoutePick.ids.length}/${limit}'),'подсказка должна показывать текущий серверный лимит');
assert.ok(viewerIncludes(viewer, 'tradeRouteIds=(e.detail?.ids||[]).map(Number)'),'отрисовка маршрута не должна обрезать его до 10 провинций');
assert.ok(!viewerIncludes(viewer, 'tradeRouteIds=(e.detail?.ids||[]).slice(0,10)'),'старое обрезание маршрута до 10 провинций должно быть удалено');

console.log('Trade route limit UI: OK');
