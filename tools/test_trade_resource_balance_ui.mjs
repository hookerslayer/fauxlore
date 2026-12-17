import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const ui=readFileSync(new URL('../ui.js',import.meta.url),'utf8');
assert.ok(!ui.includes('balance:production-consumption'),
  'торговая таблица не должна подменять серверный баланс расчётом без импорта и экспорта');
assert.ok(!ui.includes('const tradeBalance='),
  'баланс должен приходить с сервера, без дублирующей формулы на клиенте');
assert.ok(ui.includes('Number(row.balance)'),
  'таблица должна использовать серверный баланс');
assert.ok(!ui.includes('Number(row.balance??(Number(row.production||0)-Number(row.consumption||0)))'),
  'у таблицы не должно быть клиентского фолбэка без торговли');
assert.ok(ui.includes("'Баланс с поставками'"),
  'заголовок торговой таблицы должен явно показывать баланс с поставками');

console.log('Trade resource balance UI uses server balance with imports and exports: OK');
