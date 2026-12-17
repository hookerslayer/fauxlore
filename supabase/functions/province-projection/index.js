import {calculateProvinceEconomy, calculateProvinceValue, calculateProvinceEstateTaxes, calculateStateProduction, calculateStatePolitics, getEconomyConfig, GROUP_STATUS_EFFECTS, setEconomyConfig} from './economy.js';
import {buildFinanceProjection} from './finance-projection.js';

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Content-Type': 'application/json; charset=utf-8',
};

const json = (status, body) => new Response(JSON.stringify(body), {status, headers});

export async function handleProvinceProjection(request, {
  getEnv = name => globalThis.Deno?.env.get(name),
  fetchImpl = globalThis.fetch,
} = {}) {
  if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers});
  if (request.method !== 'POST') return json(405, {error: 'Метод не поддерживается'});
  const authorization = request.headers.get('authorization');
  const apikey = request.headers.get('apikey');
  if (!authorization?.startsWith('Bearer ') || !apikey) return json(401, {error: 'Нужна авторизация'});

  let provinceId, stateId, view;
  try {
    const payload = await request.json();
    provinceId = Number(payload?.province_id);
    stateId = Number(payload?.state_id);
    view = payload?.view || 'provinces';
  } catch {
    return json(400, {error: 'Некорректный запрос'});
  }
  const provinceMode = Number.isSafeInteger(provinceId) && provinceId > 0 && provinceId < 16777216;
  const stateMode = Number.isSafeInteger(stateId) && stateId > 0 && stateId < 16777216;
  if (provinceMode === stateMode) {
    return json(400, {error: 'Укажите ID провинции или государства'});
  }
  if (stateMode && !['provinces','politics','trade','finance'].includes(view)) return json(400, {error: 'Неизвестный вид расчёта'});

  try {
    const url = getEnv('SUPABASE_URL');
    if (!url) throw new Error('Не настроен адрес базы');
    const read = async path => {
      const response = await fetchImpl(`${url}/rest/v1/rpc/fauxlore_api`, {
      method: 'POST',
      headers: {authorization, apikey, 'Content-Type': 'application/json'},
      body: JSON.stringify({path, method: 'GET', body: {}, request_id: null}),
      });
      if (!response.ok) throw new Error(`RPC ${path}: ${response.status}`);
      return response.json();
    };
    const readRpc = async (name,args) => {
      const response=await fetchImpl(`${url}/rest/v1/rpc/${name}`,{
        method:'POST',headers:{authorization,apikey,'Content-Type':'application/json'},body:JSON.stringify(args),
      });
      if(!response.ok)throw new Error(`RPC ${name}: ${response.status}`);
      return response.json();
    };
    // Trade and finance use the private projection source after access is checked;
    // loading the public map first would build the same large snapshot twice.
    const needsPublicMap = !stateMode || !['trade','finance'].includes(view);
    const [map, identity] = stateMode
      ? await Promise.all([needsPublicMap ? read('map') : Promise.resolve(null), read('auth/me')])
      : [await read('map'), null];
    if (map) setEconomyConfig(map.economy_config);
    if (stateMode) {
      const administrator = identity?.user?.role === 'admin';
      const prefix = administrator ? 'admin' : 'my';
      const states = await read(administrator ? 'admin/states' : 'my/states');
      const state = states.find(item => Number(item.id) === stateId);
      if (!state) return json(403, {error: 'Нет доступа к государству'});
      const indicators = await read(`${prefix}/states/${stateId}/indicators`);
      const context = {...state, permanent_modifiers: indicators.permanent_modifiers || [], estate_loyalties: indicators.estate_loyalties || []};
      if (view === 'trade' || view === 'finance') {
        const secret = getEnv('SUPABASE_SERVICE_ROLE_KEY');
        if (!secret) throw new Error('Не настроен серверный ключ прогнозов');
        const [sourceResponse, overview, estateRates] = await Promise.all([
          fetchImpl(`${url}/rest/v1/rpc/projection_source_api`, {
            method: 'POST',
            headers: {authorization: `Bearer ${secret}`, apikey: secret, 'Content-Type': 'application/json'},
            body: '{}',
          }),
          read(`${prefix}/states/${stateId}/trade-overview`),
          read(`${prefix}/states/${stateId}/estate-tax-rates`),
        ]);
        if (!sourceResponse.ok) throw new Error(`Private projection source: ${sourceResponse.status}`);
        const source = await sourceResponse.json();
        setEconomyConfig(source.economy_config);
        const serverTax = await read(`${prefix}/states/${stateId}/tax-forecast`).catch(() => null);
        const allProvinces = source.provinces || [];
        const owned = allProvinces.filter(province => province.kind === 'land' &&
          (Number(province.layers?.states?.id) === stateId || province.occupation === state.name));
        // Таблица «Внутренняя торговля» и прогноз зон приходят готовыми из SQL
        // (state_trade_forecast_summary). Здесь только передаём их клиенту.
        const tradeForecast = overview.trade_forecast || {};
        const rates = Object.fromEntries((estateRates.groups || []).map(group => [group.estate, Number(group.rate)]));
        const buckets = ['Корона','Знать','Духовенство','Горожане','Крестьяне'];
        const taxForecast = {total: 0, buckets: Object.fromEntries(buckets.map(name => [name, 0]))};
        if (serverTax?.estates?.length) {
          for (const row of serverTax.estates) {
            const name = row.estate;
            if (!(name in taxForecast.buckets)) continue;
            const amount = Number(row.amount) || 0;
            taxForecast.buckets[name] += amount;
            taxForecast.total += amount;
          }
        } else {
          const estateOrder = ['Знать','Духовенство','Горожане','Крестьяне'];
          const authorityStatus = {Династия:['Ключевое','Значимое','Бесправное','Бесправное'],Магистрат:['Значимое','Ключевое','Ключевое','Бесправное'],Клир:['Бесправное','Ключевое','Бесправное','Бесправное'],Диктат:['Бесправное','Значимое','Бесправное','Бесправное'],Вече:['Бесправное','Значимое','Значимое','Ключевое']};
          const economyStatus = {Крепостничество:['Ключевое','—','—','Бесправное'],Гильдии:['—','—','Ключевое','—'],Адмиралтейство:['—','—','Ключевое','—'],Корсарство:['—','—','Значимое','—'],Работорговля:['—','—','—','Бесправное']};
          for (const province of owned) {
            const ownerMatch = Number(province.layers?.states?.id) === stateId;
            const layers = {...province.layers};
            if (ownerMatch) layers.states = {...layers.states, estate_tax_rates: rates};
            const adjusted = {...province, layers, ...(!ownerMatch ? {occupation_estate_tax_rates: rates} : {})};
            const lines = calculateProvinceEstateTaxes(adjusted, state.name, context);
            if (!lines) continue;
            for (const [estate, line] of Object.entries(lines)) {
              taxForecast.total += line.net;
              const index = estateOrder.indexOf(estate);
              const economic = economyStatus[context.principles?.economy]?.[index];
              const status = economic && economic !== '—' ? economic : (authorityStatus[context.principles?.authority]?.[index] || '—');
              const greed = Number(getEconomyConfig().estateTaxGreed?.[`${status}|${estate}`] ?? 0);
              const center = Math.floor(line.net * (1 - greed));
              taxForecast.buckets['Корона'] += center;
              taxForecast.buckets[estate] += line.net - center;
            }
          }
        }
        taxForecast.total = Math.floor(taxForecast.total);
        for (const name of buckets) taxForecast.buckets[name] = Math.floor(taxForecast.buckets[name]);
        const projection={state_id: stateId, data_revision: source.data_revision,
          live_revision: source.live_revision, resources: tradeForecast.resources || [],
          internal_income: tradeForecast.internal_income || 0,
          estate_income: tradeForecast.estate_income_by_name || {},
          adjusted_internal_income: tradeForecast.adjusted_internal_income || 0,
          adjusted_estate_income: tradeForecast.adjusted_estate_income || {},
          market_income: tradeForecast.market_income || 0,
          zone_income_by_estate: tradeForecast.zone_income_by_estate || {},
          tax_forecast: taxForecast, zones: tradeForecast.zones || []};
        if(view==='finance'){
          projection.indicators=indicators;
          const [taxRates,agreements,colonyData,militaryData]=await Promise.all([
            read(`${prefix}/states/${stateId}/tax-rates`),read('my/trade-agreements'),
            readRpc('colonization_api',{action:'snapshot',target_state:stateId,payload:{}}),
            readRpc('military_api',{action:'upkeep_snapshot',target_state:stateId,payload:{}}),
          ]);
          projection.finance=buildFinanceProjection({stateId,taxForecast,tradeProjection:projection,
            agreements,colonyData,taxRates,indicators,militaryData});
        }
        return json(200,projection);
      }
      const stateProvinces = map.provinces.filter(province =>
        province.kind === 'land' && (Number(province.layers?.states?.id) === stateId || province.occupation === state.name)
      );
      if (view === 'politics') {
        const politics = await read(`${prefix}/states/${stateId}/politics`);
        const derived = calculateStatePolitics(stateProvinces, politics, state.name,
          {...context, corruption: indicators.corruption});
        for (const breakdown of [derived.raceModifierBreakdown, derived.religionModifierBreakdown]) {
          for (const group of Object.values(breakdown)) group.statusEffects = GROUP_STATUS_EFFECTS[group.status] || GROUP_STATUS_EFFECTS.Невмешательство;
        }
        const effects = getEconomyConfig().stateEffects || {};
        const crime = Number(indicators.crime || 0), corruption = Number(indicators.corruption || 0);
        const peasant = derived.estateModifierBreakdown['Крестьяне'];
        const systemEffects = {
          crimeTaxPenalty: Number(effects.crimeTaxPenalty ?? .25),
          crimePopulationPenalty: Number(effects.crimePopulationPenalty ?? .5),
          crimeRecruitBonus: Number(effects.crimeRecruitBonus ?? .5),
          corruptionTaxPenalty: Number(effects.corruptionTaxPenalty ?? 1),
          productionMultiplier: 1 - crime,
          crimeTaxMultiplier: 1 - crime * Number(effects.crimeTaxPenalty ?? .25),
          crimePopulationMultiplier: 1 - crime * Number(effects.crimePopulationPenalty ?? .5),
          crimeRecruitMultiplier: 1 + crime * Number(effects.crimeRecruitBonus ?? .5),
          corruptionTaxMultiplier: 1 - corruption * Number(effects.corruptionTaxPenalty ?? 1),
          corruptionLoyaltyBonus: Math.min(Number(effects.corruptionLoyaltyCap ?? .15), corruption / Number(effects.corruptionLoyaltyDivisor ?? 6)),
          urbanGrowthMultiplier: Number(indicators.urbanization_growth_multiplier ?? 1),
          peasantRawLoyalty: peasant ? peasant.baseLoyalty + peasant.influence - peasant.ambition - peasant.taxAdjustment + peasant.corruptionBonus + peasant.principleLoyalty : 0,
        };
        return json(200, {state_id: stateId, data_revision: map.data_revision,
          live_revision: map.live_revision, politics, indicators, derived, system_effects: systemEffects});
      }
      const projections = stateProvinces.map(province => ({
        id: province.id,
        ...calculateProvinceEconomy(province, state.name, context),
        value: calculateProvinceValue(province, state.name, context),
      }));
      return json(200, {state_id: stateId, data_revision: map.data_revision,
        live_revision: map.live_revision, provinces: projections,
        production_rows: calculateStateProduction(stateProvinces, state.name, context)});
    }
    const province = map.provinces?.find((item) => Number(item.id) === provinceId);
    if (!province || province.kind !== 'land') return json(404, {error: 'Провинция не найдена'});
    const occupied = province.occupation && province.occupation !== province.layers?.states?.name;
    const permitted = occupied
      ? province.occupation_estate_tax_rates != null
      : province.layers?.states?.estate_tax_rates != null;
    if (!permitted) return json(403, {error: 'Нет доступа к экономике провинции'});

    const localModifiers=await readRpc('local_events_api',{action:'projection',payload:{province_id:provinceId}});
    let provinceContext={permanent_modifiers:localModifiers};
    try {
      const caller=await read('auth/me'),administrator=caller?.user?.role==='admin',prefix=administrator?'admin':'my';
      const states=await read(administrator?'admin/states':'my/states');
      const controlledName=occupied?province.occupation:province.layers?.states?.name;
      const state=states.find(item=>item.name===controlledName);
      if(state){
        const indicators=await read(`${prefix}/states/${Number(state.id)}/indicators`);
        provinceContext={...state,permanent_modifiers:[...(indicators.permanent_modifiers||[]).filter(item=>item.local_event_id==null),...localModifiers]};
      }
    } catch { /* Keep public local-event projection when private state data is unavailable. */ }
    const economy = calculateProvinceEconomy(province,province?.layers?.states?.name,provinceContext);
    const value = calculateProvinceValue(province,province?.layers?.states?.name,provinceContext);
    return json(200, {
      province_id: provinceId,
      data_revision: map.data_revision,
      live_revision: map.live_revision,
      currentControl: economy.currentControl,
      effectiveControl: economy.effectiveControl,
      productionControl: economy.productionControl,
      controlCap: economy.controlCap,
      populationGrowth: economy.populationGrowth,
      taxes: economy.taxes,
      production: economy.production,
      tradeInfluence: economy.tradeInfluence,
      recruitGrowth: economy.recruitGrowth,
      recruitLimit: economy.recruitLimit,
      value,
    });
  } catch (error) {
    console.error('province-projection', error);
    return json(500, {error: 'Не удалось рассчитать показатели провинции'});
  }
}

if (globalThis.Deno?.serve) Deno.serve(handleProvinceProjection);
