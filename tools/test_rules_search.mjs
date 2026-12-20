import {readViewerCss} from './css-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Поиск по правилам: область «все разделы» или «текущий раздел», результаты
// с главой и подразделом, переход к найденному месту и подсветка совпадений.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const rules = read('rules.js');
const css = readViewerCss();
const ui = readUiSource();

// 1. Разметка поиска и выбор области.
assert.ok(rules.includes('class="rules-search"'), 'Нет строки поиска');
assert.ok(rules.includes('class="rules-search-input"'), 'Нет поля поиска');
assert.ok(rules.includes('class="rules-search-scope"'), 'Нет выбора области поиска');
assert.ok(rules.includes('<option value="all">Все разделы</option>') &&
  rules.includes('<option value="current">Текущий раздел</option>'), 'Области поиска не совпадают с задачей');

// 2. Логика: нормализация, поиск по разделам, подсветка.
assert.ok(rules.includes('function normalize(') && rules.includes("replace(/ё/g, 'е')"),
  'Поиск не учитывает ё и е');
assert.ok(rules.includes('function pageSections('), 'Нет разбиения главы на подразделы');
assert.ok(rules.includes('function highlightMatches('), 'Нет подсветки найденного');
assert.ok(rules.includes("searchScope.value === 'current'"), 'Область «текущий раздел» не учитывается');
assert.ok(rules.includes('SEARCH_MIN = 2'), 'Нет минимальной длины запроса');

// 3. Результаты и переход.
assert.ok(rules.includes('class="rules-results"'), 'Нет контейнера результатов');
assert.ok(rules.includes("button.className = 'rules-result'"), 'Нет карточки результата');
assert.ok(rules.includes('void showPage(item.page.key, item.section.slug, query)'),
  'Выбор результата не открывает найденное место');
assert.ok(rules.includes('.rules-search-status'), 'Нет счётчика совпадений');

// 4. Стили и подключение модуля.
for (const selector of ['.rules-search', '.rules-results', '.rules-result', '.rules-match']) {
  assert.ok(css.includes(selector), `Нет стилей ${selector}`);
}
assert.ok(/from '\.\/rules\.js\?v=[a-z0-9-]+'/.test(ui), 'Модуль правил не подключён');

console.log('PASS: поиск по правилам с областью поиска');
