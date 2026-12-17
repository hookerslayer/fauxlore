import assert from 'node:assert/strict';
import {calculateProvinceEconomy} from '../supabase/functions/province-projection/economy.js';

const province={
  id:1,kind:'land',province_class:'Городок',province_type:'Регион',
  population:100000,development:100,control:100,trade_status:'Отсутствует',slots:['Зерно'],
  layers:{
    states:{name:'Тест',crime:0,corruption:0,urbanization_growth_multiplier:1},
    races:{name:'Люди',id:1},religions:{name:'Правоверие',id:1},resources:{name:'Зерно'}
  }
};
const context=permanent_modifiers=>({permanent_modifiers});
const baseline=calculateProvinceEconomy(province,'Тест',context([]));
assert.ok(baseline.production>0,'базовое производство должно быть ненулевым');
assert.ok(baseline.tradeInfluence>0,'базовое торговое влияние должно быть ненулевым');
assert.ok(baseline.populationGrowth>0,'базовый прирост населения должен быть ненулевым');

const resourceModifier=(key,value,extra={})=>({
  source_kind:'resource',key,value,scope:'Государство',unit:'п.п.',
  target_province_id:null,target_trade_zone_id:null,...extra
});

const grainProduction=calculateProvinceEconomy(province,'Тест',context([
  resourceModifier('production',.25,{scope:'Ресурс:Зерно'})
]));
assert.ok(grainProduction.production>baseline.production,
  'ресурсный модификатор производства должен применяться в проекции');
const otherResourceProduction=calculateProvinceEconomy(province,'Тест',context([
  resourceModifier('production',.25,{scope:'Ресурс:Лес'})
]));
assert.equal(otherResourceProduction.production,baseline.production,
  'производственный модификатор чужого ресурса не должен влиять на Зерно');

const tradeInfluence=calculateProvinceEconomy(province,'Тест',context([
  resourceModifier('trade_influence',.20)
]));
assert.ok(tradeInfluence.tradeInfluence>baseline.tradeInfluence,
  'ресурсный модификатор торгового влияния должен применяться в проекции');

const populationGrowth=calculateProvinceEconomy(province,'Тест',context([
  resourceModifier('population_growth',-.005,{unit:'%'})
]));
assert.ok(populationGrowth.populationGrowth<baseline.populationGrowth,
  'ресурсный модификатор прироста населения должен применяться в проекции');

// Прочие постоянные источники, которые проекция не считает вручную, тоже
// должны работать через общий список постоянных модификаторов.
const trait=calculateProvinceEconomy(province,'Тест',context([
  {source_kind:'trait',source:'Тестовая черта',key:'production',value:.10,scope:'Государство',
    unit:'п.п.',target_province_id:null,target_trade_zone_id:null}
]));
assert.ok(trait.production>baseline.production,'модификатор черты должен применяться в проекции');

const globalModifier=calculateProvinceEconomy(province,'Тест',context([
  {source_kind:'admin_global',source:'Тестовая глобальная',key:'trade_influence',value:.10,
    scope:'Государство',unit:'п.п.',target_province_id:null,target_trade_zone_id:null}
]));
assert.ok(globalModifier.tradeInfluence>baseline.tradeInfluence,
  'глобальный административный модификатор государства должен применяться в проекции');

const zoneScoped=calculateProvinceEconomy(
  {...province,layers:{...province.layers,trade:{id:1,name:'Зона'}}},
  'Тест',
  context([{source_kind:'admin_global',source:'Чужая зона',key:'trade_influence',value:.10,
    scope:'Государство',unit:'п.п.',target_province_id:null,target_trade_zone_id:2}])
);
assert.equal(zoneScoped.tradeInfluence,baseline.tradeInfluence,
  'глобальный модификатор чужой торговой зоны не должен применяться к провинции');

console.log('Resource modifiers in province projection: productions, trade influence, growth: OK');
