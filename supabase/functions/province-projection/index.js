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
    // Trade and finance use the private projection source after access is checked;
    // loading the public map first would build the same large snapshot twice.
    const needsPublicMap = !stateMode || !['trade','finance'].includes(view);
    const [map, identity] = stateMode
      ? await Promise.all([needsPublicMap ? read('map') : Promise.resolve(null), read('auth/me')])
      : [await read('map'), null];
    if (stateMode) {
      const administrator = identity?.user?.role === 'admin';
      const prefix = administrator ? 'admin' : 'my';
      const states = await read(administrator ? 'admin/states' : 'my/states');
      const state = states.find(item => Number(item.id) === stateId);
      if (!state) return json(403, {error: 'Нет доступа к государству'});
      const indicators = view === 'politics' || view === 'finance'
        ? await read(`${prefix}/states/${stateId}/indicators`)
        : null;
      if (view === 'trade' || view === 'finance') {
        const secret = getEnv('SUPABASE_SERVICE_ROLE_KEY');
        if (!secret) throw new Error('Не настроен серверный ключ прогнозов');
        const [sourceResponse, tradeForecast] = await Promise.all([
          fetchImpl(`${url}/rest/v1/rpc/projection_source_api`, {
            method: 'POST',
            headers: {authorization: `Bearer ${secret}`, apikey: secret, 'Content-Type': 'application/json'},
            body: '{}',
          }),
          read('projection/trade-summary'),
        ]);
        if (!sourceResponse.ok) throw new Error(`Private projection source: ${sourceResponse.status}`);
        const source = await sourceResponse.json();
        // Таблица «Внутренняя торговля» и прогноз зон приходят готовыми из SQL
        // (state_trade_forecast_summary). Здесь только передаём их клиенту.
        const forecast = tradeForecast || {};
        const projection={state_id: stateId, data_revision: source.data_revision,
          live_revision: source.live_revision, resources: forecast.resources || [],
          internal_income: forecast.internal_income || 0,
          estate_income: forecast.estate_income_by_name || {},
          adjusted_internal_income: forecast.adjusted_internal_income || 0,
          adjusted_estate_income: forecast.adjusted_estate_income || {},
          market_income: forecast.market_income || 0,
          zone_income_by_estate: forecast.zone_income_by_estate || {},
          zones: forecast.zones || []};
        if(view==='finance'){
          const serverTax = await read(`${prefix}/states/${stateId}/tax-forecast`);
          if (!serverTax?.buckets) throw new Error('Сервер не вернул прогноз налогов');
          const buckets = ['Корона','Знать','Духовенство','Горожане','Крестьяне'];
          projection.tax_forecast = {
            total: Number(serverTax.total) || 0,
            buckets: Object.fromEntries(buckets.map(name => [name, Number(serverTax.buckets[name]) || 0])),
          };
          projection.indicators=indicators;
          projection.finance=await read(`${prefix}/states/${stateId}/finance-forecast`);
        }
        return json(200,projection);
      }
      if (view === 'politics') {
        const politics = await read(`${prefix}/states/${stateId}/politics`);
        const sqlProjection = await read('projection/politics');
        if (!sqlProjection?.derived || !sqlProjection?.system_effects) {
          throw new Error('Сервер не вернул разбивку политики');
        }
        return json(200, {state_id: stateId, data_revision: map.data_revision,
          live_revision: map.live_revision, politics, indicators,
          derived: sqlProjection.derived, system_effects: sqlProjection.system_effects});
      }
      const provinceRows = await read('projection/province-economy');
      if (!Array.isArray(provinceRows)) throw new Error('Сервер не вернул preview провинций');
      return json(200, {state_id: stateId, data_revision: map.data_revision,
        live_revision: map.live_revision, provinces: provinceRows});
    }
    const province = map.provinces?.find((item) => Number(item.id) === provinceId);
    if (!province || province.kind !== 'land') return json(404, {error: 'Провинция не найдена'});
    const occupied = province.occupation && province.occupation !== province.layers?.states?.name;
    const permitted = occupied
      ? province.occupation_estate_tax_rates != null
      : province.layers?.states?.estate_tax_rates != null;
    if (!permitted) return json(403, {error: 'Нет доступа к экономике провинции'});

    const provinceRows = await read('projection/province-economy');
    const economy = Array.isArray(provinceRows)
      ? provinceRows.find(row => Number(row.id) === provinceId)
      : null;
    if (!economy) throw new Error('Сервер не вернул preview провинции');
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
      value: economy.value,
    });
  } catch (error) {
    console.error('province-projection', error);
    return json(500, {error: 'Не удалось рассчитать показатели провинции'});
  }
}

if (globalThis.Deno?.serve) Deno.serve(handleProvinceProjection);
