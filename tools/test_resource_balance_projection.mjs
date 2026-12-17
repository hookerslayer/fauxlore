import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const economy=readFileSync(new URL('../supabase/functions/province-projection/economy.js',import.meta.url),'utf8');
const index=readFileSync(new URL('../supabase/functions/province-projection/index.js',import.meta.url),'utf8');
const ui=readFileSync(new URL('../ui.js',import.meta.url),'utf8');
const migration=readFileSync(new URL('../supabase/migrations/20261217170000_trade_forecast_single_source.sql',import.meta.url),'utf8');

assert.ok(!economy.includes('calculateInternalTradeForecast'),'в economy.js не должно быть отдельного JS-прогноза внутренней торговли');
assert.ok(!economy.includes('calculateTradeZoneForecast'),'в economy.js не должно быть отдельного JS-прогноза торговых зон');
assert.ok(!economy.includes('calculateTradePrice'),'динамическая цена должна считаться только в SQL');
assert.ok(!index.includes('calculateInternalTradeForecast'),'проекция не должна вызывать удалённый JS-прогноз торговли');
assert.ok(!index.includes('calculateTradeZoneForecast'),'проекция не должна вызывать удалённый JS-прогноз зон');
assert.ok(index.includes('overview.trade_forecast'),'проекция должна брать готовый торговый прогноз из SQL-ответа');
assert.ok(migration.includes('create or replace function fauxlore.state_trade_forecast'),'единый SQL-прогноз должен быть определён в миграции');
assert.ok(migration.includes('create or replace function fauxlore.trade_zone_forecast'),'прогноз торговых зон должен быть определён в SQL');
assert.ok(!ui.includes('currentByResource'),'клиент не должен сливать две разные строки прогноза');
assert.ok(ui.includes("const displayResources=projection.resources||[];"),'таблица должна рисовать готовые строки SQL');
assert.ok(ui.includes('Внутренняя пошлина'),'колонка прибыли должна называться внутренней пошлиной');

console.log('Trade forecast single source: OK');
