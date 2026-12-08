import assert from 'node:assert/strict';
import {requestedModifiers, modifierTypes, modifierGroup, MODIFIER_GROUP_ORDER} from '../modifier-catalog.js';

const keys = Object.keys(requestedModifiers);
const unmapped = keys.filter(key => modifierGroup(key) === 'Прочее');
assert.deepEqual(unmapped, [], `модификаторы без группы: ${unmapped.join(', ')}`);

const defs = keys.map((key, index) => ({key, unit: '%', value: 0, index}));
const types = modifierTypes(defs);
assert.equal(types.length, keys.length, 'потеряны модификаторы при группировке');

let previous = -1;
for (const item of types) {
  const position = MODIFIER_GROUP_ORDER.indexOf(item.group);
  assert.ok(position >= previous, `группы идут не по порядку: ${item.key} (${item.group})`);
  previous = position;
}

const groups = new Set(types.map(item => item.group));
assert.ok(groups.size >= 5, 'слишком мало групп');

console.log(`Modifier groups: OK, ${types.length} модификаторов в ${groups.size} группах`);
