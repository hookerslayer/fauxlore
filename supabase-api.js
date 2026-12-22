export const isSupabaseBackend = ['supabase', 'vps-preview', 'vps', 'vps-postgrest'].includes(window.FAUXLORE_CONFIG?.backend);
let clientPromise;
const inflight = new Map();

export async function localEventsApi(action,payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('local_events_api',{action,payload});
  if(error)throw new Error(error.message||'Не удалось загрузить местные события');
  return data;
}

export async function neutralForcesApi(action,payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('neutral_forces_api',{action,payload});
  if(error)throw new Error(error.message||'Не удалось выполнить действие нейтральных сил');
  return data;
}

export async function adminRollbackApi(action,payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('admin_rollback_api',{action,payload});
  if(error)throw new Error(error.message||'Не удалось отменить действие');
  return data;
}

async function client() {
  if (!clientPromise) clientPromise = (async () => {
    const config = window.FAUXLORE_CONFIG;
    if (config?.backend === 'vps-postgrest') {
      const {createPostgrestClient} = await import('./vps-postgrest-client.js?v=battle-admin-20261222');
      return createPostgrestClient();
    }
    if (config?.backend === 'vps-preview') {
      const {createPreviewClient} = await import('./vps-preview-client.js');
      return createPreviewClient();
    }
    if (config?.backend === 'vps') {
      const {createVpsClient} = await import('./vps-client.js');
      return createVpsClient();
    }
    if (!/^https:\/\/[a-z0-9]+\.supabase\.co$/.test(config?.supabaseUrl || '') || !config?.supabasePublishableKey?.startsWith('sb_publishable_')) {
      throw new Error('Не настроено подключение к Supabase');
    }
    if (!window.supabase) await new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = new URL('./assets/vendor/supabase-2.118.0.js', import.meta.url).href;
      script.onload = resolve;
      script.onerror = () => reject(new Error('Не удалось загрузить клиент авторизации'));
      document.head.append(script);
    });
    return window.supabase.createClient(config.supabaseUrl, config.supabasePublishableKey, {
      auth: { flowType: 'pkce', detectSessionInUrl: false, persistSession: true, autoRefreshToken: true },
    });
  })().catch(error => { clientPromise = null; throw error; });
  return clientPromise;
}

async function request(path, options) {
  const db = await client();
  if (path === 'map/revision') {
    const { data, error } = await db.rpc('map_revision_api');
    if (error) {
      const failure = new Error(error.message || 'Не удалось проверить версию карты');
      failure.code = error.code;
      throw failure;
    }
    return data;
  }
  if (path === 'auth/logout') {
    const { error } = await db.auth.signOut({ scope: 'local' });
    if (error) throw error;
    return { ok: true };
  }
  const adjacency = path === 'map' ? fetch('map-data/province-adjacency.json').then(response => {
    if (!response.ok) throw new Error('Не найдены связи провинций');
    return response.json();
  }) : null;
  // Attach a handler immediately, even if the RPC fails before this fetch.
  if (adjacency) void adjacency.catch(() => {});
  const { data, error, status } = await db.rpc('fauxlore_api', {
    path, method: options.method || 'GET', body: options.body ? JSON.parse(options.body) : {},
    request_id: options.requestId || ((options.method || 'GET') === 'GET' ? null : crypto.randomUUID()),
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить запрос к карте');
    failure.code = error.code;
    failure.retryable = status === 0 || [408,429,500,502,503,504].includes(status);
    throw failure;
  }
  if (adjacency) {
    const links = await adjacency, ids = new Set(data.provinces.map(p => Number(p.id)));
    data.adjacency = Object.fromEntries(Object.entries(links).filter(([id]) => ids.has(Number(id)))
      .map(([id, neighbors]) => [id, neighbors.filter(n => ids.has(Number(n)))]));
  }
  return data;
}

export function supabaseApi(path, options = {}) {
  if ((options.method || 'GET') !== 'GET') return request(path, options);
  if (!inflight.has(path)) inflight.set(path, request(path, options).finally(() => inflight.delete(path)));
  return inflight.get(path);
}

export async function playerContactsApi(action, stateId=null, payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('player_contacts_api',{action,target_state:stateId,payload});
  if(error)throw new Error(error.message||'Не удалось загрузить контакты');
  return data;
}

export async function militaryApi(action, stateId, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('military_api', {action, target_state: stateId || null, payload});
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить военное действие');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function cityMercenariesApi(action, stateId, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('military_city_mercenaries_api', {
    action, target_state: stateId || null, payload,
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить действие с городскими наёмниками');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function militaryMapApi() {
  const db = await client();
  const {data, error} = await db.rpc('military_map_api');
  if (error) {
    const failure = new Error(error.message || 'Не удалось загрузить военные формирования карты');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

function projectionError(error,message) {
  const failure=new Error(message,{cause:error});
  failure.status=Number(error.context?.status)||null;
  failure.retryable=error.name==='FunctionsFetchError'||[408,429,500,502,503,504].includes(failure.status);
  return failure;
}

export async function provinceProjectionApi(provinceId) {
  const db = await client();
  const {data, error} = await db.functions.invoke('province-projection', {
    body: {province_id: Number(provinceId)},
  });
  if (error) throw projectionError(error,'Не удалось загрузить расчётные показатели провинции');
  return data;
}

export async function stateProvinceProjectionApi(stateId, view = 'provinces') {
  const db = await client();
  const {data, error} = await db.functions.invoke('province-projection', {
    body: {state_id: Number(stateId), view},
  });
  if (error) throw projectionError(error,'Не удалось загрузить расчётные показатели государства');
  return data;
}

export async function governmentFormPreviewApi(chosen) {
  const db = await client();
  const {data, error} = await db.rpc('government_form_preview_api', {chosen});
  if (error) {
    const failure = new Error(error.message || 'Не удалось определить форму правления');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function stateJournalApi(action, stateId, note = null) {
  const db = await client();
  const {data, error} = await db.rpc('state_journal_api', {action, target_state: Number(stateId), note});
  if (error) {
    const failure = new Error(error.message || 'Не удалось открыть журнал государства');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function adminGlobalModifiersApi(action, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('admin_global_modifiers_api', {action, payload});
  if (error) {
    const failure = new Error(error.message || 'Не удалось изменить глобальные модификаторы');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function militaryOrderApi(action, formationId = null, payload = {}) {
  const db = await client();
  const {data,error} = await db.rpc('military_order_api',{action,formation_key:formationId,payload});
  if(error) throw new Error(error.message || 'Не удалось обработать военный приказ');
  return data;
}

export async function militaryBattleMapApi() {
  const db = await client();
  const {data,error} = await db.rpc('military_battle_map_api');
  if(error) throw new Error(error.message || 'Не удалось загрузить сражения');
  return data;
}

export async function militaryBattleStateApi(stateId) {
  const db = await client();
  const {data,error} = await db.rpc('military_battle_state_api',{target_state:stateId||null});
  if(error) throw new Error(error.message || 'Не удалось загрузить бои государства');
  return data;
}

export async function militaryBattleReportApi(action, battleId = null, payload = {}) {
  const db = await client();
  const {data,error} = await db.rpc('military_battle_report_api',{action,battle_key:battleId,payload});
  if(error) throw new Error(error.message || 'Не удалось загрузить отчёт о сражении');
  return data;
}

export async function militaryBattleAdminApi(action, battleId = null, payload = {}) {
  const db = await client();
  const {data,error} = await db.rpc('military_battle_admin_api',{action,battle_key:battleId,payload});
  if(error) throw new Error(error.message || 'Не удалось выполнить действие администратора сражений');
  return data;
}

export async function militaryLossHistoryApi(formationId, payload = {}) {
  const db = await client();
  const {data,error} = await db.rpc('military_loss_history_api',{action:'history',formation_key:formationId,payload});
  if(error) throw new Error(error.message || 'Не удалось загрузить историю потерь');
  return data;
}

export async function militaryExhaustionApi(action, formationId, payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('military_exhaustion_api',{action,formation_key:formationId,payload});
  if(error) throw new Error(error.message||'Не удалось получить расчёт Истощения');
  return data;
}

export async function militarySplitApi(formationId,payload) {
  const db=await client();
  const {data,error}=await db.rpc('military_split_api',{formation_key:formationId,payload});
  if(error)throw new Error(error.message||'Не удалось разделить формирование');
  return data;
}

export async function militaryTransportApi(action, armyId, fleetId, targetProvinceId = null) {
  const db = await client();
  const {data, error} = await db.rpc('military_transport_api', {
    action,
    army_key: armyId,
    fleet_key: fleetId,
    target_province: targetProvinceId,
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить погрузку или высадку');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function militiaApi(action, stateId, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('militia_api', {action, target_state: stateId || null, payload});
  if (error) throw new Error(error.message || 'Не удалось выполнить действие ополчения');
  return data;
}

export async function garrisonApi(action, stateId = null, provinceId = null, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('garrison_api', {
    action, target_state: stateId, province_key: provinceId, payload,
  });
  if (error) throw new Error(error.message || 'Не удалось выполнить действие гарнизона');
  return data;
}

export async function colonizationApi(action, stateId, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('colonization_api', {action, target_state: stateId || null, payload});
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить колонизационную миссию');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function diplomacyMatrixApi() {
  const db = await client();
  const {data, error} = await db.rpc('diplomacy_matrix_api', {});
  if (error) throw new Error(error.message || 'Не удалось загрузить матрицу дипломатии');
  return data;
}
export async function turnReportApi(stateId) {
  const db = await client();
  const {data, error} = await db.rpc('turn_report_api', {target_state: Number(stateId)});
  if (error) throw new Error(error.message || 'Не удалось загрузить отчёт хода');
  return data;
}
export async function turnLimitsApi(stateId) {
  const db = await client();
  const {data, error} = await db.rpc('turn_limits_api', {target_state: Number(stateId)});
  if (error) throw new Error(error.message || 'Не удалось загрузить лимиты хода');
  return data;
}
export async function conquestApi(action, stateId, payload = {}) {
  const db = await client();
  const {data, error} = await db.rpc('conquest_api', {action, target_state: stateId || null, payload});
  if (error) {
    const failure = new Error(error.message || 'Не удалось выполнить завоевание');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function adminColonizationModifiersApi(action, payload = {}) {
  const db = await client();
  const {data,error}=await db.rpc('admin_colonization_modifiers_api',{action,payload});
  if(error) throw new Error(error.message||'Не удалось изменить модификаторы колонизации');
  return data;
}

export async function adminResourcesApi(action, targetState = null, resource = null, delta = 0) {
  const db = await client();
  const {data, error} = await db.rpc('admin_resources_api', {
    action, target_state: targetState, resource, delta,
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось изменить ресурсы государства');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function populationLossApi(action, targetState = null, amount = 0) {
  const db = await client();
  const {data, error} = await db.rpc('state_population_loss_api', {
    action, target_state: targetState, amount,
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось применить потери населения');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function armyLossApi(action, targetState = null, formationKey = null, amount = 0) {
  const db = await client();
  const {data, error} = await db.rpc('state_army_loss_api', {
    action,
    target_state: targetState,
    formation_key: formationKey,
    amount,
  });
  if (error) {
    const failure = new Error(error.message || 'Не удалось применить потери армии');
    failure.code = error.code;
    throw failure;
  }
  return data;
}

export async function instantModifierApi(payload){
  const db=await client();const {data,error}=await db.rpc('instant_modifier_api',{payload});
  if(error)throw new Error(error.message||'Не удалось применить разовое изменение');return data;
}

export async function judgeStateStatisticsApi() {
  const db=await client();const {data,error}=await db.rpc('judge_state_statistics_api');
  if(error)throw new Error(error.message||'Не удалось загрузить статистику');return data;
}

export async function judgeAssignmentsApi(action,payload={}) {
  const db=await client();
  const {data,error}=await db.rpc('judge_assignments_api',{action,payload});
  if(error)throw new Error(error.message||'Не удалось изменить назначение судьи');
  return data;
}

export async function adminModifiersApi(action, payload = {}) {
  const db = await client();
  const {data,error}=await db.rpc('admin_modifiers_api',{action,payload});
  if(error){const failure=new Error(error.message||'Не удалось выполнить операцию с модификаторами');failure.code=error.code;throw failure;}
  return data;
}

export async function wallApi(action,payload={}){
  const db=await client();
  const {data,error}=await db.rpc('wall_api',{action,payload});
  if(error)throw new Error(error.message||'Операция со Стеной не выполнена');
  return data;
}

export async function wallVerdictManyApi(payload){
  const db=await client();
  const {data,error}=await db.rpc('wall_verdict_many',{payload});
  if(error)throw new Error(error.message||'Не удалось сохранить вердикт');
  return data;
}

export async function hasAuthenticatedSession() {
  const db = await client();
  const { data, error } = await db.auth.getSession();
  if (error) throw error;
  return Boolean(data.session?.user);
}

function mapCache(mode, value) {
  return new Promise((resolve, reject) => {
    const opening = indexedDB.open('fauxlore-supabase-cache', 1);
    opening.onupgradeneeded = () => opening.result.createObjectStore('map');
    opening.onerror = () => reject(opening.error);
    opening.onsuccess = () => {
      const db = opening.result;
      try {
        const tx = db.transaction('map', mode), store = tx.objectStore('map');
        const key = window.FAUXLORE_CONFIG?.supabaseUrl || window.FAUXLORE_CONFIG?.backend || 'default';
        const req = mode === 'readonly' ? store.get(key) : store.put(value, key);
        let result;
        req.onsuccess = () => { result = req.result; };
        tx.oncomplete = () => { db.close(); resolve(result); };
        tx.onerror = tx.onabort = () => { db.close(); reject(tx.error); };
      } catch (error) { db.close(); reject(error); }
    };
  });
}

export async function loadSupabaseInitialMap() {
  let cached;
  try { cached = await mapCache('readonly'); } catch {}
  const fresh = supabaseApi('map').then(async value => {
    try { await mapCache('readwrite', value); } catch {}
    return value;
  });
  if (!cached || !Array.isArray(cached.provinces) || !Array.isArray(cached.region)) return fresh;
  fresh.then(value => {
    if (JSON.stringify(value) !== JSON.stringify(cached)) window.dispatchEvent(new CustomEvent('map:cache-update', { detail: value }));
  }).catch(error => window.dispatchEvent(new CustomEvent('map:cache-error', { detail: error })));
  return cached;
}

export async function supabaseLogin() {
  if (['vps', 'vps-postgrest'].includes(window.FAUXLORE_CONFIG?.backend)) {
    // Full-page navigation keeps the session cookie in the main browsing
    // context; popup OAuth is unreliable in mobile and embedded browsers.
    window.location.assign('/auth/google/start');
    return new Promise(() => {});
  }
  const popup = window.open('about:blank', 'fauxlore-supabase-login', 'popup,width=520,height=680');
  if (!popup) throw new Error('Разрешите всплывающее окно для входа через Google');
  let cleanup = () => {};
  try {
    const db = await client(), nonce = crypto.randomUUID();
    const callback = new URL('supabase-return.html', location.href);
    callback.searchParams.set('login', nonce);
    const { data, error } = await db.auth.signInWithOAuth({ provider: 'google', options: {
      redirectTo: callback.href, skipBrowserRedirect: true, queryParams: { prompt: 'select_account' },
    } });
    if (error) throw error;
    const completion = new Promise((resolve, reject) => {
      const listener = event => {
        if (event.source !== popup || event.origin !== location.origin || event.data?.type !== 'fauxlore:supabase-oauth' || event.data.nonce !== nonce) return;
        cleanup();
        if (event.data.error) reject(new Error(event.data.error));
        else if (typeof event.data.code === 'string' && event.data.code.length < 4096) resolve(event.data.code);
        else reject(new Error('Некорректный ответ авторизации'));
      };
      const timer = setTimeout(() => { cleanup(); reject(new Error('Время входа истекло')); }, 600000);
      const closed = setInterval(() => { if (popup.closed) { cleanup(); reject(new Error('Окно входа закрыто')); } }, 500);
      cleanup = () => { clearTimeout(timer); clearInterval(closed); window.removeEventListener('message', listener); };
      window.addEventListener('message', listener);
    });
    popup.location.href = data.url;
    const code = await completion;
    const exchanged = await db.auth.exchangeCodeForSession(code);
    if (exchanged.error) throw exchanged.error;
    return await supabaseApi('auth/me');
  } finally { cleanup(); popup.close(); }
}

export async function stateDevelopmentGrowthApi(stateId) {
  const db = await client();
  const {data,error} = await db.rpc('state_development_growth_api',{target_state:Number(stateId)});
  if(error) throw new Error(error.message || 'Не удалось загрузить рост развития');
  return data;
}
export async function adminMercenariesApi(action,payload={}) {
  const db = await client();
  const {data,error} = await db.rpc('admin_mercenaries_api',{action,payload});
  if(error) throw new Error(error.message || 'Не удалось управлять наёмниками');
  return data;
}

export async function upgradeProvinceCityApi(provinceId) {
  const db = await client();
  const {data, error} = await db.rpc('upgrade_province_city', {target_province: Number(provinceId)});
  if (error) throw new Error(error.message);
  return data;
}
export async function stateRankingsApi() {
  const db = await client();
  const {data, error} = await db.rpc('state_rankings');
  if (error) throw new Error(error.message);
  return data;
}
