// Мобильная карточка провинции: только одна встроенная форма за раз,
// шапка с крестиком не уезжает, карточка не заходит под верхнюю панель.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const ui = read('ui.js');
const viewer = read('viewer.js');
const css = read('retro.css');

// 1. Одна встроенная форма: перед открытием новой удаляются все прежние.
assert.ok(ui.includes('function clearSelectionInlines()'), 'Нет общего закрытия встроенных форм');
assert.ok(ui.includes("querySelectorAll(':scope > .colonization-inline')"), 'Удаляются не все встроенные формы');
assert.ok(/function openRaidDialog\(province,stateId,armies\)\{\s*const selection=clearSelectionInlines\(\);/.test(ui),
  'Набег не закрывает другие формы');
assert.ok(/async function openConquestDialog\(province,stateId\)\{\s*clearSelectionInlines\(\);/.test(ui),
  'Завоевание не закрывает другие формы');
assert.ok(ui.includes("const selection=clearSelectionInlines();selection.classList.add('colonization-open');"),
  'Колонизация не закрывает другие формы');
assert.ok(ui.includes("$('raid-inline')?.remove();$('conquest-inline')?.remove();"),
  'Смена провинции не закрывает набег и завоевание');

// 2. Карточка не уходит под шапку и сбрасывает прокрутку.
assert.ok(ui.includes('const bottomOffset=parseFloat(card.style.bottom)||12;'), 'Не учитывается подъём карточки');
assert.ok(ui.includes('card.style.maxHeight=`${Math.max(140,innerHeight-bottomOffset-shellTop)}px`;'),
  'Высота карточки не ограничена пространством под шапкой');
assert.ok(viewer.includes("$('selection').scrollTop = 0;"), 'Новая карточка не сбрасывает прокрутку');
assert.ok(/emitSelectedGarrisonInfo\(\);\r?\n  if\(\$\('province-id'\)\)\$\('province-id'\)\.value = id;\r?\n  \/\/ Новая карточка/.test(viewer),
  'Сброс прокрутки не в select()');

// 3. Шапка карточки закреплена, встроенная форма не прокручивает карточку целиком.
assert.ok(css.includes('body.retro-ui .selection header{padding:2px 0 5px;border-bottom:1px solid #504945;background:#32302f;position:sticky;top:0;z-index:2}'),
  'Шапка карточки не закреплена');
assert.ok(css.includes('body.retro-ui .selection.colonization-open{overflow:hidden}'),
  'Карточка с встроенной формой всё ещё прокручивается целиком');

console.log('PASS: мобильная карточка провинции и встроенные формы');
