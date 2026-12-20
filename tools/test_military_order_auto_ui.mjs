import {readUiSource, uiIncludes} from './ui-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui = readUiSource();
assert.ok(uiIncludes(ui, "forecast.auto_approve?'Приказ будет подтверждён автоматически и исполнен сразу.'"),
  'прогноз движения должен сообщать об автоподтверждении');
assert.ok(uiIncludes(ui, "result?.status==='approved'?'Приказ подтверждён автоматически: армия перемещена.'"),
  'интерфейс должен сообщать об автоматическом исполнении приказа');
assert.ok(uiIncludes(ui, 'Приказ флотилии ожидает решения администратора.'),
  'для флотилий должен оставаться ручной порядок подтверждения');

console.log('Military order auto-approval UI messages: OK');
