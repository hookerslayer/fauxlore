// Порядок блоков «Государство → Обзор»: сначала панель государства (флаг,
// правитель, раса и религия, казна и престиж), под ней — лимиты хода с
// графиками и «Итогами хода», затем карточки состояния и населения.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const ui = fs.readFileSync(new URL('../ui.js', import.meta.url), 'utf8');
const line = ui.split('\n').find(text => text.includes('detail=') && text.includes('data-turn-limits class="state-turn-limits"'));
assert.ok(line, 'Не найдено начало шаблона «Обзора» государства');

const identity = line.indexOf('<div class="state-identity">');
const limits = line.indexOf('data-turn-limits class="state-turn-limits"');
const dashboard = line.indexOf('class="state-dashboard-top"');

assert.ok(identity >= 0, 'В шаблоне «Обзора» нет панели государства');
assert.ok(limits > identity, 'Панель лимитов хода стоит выше панели государства');
assert.ok(dashboard > limits, 'Карточки состояния и населения стоят выше лимитов хода');
assert.ok(/^detail=`<div class="state-identity">/.test(line.trimStart()), 'Первым блоком «Обзора» должна быть панель государства');
assert.ok(/renderTurnLimits\(host\.querySelector\('\[data-turn-limits\]'\)/.test(ui), 'Лимиты хода перестали подключаться');

console.log('PASS: панель государства идёт первой, лимиты хода с графиками — под ней');
