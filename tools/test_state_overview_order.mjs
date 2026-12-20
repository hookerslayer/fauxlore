import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Порядок блоков «Государство → Обзор»: сначала панель государства (флаг,
// правитель, раса и религия, казна и престиж), под ней — лимиты хода с
// графиками и «Итогами хода», затем карточки состояния и населения.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const ui = readUiSource();
// После форматирования шаблон обзора разбит на несколько склеенных строк.
// Проверяем порядок маркеров в исходнике, а не в одной физической строке.
const identity = ui.indexOf('<div class="state-identity">');
assert.ok(identity >= 0, 'Не найдено начало шаблона «Обзора» государства');
const limits = ui.indexOf('data-turn-limits class="state-turn-limits"', identity);
const dashboard = ui.indexOf('class="state-dashboard-top"', limits);

assert.ok(limits > identity, 'Панель лимитов хода стоит выше панели государства');
assert.ok(dashboard > limits, 'Карточки состояния и населения стоят выше лимитов хода');
assert.ok(uiIncludes(ui, 'detail = `<div class="state-identity">'), 'Первым блоком «Обзора» должна быть панель государства');
assert.ok(uiIncludes(ui, "renderTurnLimits(host.querySelector('[data-turn-limits]')"), 'Лимиты хода перестали подключаться');

console.log('PASS: панель государства идёт первой, лимиты хода с графиками — под ней');
