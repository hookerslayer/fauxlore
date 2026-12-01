import assert from 'node:assert/strict';
import {calculateProvinceEconomy,calculateProvinceValue,calculateStateProduction} from '../supabase/functions/province-projection/economy.js';
const province={id:1,kind:'land',name:'Тест',province_class:'Городок',population:1000,development:100,control:100,
  slots:['Зерно','Лес','Соль'],relief:'plains',landform:'forest',soil:'poor',
  layers:{states:{name:'Государство',crime:.1,corruption:.1},races:{name:'Люди',id:1},religions:{name:'Правоверие',id:1},climate:{name:'Умеренный'}}};
const economy=calculateProvinceEconomy(province,'Государство');
assert.equal(economy.slotLines.length,3);
assert.equal(economy.slotLines[0].amount,489);
assert.equal(economy.slotLines[1].amount,160);
assert.equal(economy.slotLines[2].amount,0);
assert.equal(economy.production,649);
assert.equal(calculateProvinceValue(province,'Государство'),5);
const rows=calculateStateProduction([province],'Государство');
assert.equal(rows.find(row=>row.resource==='Зерно').production,489);
assert.equal(rows.find(row=>row.resource==='Лес').production,160);
console.log('Projection slot checks passed');
