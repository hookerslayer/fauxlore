// Проверяет, что ui.js разбит на модули по разделам, все они попадают в
// публичную сборку, граф импортов ацикличен и длинные строки отформатированы.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {UI_MODULE_FILES, readUiFiles} from './ui-sources.mjs';
import {VIEWER_MODULE_FILES, readViewerSource} from './viewer-sources.mjs';

const files = readUiFiles();
const build = fs.readFileSync(new URL('./build_supabase_site.py', import.meta.url), 'utf8');

for (const name of UI_MODULE_FILES) {
  assert.ok(build.includes(`'${name}'`), `Модуль ${name} не попадает в публичную сборку`);
}

const expectedSections = {
  'economy-ui.js': ['renderStateEconomy', 'renderEconomyMenu'],
  'economy-config-ui.js': ['economyConfigMarkup', 'renderEconomyConstants', 'loadTaxEditor'],
  'trade-ui.js': ['renderTradeDashboard', 'renderTradeAgreements'],
  'trade-proposal-ui.js': ['renderTradeProposal', 'tradeTermsText'],
  'diplomacy-ui.js': ['renderDynasticDiplomacy', 'hydrateDiplomacyFlags'],
  'army-ui.js': ['armyBudgetMarkup', 'openFortDialog', 'renderSelectedRaid'],
  'army-formations-ui.js': ['closeMilitaryMapPopover'],
  'army-siege-ui.js': ['mountSiegePanel'],
  'army-marker-ui.js': ['map:marker-selected'],
  'admin-ui.js': ['renderMasterPage', 'renderMasterTab'],
  'admin-modifiers-ui.js': ['renderAdminModifierEditor'],
  'admin-users-ui.js': ['renderAdminUsers', 'renderAdminApplications'],
  'admin-map-ui.js': ['markerCreateMarkup', 'bulkRulesMarkup'],
  'state-ui.js': ['renderStateDetails'],
  'state-dynasty-ui.js': ['renderStateDynastyTab'],
  'state-panels-ui.js': ['renderTurnLimits', 'renderStateJournal', 'renderStateRatings'],
  'state-modifiers-ui.js': ['renderStateModifierTab'],
  'state-list-ui.js': ['renderStatesContent', 'renderStatesMenu'],
  'state-province-names-ui.js': ['bindProvinceNameEditor'],
  'account-ui.js': ['renderProfile', 'renderAuth', 'renderNotifications'],
  'ui-core.js': ['showStatus', 'stateProvinceProjectionApi'],
};
for (const [name, symbols] of Object.entries(expectedSections)) {
  for (const symbol of symbols) {
    assert.ok(files[name].includes(symbol), `${name}: потерян символ ${symbol}`);
  }
}

// ui.js остаётся точкой входа и не содержит реализацию разделов.
const entry = files['ui.js'];
assert.ok(entry.includes("from './ui-core.js?v="), 'ui.js не подключает общее ядро интерфейса');
for (const moved of ['function renderTradeDashboard', 'function renderStateEconomy', 'function renderMasterPage']) {
  assert.ok(!entry.includes(moved), `ui.js всё ещё содержит ${moved}`);
}

// Длинные строки кода разбиты: физическая строка не длиннее 120 символов.
for (const [name, source] of Object.entries(files)) {
  const tooLong = source.split('\n').findIndex(line => line.length > 120);
  assert.equal(tooLong, -1, `${name}:${tooLong + 1}: строка длиннее 120 символов`);
}

// Импорты между модулями интерфейса не должны образовывать циклов.
const graph = new Map();
for (const [name, source] of Object.entries(files)) {
  const deps = [...source.matchAll(/(?:from|import)\s*['"]\.\/([^'"?]+\.js)/g)].map(match => match[1]);
  graph.set(name, deps.filter(dep => UI_MODULE_FILES.includes(dep)));
}
const reachable = new Set();
function mark(name) {
  if (reachable.has(name)) return;
  reachable.add(name);
  for (const dep of graph.get(name) || []) mark(dep);
}
mark('ui.js');
for (const name of UI_MODULE_FILES) {
  assert.ok(reachable.has(name), `Модуль ${name} не подключён к точке входа ui.js`);
}
const visiting = new Set();
const visited = new Set();
function visit(name, trail) {
  if (visiting.has(name)) throw new Error(`Цикл импортов интерфейса: ${[...trail, name].join(' → ')}`);
  if (visited.has(name)) return;
  visiting.add(name);
  for (const dep of graph.get(name) || []) visit(dep, [...trail, name]);
  visiting.delete(name);
  visited.add(name);
}
for (const name of UI_MODULE_FILES) visit(name, []);

// viewer.js и его модули: сборка, длина строк и ацикличность импортов.
const viewerFiles = Object.fromEntries(
  VIEWER_MODULE_FILES.map(name => [name, fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8')]),
);
assert.equal(readViewerSource(), VIEWER_MODULE_FILES.map(name => viewerFiles[name]).join('\n'));
for (const name of VIEWER_MODULE_FILES) {
  assert.ok(build.includes(`'${name}'`), `Модуль ${name} не попадает в публичную сборку`);
  const source = viewerFiles[name];
  const tooLong = source.split('\n').findIndex(line => line.length > 120);
  assert.equal(tooLong, -1, `${name}:${tooLong + 1}: строка длиннее 120 символов`);
}
for (const part of ['viewer-base.css', 'viewer-shell.css', 'viewer-sections.css']) {
  assert.ok(build.includes(`'${part}'`), `Часть стилей ${part} не попадает в публичную сборку`);
  assert.ok(fs.existsSync(new URL(`../${part}`, import.meta.url)), `Нет части стилей ${part}`);
}
const viewerGraph = new Map(
  Object.entries(viewerFiles).map(([name, source]) => [
    name,
    [...source.matchAll(/(?:from|import)\s*['"]\.\/([^'"?]+\.js)/g)]
      .map(match => match[1])
      .filter(dep => VIEWER_MODULE_FILES.includes(dep)),
  ]),
);
const viewerReachable = new Set();
function markViewer(name) {
  if (viewerReachable.has(name)) return;
  viewerReachable.add(name);
  for (const dep of viewerGraph.get(name) || []) markViewer(dep);
}
markViewer('viewer.js');
for (const name of VIEWER_MODULE_FILES) assert.ok(viewerReachable.has(name), `Модуль ${name} не подключён к viewer.js`);
const viewerVisiting = new Set();
const viewerVisited = new Set();
function visitViewer(name, trail) {
  if (viewerVisiting.has(name)) throw new Error(`Цикл импортов карты: ${[...trail, name].join(' → ')}`);
  if (viewerVisited.has(name)) return;
  viewerVisiting.add(name);
  for (const dep of viewerGraph.get(name) || []) visitViewer(dep, [...trail, name]);
  viewerVisiting.delete(name);
  viewerVisited.add(name);
}
for (const name of VIEWER_MODULE_FILES) visitViewer(name, []);

console.log('PASS: ui.js и viewer.js разбиты на модули, сборка полна, строки ≤ 120, импорты без циклов');
