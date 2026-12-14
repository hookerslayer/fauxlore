import assert from 'node:assert/strict';
import {ECONOMY_RESOURCES,calculateProvinceEconomy,calculateProvinceValue,calculateStateProduction} from '../supabase/functions/province-projection/economy.js';
const projectCoefficient=name=>ECONOMY_RESOURCES.find(resource=>resource.name===name)?.production;
assert.equal(projectCoefficient('Зерно'),.4);
assert.equal(projectCoefficient('Лес'),.2);
assert.equal(projectCoefficient('Морепродукты'),.25);
assert.equal(projectCoefficient('Животноводство'),.15);
assert.equal(projectCoefficient('Фрукты'),.1);
assert.equal(projectCoefficient('Селитра'),.05);
const province={id:1,kind:'land',name:'Тест',province_class:'Городок',population:1000,development:100,control:100,
  slots:['Зерно','Лес','Соль'],relief:'plains',landform:'forest',soil:'poor',
  layers:{states:{name:'Государство',crime:.1,corruption:.1},races:{name:'Люди',id:1},religions:{name:'Правоверие',id:1},climate:{name:'Умеренный'}}};
const economy=calculateProvinceEconomy(province,'Государство');
assert.equal(economy.effectiveControl,100);
assert.equal(economy.productionControl,80,'Production control must be capped by province type');
assert.equal(economy.controlCap,80);
assert.equal(economy.slotLines.length,3);
assert.equal(economy.slotLines[0].amount,195);
assert.equal(economy.slotLines[1].amount,85);
assert.equal(economy.slotLines[2].amount,107);
assert.equal(economy.production,708);
assert.equal(calculateProvinceValue(province,'Государство'),5);
const rows=calculateStateProduction([province],'Государство');
assert.equal(rows.find(row=>row.resource==='Зерно').production,195);
assert.equal(rows.find(row=>row.resource==='Лес').production,85);
console.log('Projection slot checks passed');
