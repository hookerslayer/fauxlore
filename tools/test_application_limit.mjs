import {readViewerSource, viewerIncludes} from './viewer-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Выбор провинций в анкете государства ограничен настройкой регистрации
// (registration_settings.province_limit), а не зашитым числом 10.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const ui = readUiSource();
const viewer = readViewerSource();
const schema = read('supabase/schema.sql');

// 1. Клиент берёт предел из настроек и не обрезает список на 10.
const pickStart = ui.indexOf("window.addEventListener('application:province-picked'");
const pickEnd = ui.indexOf("window.addEventListener('state:resources-changed'", pickStart);
const pickHandler = ui.slice(pickStart, pickEnd);
assert.ok(pickStart >= 0 && pickEnd > pickStart, 'Не найден обработчик выбора провинций');
assert.ok(uiIncludes(pickHandler, 'applicationSettings.province_limit'), 'Обработчик не читает предел из настроек регистрации');
assert.ok(!uiIncludes(pickHandler, '.slice(0,10)'), 'Список провинций всё ещё обрезается на 10');
assert.ok(uiIncludes(pickHandler, 'ids.length>=limit'), 'Нет проверки предела при выборе');
assert.ok(uiIncludes(pickHandler, "'Можно выбрать не более '"), 'Нет сообщения при достижении предела');
assert.ok(
  uiIncludes(pickHandler, "pluralRu(limit,'провинция','провинции','провинций')"),
  'Завершение выбора не использует предел',
);

// 2. Сообщение на карте приходит из анкеты, а не «десять».
assert.ok(uiIncludes(ui, "message:pickMessage"), 'Клиент не передаёт текст выбора на карту');
assert.ok(!viewerIncludes(viewer, 'Выберите десять'), 'На карте остался зашитый текст «десять»');
assert.ok(viewerIncludes(viewer, 'applicationPlacement?.message'), 'Карта не использует текст из события');

// 3. Сервер уже проверяет точное число провинций по настройке.
assert.ok(schema.includes("limit_value:=greatest(1,least(100,(settings->>'province_limit')::integer));"),
  'Сервер не берёт предел из настроек регистрации');
assert.ok(schema.includes("jsonb_array_length(body->'province_ids')<>limit_value"),
  'Сервер не требует точное число провинций');

console.log('PASS: предел выбора провинций берётся из настроек регистрации');
