// Регрессия пропавшей кнопки «Разграбить»: состояние выбора провинции должно
// обновляться в ui-core (ядро вычисляется раньше доменных модулей), иначе
// асинхронный renderSelectedRaid видит прошлую ревизию и отбрасывает результат.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const armySource = fs.readFileSync(new URL('../army-ui.js', import.meta.url), 'utf8');
const uiVersion = armySource.match(/from '\.\/ui-core\.js\?v=([^']+)'/)?.[1];
assert.ok(uiVersion, 'не найдена версия ui-core в army-ui.js');

const listeners = new Map();
globalThis.window = {
  FAUXLORE_CONFIG: {backend: 'vps-postgrest'},
  addEventListener(name, fn) {
    if (!listeners.has(name)) listeners.set(name, []);
    listeners.get(name).push(fn);
  },
  dispatchEvent() {},
  innerWidth: 1200,
  innerHeight: 800,
};
globalThis.localStorage = {getItem: () => null, setItem() {}};
globalThis.requestAnimationFrame = () => 1;
globalThis.matchMedia = () => ({matches: false});

class Element {
  constructor(tag = 'div') {
    this.tagName = tag.toUpperCase();
    this.dataset = {};
    this.style = {};
    this.hidden = false;
    this.children = [];
    this.parent = null;
    this.className = '';
    this.classList = {add() {}, remove() {}, toggle() {}, contains: () => false};
  }
  setAttribute() {}
  remove() {
    this.removed = true;
    if (this.parent) this.parent.children = this.parent.children.filter(node => node !== this);
  }
  after(node) {
    const index = this.parent.children.indexOf(this);
    node.parent = this.parent;
    this.parent.children.splice(index + 1, 0, node);
  }
  prepend(node) {
    node.parent = this;
    this.children.unshift(node);
  }
  append(node) {
    node.parent = this;
    this.children.push(node);
  }
  querySelectorAll() {
    return [];
  }
  querySelector(selector) {
    const key = selector
      .slice('[data-'.length, -1)
      .replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());
    return this.children.find(node => key in node.dataset && !node.removed) || null;
  }
}

const elements = new Map();
const make = (id, tag = 'div') => {
  const element = new Element(tag);
  element.id = id;
  elements.set(id, element);
  return element;
};
make('selection');
make('selection-details');
make('legend-drawer');
globalThis.document = {
  getElementById: id => elements.get(id) || null,
  createElement: tag => new Element(tag),
  querySelectorAll: () => [],
  body: new Element('body'),
};

// Тот же относительный порядок вычисления модулей, что и в публичной точке входа:
// ui-core → army-ui (через army-marker-ui) → map-actions-ui.
const core = await import(`../ui-core.js?v=${uiVersion}`);
await import(`../army-ui.js?v=${uiVersion}`);
await import(`../map-actions-ui.js?v=${uiVersion}`);
const {ui} = core;

const stateId = 13;
const provinceWithArmy = {id: 658, kind: 'land', name: 'Провинция 658', layers: {states: {id: null}}};
const emptyProvince = {id: 659, kind: 'land', name: 'Провинция 659', layers: {states: {id: null}}};
const flush = () => new Promise(resolve => setTimeout(resolve, 0));
const details = elements.get('selection-details');
const hasRaid = () => details.children.some(node => 'raid' in node.dataset);
const select = async province => {
  for (const handler of listeners.get('map:selection-changed') || []) handler({detail: province});
  await flush();
};

ui.user = {role: 'player', state_ids: [stateId]};
ui.colonizationMilitaryCache.set(stateId, {
  time: Date.now(),
  promise: Promise.resolve({
    formations: [
      {id: 73, name: 'Первая армия Ансиенте', domain: 'land', active: true, province_id: 658, transported_by: null},
    ],
  }),
});

await select(provinceWithArmy);
assert.equal(ui.selectedProvince?.id, 658, 'выбор провинции не обновился');
assert.ok(hasRaid(), 'для армии в нейтральной провинции 658 нет кнопки «Разграбить»');

await select(emptyProvince);
assert.equal(ui.selectedProvince?.id, 659, 'выбор провинции не обновился');
assert.ok(!hasRaid(), 'кнопка «Разграбить» осталась от прошлой провинции');

console.log('PASS: кнопка «Разграбить» появляется для армии в нейтральной провинции');
