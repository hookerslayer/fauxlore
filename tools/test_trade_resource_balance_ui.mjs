import {readUiSource, uiIncludes} from './ui-sources.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui = readUiSource();
assert.ok(!uiIncludes(ui, 'balance:production-consumption'),
  'торговая таблица не должна подменять серверный баланс расчётом без импорта и экспорта');
assert.ok(!uiIncludes(ui, 'const tradeBalance='),
  'баланс должен приходить с сервера, без дублирующей формулы на клиенте');
assert.ok(uiIncludes(ui, 'Number(row.balance)'),
  'таблица должна использовать серверный баланс');
assert.ok(!uiIncludes(ui, 'Number(row.balance??(Number(row.production||0)-Number(row.consumption||0)))'),
  'у таблицы не должно быть клиентского фолбэка без торговли');
assert.ok(uiIncludes(ui, "'Баланс с поставками'"),
  'заголовок торговой таблицы должен явно показывать баланс с поставками');

console.log('Trade resource balance UI uses server balance with imports and exports: OK');
