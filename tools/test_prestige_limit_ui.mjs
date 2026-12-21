import assert from 'node:assert/strict';
import {modifierGroup, modifierTypes, requestedModifiers} from '../modifier-catalog.js';
import {compactSource, readUiSource, uiIncludes} from './ui-sources.mjs';

assert.deepEqual(requestedModifiers.prestige_limit_flat, ['Лимит ОП', 'ОП']);
assert.equal(modifierGroup('prestige_limit_flat'), 'Престиж и займы');
const types = modifierTypes([
  {key: 'prestige_limit_flat', effect: 'старое имя', unit: 'ед.', value: 0},
]);
assert.equal(types.length, 1, 'модификатор «Лимит ОП» потерян при сборке каталога');
assert.equal(types[0].effect, 'Лимит ОП');
assert.equal(types[0].unit, 'ОП');
assert.equal(types[0].group, 'Престиж и займы');

const ui = readUiSource();
const compact = compactSource(ui);
assert.ok(
  compact.includes('${format(value)}/${format(limit)}ОП'),
  'престиж должен выводиться в формате «текущий/лимит ОП»',
);
assert.ok(
  uiIncludes(ui, 'prestigeRatio(finance.current_prestige, finance.prestige_limit)'),
  'карточка престижа в «Экономике» должна брать лимит с сервера',
);
assert.ok(
  uiIncludes(ui, 'prestigeRatio(data.prestige, data.prestige_limit)'),
  'карточка престижа в «Обзоре» должна брать лимит с сервера',
);
assert.ok(
  !compact.includes('15+10*') && !compact.includes('15 + 10 *'),
  'клиент не должен повторять формулу базового лимита ОП',
);

console.log('Prestige limit UI and modifier catalog: OK');
