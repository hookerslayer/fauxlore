import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui=readFileSync(new URL('../ui.js',import.meta.url),'utf8');
assert.ok(ui.includes("forecast.auto_approve?'Приказ будет подтверждён автоматически и исполнен сразу.'"),
  'прогноз движения должен сообщать об автоподтверждении');
assert.ok(ui.includes("result?.status==='approved'?'Приказ подтверждён автоматически: армия перемещена.'"),
  'интерфейс должен сообщать об автоматическом исполнении приказа');
assert.ok(ui.includes('Приказ флотилии ожидает решения администратора.'),
  'для флотилий должен оставаться ручной порядок подтверждения');

console.log('Military order auto-approval UI messages: OK');
