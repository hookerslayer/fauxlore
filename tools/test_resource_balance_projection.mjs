import {readUiSource, uiIncludes} from './ui-sources.mjs';
import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';

const projectionDir=new URL('../supabase/functions/province-projection/',import.meta.url);
assert.ok(!existsSync(new URL('economy.js',projectionDir)),'economy.js preview-расчёта должен быть удалён');
assert.ok(!existsSync(new URL('estate-demography.js',projectionDir)),'estate-demography.js preview-расчёта должен быть удалён');
assert.ok(!existsSync(new URL('finance-projection.js',projectionDir)),'finance-projection.js должен быть удалён');
const index=readFileSync(new URL('../supabase/functions/province-projection/index.js',import.meta.url),'utf8');
const ui = readUiSource();
const migration=readFileSync(new URL('../supabase/migrations/20261217170000_trade_forecast_single_source.sql',import.meta.url),'utf8');
const priceTest=readFileSync(new URL('./test_trade_price.sql',import.meta.url),'utf8');

assert.ok(!index.includes('calculateInternalTradeForecast'),'проекция не должна вызывать удалённый JS-прогноз торговли');
assert.ok(!index.includes('calculateTradeZoneForecast'),'проекция не должна вызывать удалённый JS-прогноз зон');
assert.ok(!index.includes('calculateTradePrice'),'динамическая цена должна считаться только в SQL');
assert.ok(!index.includes('economy.js'),'projection не должен импортировать удалённый JS-превью');
assert.ok(index.includes('projection/trade-summary') && !index.includes('trade-overview'),
  'проекция должна брать готовый торговый прогноз из лёгкого SQL-маршрута');
assert.ok(migration.includes('create or replace function fauxlore.state_trade_forecast'),'единый SQL-прогноз должен быть определён в миграции');
assert.ok(migration.includes('create or replace function fauxlore.trade_zone_forecast'),'прогноз торговых зон должен быть определён в SQL');
assert.ok(!uiIncludes(ui, 'currentByResource'),'клиент не должен сливать две разные строки прогноза');
assert.ok(uiIncludes(ui, "const displayResources=projection.resources||[];"),'таблица должна рисовать готовые строки SQL');
assert.ok(uiIncludes(ui, 'Внутренняя пошлина'),'колонка прибыли должна называться внутренней пошлиной');
assert.ok(!uiIncludes(ui,'Math.pow') && !uiIncludes(ui,'TRADE_ELASTICITIES') &&
  !uiIncludes(ui,'calculateTradePrice'),'клиент не должен считать динамическую цену');
assert.ok(priceTest.includes('trade_dynamic_price') && priceTest.includes('trade_step_price') &&
  priceTest.includes('trade_resource_elasticity'),'должен быть SQL-guard динамической цены');

assert.ok(!index.includes('calculateStateProduction') && !index.includes('production_rows'),
  'проекция не должна отдавать отдельный production_rows');
assert.ok(!index.includes('calculateProvinceEstateTaxes'),'проекция не должна считать налоговый прогноз в JS');
assert.ok(index.includes('serverTax.buckets'),'налоговый прогноз должен читаться готовым из SQL');
assert.ok(index.includes('projection/province-economy'),'preview провинции должен читаться из SQL-ответа');

assert.ok(!uiIncludes(ui,'tradePrinciples') && !uiIncludes(ui,"['Консорциум','Содружество']"),
  'лимит торгового маршрута должен читаться с сервера, без локальной формулы');
assert.ok(uiIncludes(ui,'land_trade_limit') && uiIncludes(ui,'sea_trade_limit'),
  'лимиты маршрута должны браться из ответа сервера');
assert.ok(uiIncludes(ui,'r.balance'),'баланс торговой зоны должен читаться из SQL-ответа');
assert.ok(!uiIncludes(ui,'rates*3+statuses*10') && !uiIncludes(ui,'changed.length*3+statusChanges.length*10'),
  'стоимость изменения статусов и ставок не должна считаться на клиенте');
assert.ok(uiIncludes(ui,'rate_change_cost') && uiIncludes(ui,'status_change_cost'),
  'клиент должен читать стоимость изменений из ответа SQL');
assert.ok(uiIncludes(ui,'taxData.buckets') && !uiIncludes(ui,'taxData.estates'),
  'клиент должен брать готовые buckets налогового прогноза');
assert.ok(!index.includes('calculateStatePolitics') && !index.includes('buildFinanceProjection') &&
  !index.includes('crimeTaxMultiplier') && !index.includes('peasantRawLoyalty'),
  'проекция не должна считать политику и финансы в JS');
assert.ok(index.includes('projection/politics') && index.includes('finance-forecast'),
  'проекция должна читать политику и финансовый прогноз из SQL-ответа');
const provinceProjection=readFileSync(new URL('../vps/province_projection.py',import.meta.url),'utf8');
assert.ok(provinceProjection.includes('state_politics_projection') &&
  provinceProjection.includes('state_finance_forecast'),
  'снимок проекции должен включать SQL-разбивку политики и финансовый прогноз');
assert.ok(provinceProjection.includes('state_province_economy_api'),
  'снимок проекции должен включать SQL-preview провинций');
assert.ok(provinceProjection.includes('state_finance_forecast_prepared_api') &&
  provinceProjection.includes('cached_finance_forecast'),
  'финансовый прогноз должен переиспользовать готовые SQL-входы и кэшироваться');
assert.ok(provinceProjection.includes('cached_trade_summary') &&
  provinceProjection.includes('cached_tax_forecast') &&
  index.includes('projection/trade-summary'),
  'снимок должен использовать лёгкий SQL-маршрут trade-summary без полного trade-overview');
assert.ok(provinceProjection.includes('cached_province_economy') &&
  provinceProjection.includes('cached_politics_projection'),
  'preview провинций и политика должны кэшироваться по ревизии');
assert.ok(uiIncludes(ui,'result.indicators'),
  'обзор государства должен брать indicators из politics-проекции, не делая второй запрос');
assert.ok(!uiIncludes(ui,"tax-forecast"),
  'клиент не должен делать отдельный запрос tax-forecast: он уже в finance-проекции');
assert.ok(!uiIncludes(ui,'sea?4800:2400'),'стартовая база колонизации не должна быть локальной константой');
assert.ok(uiIncludes(ui,"colonizationApi('modifiers'") && uiIncludes(ui,'gold_base'),
  'минимальная ставка колонизации должна приходить с сервера');
assert.ok(!uiIncludes(ui,'Number(p.development||0)>=150'),
  'порог повышения города не должен проверяться на клиенте');

console.log('Trade forecast single source: OK');
