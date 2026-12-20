import assert from 'node:assert/strict';

let handler;
globalThis.Deno={serve(callback){handler=callback;},env:{get(key){return key==='SUPABASE_URL'?'https://example.supabase.co':key==='SUPABASE_SERVICE_ROLE_KEY'?'service-test-key':undefined;}}};
const province={id:42,kind:'land',province_class:'Поселение',province_type:'Регион',population:1000,development:100,control:50,
  trade_status:'Отсутствует',layers:{states:{id:5,name:'Тест',crime:0,corruption:0,
    estate_tax_rates:{Знать:10,Духовенство:1,Горожане:3,Крестьяне:1}},
    races:{id:1,name:'Люди'},religions:{id:1,name:'Правоверие'},resources:{name:'Зерно'}}};
let map={data_revision:7,live_revision:9,provinces:[province]};
let role='admin';
let localProjection=[],indicatorModifiers=[];
let privateReads=0, mapReads=0;
const politicsProjection={derived:{estateInfluence:{'Крестьяне':0.1},estatePopulations:{'Крестьяне':100},
  estateModifierBreakdown:{'Крестьяне':{}},raceModifierBreakdown:{},religionModifierBreakdown:{}},
system_effects:{crimeTaxMultiplier:0.9}};
const financeForecast={treasury_income_rows:[['Налоговые поступления',1000]],treasury_expense_rows:[
  ['Содержание армии и флота',60],['Содержание портов',280],['Содержание колоний',1400]],
estate_budget:{'Корона':{expense:1840}},army_by_estate:{'Знать':40},trade_gold_in:20,trade_gold_out:100,
sponsor_garrison:{'Знать':40},current_treasury:1000};
const provincePreview=[{id:42,currentControl:50,effectiveControl:50,productionControl:50,controlCap:60,
  populationGrowth:0,taxes:10,production:100,tradeInfluence:1,recruitGrowth:1,recruitLimit:10,value:5}];
globalThis.fetch=async (_url,options)=>{
  if(String(_url).endsWith('/local_events_api'))return new Response(JSON.stringify(localProjection),{status:200,headers:{'Content-Type':'application/json'}});
  if(String(_url).endsWith('/military_api'))return new Response(JSON.stringify({upkeep_breakdown:{army:60,ports:280,garrison_by_estate:{Знать:40}}}),{status:200,headers:{'Content-Type':'application/json'}});
  assert.ok(!String(_url).endsWith('/garrison_api'),'Finance must not request the unused garrison snapshot');
  if(String(_url).endsWith('/colonization_api'))return new Response(JSON.stringify({missions:[{id:1,upkeep_per_turn:1400}]}),{status:200,headers:{'Content-Type':'application/json'}});
  if(String(_url).endsWith('/projection_source_api')){
    privateReads++;
    assert.equal(options.headers.apikey,'service-test-key');
    const sharedZone={id:1,name:'Тестовая зона'};
    const own={...province,layers:{...province.layers,trade:sharedZone}};
    const foreign={...province,id:43,layers:{...province.layers,states:{id:6,name:'Чужое государство'},trade:sharedZone}};
    return new Response(JSON.stringify({...map,provinces:[own,foreign]}),{status:200,headers:{'Content-Type':'application/json'}});
  }
  const path=JSON.parse(options.body).path;
  if(path==='map')mapReads++;
  const data=path==='map'?map:path==='auth/me'?{user:{role}}:
    path==='admin/states'||path==='my/states'?[{id:5,name:'Тест',principles:{}}]:
    path==='admin/states/5/indicators'||path==='my/states/5/indicators'?{permanent_modifiers:indicatorModifiers,corruption:0}:
    path==='admin/states/5/politics'||path==='my/states/5/politics'?[]:
    path==='projection/trade-summary'?{
      resources:[{resource_name:'Зерно',production:100,consumption:80,balance:20,available:20,keep_percent:100,contract_import:0,zone_import:0,contract_export:0,zone_export:0,base_price:1,dynamic_price:1,price_trend:'stable',duty_income:10}],
      internal_income:10,estate_income_by_name:{Корона:10,Знать:0,Духовенство:0,Горожане:0,Крестьяне:0},
      adjusted_internal_income:10,adjusted_estate_income:{Корона:10,Знать:0,Духовенство:0,Горожане:0,Крестьяне:0},
      market_income:120,zone_income_by_estate:{Корона:18,Знать:12,Духовенство:6,Горожане:78,Крестьяне:6},
      zones:[{id:1,name:'Тестовая зона',resources:[],participants:[
        {state_id:5,state_name:'Тест',influence:10,share:.25,local_income:40,export_income:0},
        {state_id:6,state_name:'Чужое государство',influence:30,share:.75,local_income:null,export_income:null}]}]}:
    path==='admin/states/5/estate-tax-rates'||path==='my/states/5/estate-tax-rates'?{groups:[{estate:'Знать',rate:10},{estate:'Духовенство',rate:1},{estate:'Горожане',rate:3},{estate:'Крестьяне',rate:1}]}:
    path==='admin/states/5/tax-forecast'||path==='my/states/5/tax-forecast'?{state_id:5,
      estates:[{estate:'Корона',amount:1000},{estate:'Знать',amount:100},{estate:'Духовенство',amount:50},
        {estate:'Горожане',amount:200},{estate:'Крестьяне',amount:50}],
      buckets:{Корона:1000,Знать:100,Духовенство:50,Горожане:200,Крестьяне:50},total:1400}:
    path==='projection/politics'?politicsProjection:
    path==='projection/province-economy'?provincePreview:
    path==='admin/states/5/finance-forecast'||path==='my/states/5/finance-forecast'?financeForecast:
    path==='admin/states/5/tax-rates'||path==='my/states/5/tax-rates'?{buckets:{Корона:1000},prestige:10,army_upkeep_forecast:100}:
    path==='my/trade-agreements'?{agreements:[{status:'accepted',from_state_id:5,to_state_id:6,terms:{from_gold:100,to_gold:20}}]}:
    path==='admin/states/5/trade-duty'||path==='my/states/5/trade-duty'?{rate:15}:null;
  assert.notEqual(data,null,`Unexpected RPC ${path}`);
  return new Response(JSON.stringify(data),{status:200,headers:{'Content-Type':'application/json'}});
};
await import('../supabase/functions/province-projection/index.js');
const call=body=>handler(new Request('https://example.test/province-projection',{
  method:'POST',headers:{authorization:'Bearer test-jwt',apikey:'sb_publishable_test'},body:JSON.stringify(body),
}));

const first=await call({province_id:42});
assert.equal(first.status,200);
const result=await first.json();
assert.equal(result.province_id,42);
assert.equal(result.data_revision,7);
assert.equal(result.live_revision,9);
assert.equal(result.currentControl,50);
assert.equal(result.effectiveControl,50);
assert.equal(typeof result.taxes,'number');
const forged=await (await call({province_id:42,population:999999999,estate_tax_rates:{Знать:999999}})).json();
assert.deepEqual(forged,result,'Client-supplied economic inputs must be ignored');
const state=await (await call({state_id:5})).json();
assert.equal(state.provinces.length,1);
assert.equal(state.provinces[0].id,42);
assert.equal(state.provinces[0].productionControl,50);
assert.equal(state.provinces[0].controlCap,60);
assert.equal(typeof state.provinces[0].taxes,'number');
const politics=await (await call({state_id:5,view:'politics'})).json();
assert.equal(typeof politics.derived.estateInfluence['Крестьяне'],'number');
assert.equal(typeof politics.derived.estatePopulations['Крестьяне'],'number');
assert.equal(typeof politics.system_effects.crimeTaxMultiplier,'number');
const mapReadsBeforeTrade=mapReads;
const trade=await (await call({state_id:5,view:'trade'})).json();
assert.equal(Array.isArray(trade.resources),true);
assert.equal(Array.isArray(trade.zones),true);
assert.equal(trade.tax_forecast,undefined,'Trade view does not fetch unused tax-forecast');
assert.equal(typeof trade.adjusted_internal_income,'number');
assert.equal(typeof trade.market_income,'number');
assert.equal(typeof trade.zone_income_by_estate['Корона'],'number');
const finance=await (await call({state_id:5,view:'finance'})).json();
assert.equal(typeof finance.tax_forecast.buckets['Корона'],'number');
assert.deepEqual(finance.indicators,{permanent_modifiers:indicatorModifiers,corruption:0},
  'Finance reuses and returns the same server-calculated indicators');
const expenseRows=Object.fromEntries(finance.finance.treasury_expense_rows);
assert.equal(expenseRows['Содержание армии и флота'],60);
assert.equal(expenseRows['Содержание портов'],280);
assert.equal(expenseRows['Содержание колоний'],1400);
assert.equal(finance.finance.estate_budget['Корона'].expense,1840);
assert.equal(finance.finance.army_by_estate['Знать'],40);
assert.equal(finance.finance.trade_gold_in,20);
assert.equal(finance.finance.trade_gold_out,100);
assert.equal(finance.finance.sponsor_garrison['Знать'],40);
assert.equal(finance.finance.current_treasury,1000);
assert.equal(trade.zones.length,1);
assert.equal(trade.zones[0].participants.find(p=>p.state_id===6).local_income,null);
assert.equal(typeof trade.zones[0].participants.find(p=>p.state_id===5).local_income,'number');
assert.equal(privateReads,2);
assert.equal(mapReads,mapReadsBeforeTrade,'Trade and finance must not request the unused public map');
assert.equal((await call({state_id:6})).status,403);
assert.equal((await call({state_id:6,view:'trade'})).status,403);
assert.equal(privateReads,2,'Forbidden state must not access the private map');
role='player';
assert.equal((await call({state_id:5})).status,200);
map={data_revision:7,live_revision:9,provinces:[{...province,layers:{...province.layers,states:{id:5,name:'Тест'}}}]};
assert.equal((await call({province_id:42})).status,403);
assert.equal((await call({province_id:43})).status,404);
assert.equal((await handler(new Request('https://example.test/province-projection',{method:'POST',body:'{}'}))).status,401);
console.log('Province projection: authorized read, forbidden read, unknown province and forged inputs passed');
