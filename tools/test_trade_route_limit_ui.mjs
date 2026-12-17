import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui=readFileSync(new URL('../ui.js',import.meta.url),'utf8');
const viewer=readFileSync(new URL('../viewer.js',import.meta.url),'utf8');

assert.ok(!ui.includes('Маршрут ограничен 10 провинциями.'),'в выборе маршрута не должно остаться константы 10');
assert.ok(!ui.includes('/10). Выберите следующую соседнюю провинцию.'),'в подсказке не должно остаться жёсткого лимита 10');
assert.ok(ui.includes('land_trade_limit')&&ui.includes('sea_trade_limit'),'выборщик должен получать серверные лимиты земли и моря');
assert.ok(ui.includes('tradeRoutePick.ids.length>=limit'),'выборщик должен ограничивать маршрут серверным лимитом');
assert.ok(ui.includes("const hasSea=tradeRoutePick.hasSea||province.kind==='sea'"),'морской маршрут должен переключать лимит на морской');
assert.ok(ui.includes('${tradeRoutePick.ids.length}/${limit}'),'подсказка должна показывать текущий серверный лимит');
assert.ok(viewer.includes('tradeRouteIds=(e.detail?.ids||[]).map(Number)'),'отрисовка маршрута не должна обрезать его до 10 провинций');
assert.ok(!viewer.includes('tradeRouteIds=(e.detail?.ids||[]).slice(0,10)'),'старое обрезание маршрута до 10 провинций должно быть удалено');

console.log('Trade route limit UI: OK');
