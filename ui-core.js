// Общее ядро интерфейса: разделяемое состояние ui, DOM-хелперы, обёртка API,
// проекции карты и общие константы. Не импортирует доменные модули.
import {loadConsistentProjection, scheduleAutomaticRetry} from './projection-sync.js?v=auto-recovery-20261031';
import {
  loadSupabaseInitialMap,
  provinceProjectionApi as requestProvinceProjection,
  stateProvinceProjectionApi as requestStateProjection,
  supabaseApi,
} from './supabase-api.js?v=battle-sides-20261222';

export const uiActions = Object.create(null);

let statusHandler = () => {};

export function showStatus(...args) {
  return statusHandler(...args);
}

export function setShowStatus(handler) {
  statusHandler = handler;
}

export const ui = {
  current: null,
  user: null,
  categories: [],
  allProvinces: [],
  provinceAdjacency: {},
  mapMarkers: [],
  activeColonies: [],
  selectedProvince: null,
  pendingMarkerDraft: null,
  toolMode: '',
  lastToolResult: '',
  saveTimer: undefined,
  adminEditing: false,
  paintField: 'climate',
  paintValue: '',
  paintActive: false,
  legendOpen: false,
  stateRows: [],
  applicationDraft: null,
  applicationPickMode: null,
  applicationSettings: {province_limit: 15, treasury: 15000, prestige: 10},
  applicationSettingsLoaded: false,
  unreadNotificationCount: 0,
  notificationFetchToken: 0,
  activeMenuSection: 'Профиль',
  tradeRoutePick: null,
  pendingStateNavigation: null,
  activeContractType: 'dynastic_marriage',
  tradeAvailability: {},
  tradeProposalDraft: {
    fromStateId: null,
    toStateId: null,
    route: [],
    fromGoods: [{name: '', quantity: 0}],
    toGoods: [{name: '', quantity: 0}],
    fromGold: 0,
    toGold: 0,
  },
  mapDataRevision: '0',
  mapLiveRevision: '0',
  economyActiveTab: 'treasury',
  economyFinanceCache: new Map(),
  economyReload: null,
  economyCurrentKey: '',
  economyEstatesKey: '',
  projectionMapRefresh: null,
  stateProjectionCache: new Map(),
  lastStateSection: 'Статистика',
  lastAdminStateId: null,
  lastAdminStateTab: 'Статистика',
  pendingProvinceId: null,
  activePortPlacementUI: null,
  judgeStates: [],
  judgeAccessPromise: null,
  masterTab: 'applications',
  wallRouteTopic: null,
  provinceColumnPreset: 'Основное',
  provinceSearchQuery: '',
  headerResourceToken: 0,
  visibleGarrisonsByProvince: new Map(),
  visibleFormations: [],
  visibleBattles: [],
  pendingBattleId: null,
  pendingBattleStateId: null,
  pendingDiplomacyStateId: null,
  stateEmblemCache: new Map(),
  bulkRules: [
    {condition_field: 'climate', condition_value: 'Холодный', target_field: 'population', target_value: 2000},
    {condition_field: 'climate', condition_value: 'Умеренный', target_field: 'population', target_value: 4000},
    {condition_field: 'climate', condition_value: 'Тропический', target_field: 'population', target_value: 5000},
  ],
  bulkPreview: null,
  bulkBusy: false,
  panelPages: {},
  layoutFrame: 0,
  adminTool: 'manual',
  colorLayer: 'resources',
  colorCategoryId: null,
  economyDraft: null,
  economyLoading: false,
  economyDirty: false,
  militiaCoefficient: null,
  militiaCoefficientLoading: false,
  armyBudget: {state_id: null, units: [], treasury: 0, debt: 0},
  armyBudgetLoading: false,
  armyBudgetDirty: false,
  armyReport: null,
  legendBeforeSelection: false,
  pendingTradeReturn: false,
  retroShellStateRows: null,
  gameCalendar: {year: 1452, turn: 1},
  colonizationDraft: null,
  selectionActionRevision: 0,
  colonizationMilitaryCache: new Map(),
  fortPlacementUI: null,
  markerPopover: null,
  markerMoveState: null,
  militaryMapPopover: null,
};

export const $ = id => document.getElementById(id);

export const LAYERS = {
  states: 'Государства',
  races: 'Расы',
  religions: 'Религии',
  resources: 'Ресурсы',
  trade: 'Торговые зоны',
  climate: 'Климат',
  relief: 'Рельеф',
  landform: 'Местность',
  soil: 'Почва',
  population: 'Плотность населения',
  development: 'Развитие',
  military: 'Военный',
};

export const TERRAIN_FIELD_CONFIG = {
  relief: {
    field: 'relief',
    label: 'Рельеф',
    values: [
      {code: 'plains', label: 'Равнины', color: '#AFCB8E'},
      {code: 'hills', label: 'Холмы', color: '#E7D391'},
      {code: 'mountains', label: 'Горы', color: '#C7A17A'},
      {code: 'high_mountains', label: 'Высокие горы', color: '#5B4A3F'},
    ],
  },
  landform: {
    field: 'landform',
    label: 'Местность',
    values: [
      {code: 'none', label: 'Отсутствует', color: null},
      {code: 'forest', label: 'Леса', color: '#A8C8A0'},
      {code: 'marsh', label: 'Болота', color: '#7FB5AE'},
      {code: 'ephemeral_wastes', label: 'Эфемерная пустошь', color: '#C7A9D9'},
    ],
  },
  soil: {
    field: 'soil',
    label: 'Почва',
    values: [
      {code: 'chernozem', label: 'Черноземная', color: '#E3C978'},
      {code: 'meadow', label: 'Луговая', color: '#B5CE96'},
      {code: 'poor', label: 'Скудная', color: '#D8BFA2'},
      {code: 'stony', label: 'Каменистая', color: '#B9B9B9'},
    ],
  },
};

export const TERRAIN_FIELD_LAYERS = Object.freeze(Object.keys(TERRAIN_FIELD_CONFIG));

export function terrainFieldLabel(layer, code) {
  const entry = TERRAIN_FIELD_CONFIG[layer]?.values.find(value => value.code === code);
  return entry?.label ?? (code || '—');
}

export const MARKERS = {capital: 'Столица', city: 'Город', fortress: 'Крепость', port: 'Порт'};

export const INFO = {
  routes: 'Торговые пути',
  provinces: 'Названия провинций',
  states: 'Названия государств',
  races: 'Названия рас',
  religions: 'Названия религий',
  resources: 'Названия ресурсов',
  trade: 'Названия торговых зон',
};

export const STATE_SECTIONS = [
  'Статистика',
  'Провинции',
  'Экономика',
  'Торговля',
  'Дипломатия',
  'Власть и династия',
  'Военное дело',
  'Модификаторы',
  'Журнал',
  'Рейтинг',
];

export const PANELS = {
  legend: ['Легенда', 'list', 'left'],
  control: ['Управление', 'sliders-horizontal', 'right'],
  markers: ['Маркеры', 'map-pin', 'right'],
  info: ['Информация', 'info', 'right'],
  tools: ['Инструменты', 'ruler', 'right'],
  admin: ['Редактор карты', 'shield', 'right'],
};

export const escape = value =>
  String(value ?? '').replace(
    /[&<>"']/g,
    c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'})[c],
  );

export const emit = (name, detail) => window.dispatchEvent(new CustomEvent(name, {detail}));

export async function refreshProjectionMap() {
  if (!ui.projectionMapRefresh)
    ui.projectionMapRefresh = api('map')
      .then(data => {
        if (String(data.data_revision) !== ui.mapDataRevision || String(data.live_revision) !== ui.mapLiveRevision)
          window.dispatchEvent(new CustomEvent('map:cache-update', {detail: data}));
      })
      .finally(() => {
        ui.projectionMapRefresh = null;
      });
  return ui.projectionMapRefresh;
}

export function showProjectionRetry(anchor, _message, retry) {
  if (!anchor?.isConnected) return;
  scheduleAutomaticRetry({isActive: () => anchor.isConnected, attempt: retry});
}

export function showProjectionPanelError(target, message, retry) {
  if (!target?.isConnected) return;
  const notice = document.createElement('p');
  notice.className = 'form-message';
  notice.setAttribute('role', 'status');
  notice.textContent = `${message} Повторяю автоматически.`;
  target.replaceChildren(notice);
  scheduleAutomaticRetry({
    isActive: () => target.isConnected && notice.isConnected,
    attempt: () => {
      notice.remove();
      void retry();
    },
  });
}

export async function consistentProjection(request) {
  return loadConsistentProjection(request, {
    getRevision: () => ({data_revision: ui.mapDataRevision, live_revision: ui.mapLiveRevision}),
    refreshMap: refreshProjectionMap,
  });
}

// Состояние выбора обновляется в ядре, которое вычисляется раньше доменных
// модулей: иначе их обработчики map:selection-changed видят прошлую ревизию и
// отбрасывают свой асинхронный результат как устаревший.
window.addEventListener('map:selection-changed', e => {
  ui.selectedProvince = e.detail || null;
  ui.selectionActionRevision++;
});

window.addEventListener('state:resources-changed', () => ui.stateProjectionCache.clear());

export function stateProvinceProjectionApi(stateId, view = 'provinces') {
  const key = `${stateId}:${view}:${ui.mapDataRevision}:${ui.mapLiveRevision}`;
  const cached = ui.stateProjectionCache.get(key);
  if (cached) return cached;
  const promise = consistentProjection(() => requestStateProjection(stateId, view))
    .then(result => {
      ui.stateProjectionCache.set(key, Promise.resolve(result));
      return result;
    })
    .catch(error => {
      ui.stateProjectionCache.delete(key);
      throw error;
    });
  ui.stateProjectionCache.set(key, promise);
  if (ui.stateProjectionCache.size > 40) ui.stateProjectionCache.delete(ui.stateProjectionCache.keys().next().value);
  return promise;
}

export function consistentProvinceProjectionApi(provinceId) {
  return consistentProjection(() => requestProvinceProjection(provinceId));
}

export let settings = {
  layer: 'states',
  showIds: false,
  markers: {names: true, ...Object.fromEntries(Object.keys(MARKERS).map(k => [k, true]))},
  information: {...Object.fromEntries(Object.keys(INFO).map(k => [k, false])), events: true},
};

try {
  const saved = JSON.parse(localStorage.getItem('fauxlore.map-settings') || '{}');
  settings = {
    ...settings,
    ...saved,
    markers: {...settings.markers, ...saved.markers},
    information: {...settings.information, ...saved.information},
  };
} catch {}

if (!LAYERS[settings.layer]) settings.layer = 'states';

export const isAdminEditing = () => ui.adminEditing && ui.user?.role === 'admin';

export const isAdmin = () => ui.user?.role === 'admin';

export const isAdminPainting = () => ui.paintActive && isAdminEditing();

export const canRenameProvince = stateId =>
  !!ui.user && stateId != null && ui.user.state_ids?.includes(Number(stateId));

export const canRenameMarker = marker =>
  !!ui.user &&
  (ui.user.role === 'admin' || (marker?.state_id != null && ui.user.state_ids?.includes(Number(marker.state_id))));

export const getCategories = () => ui.categories;

export function api(path, options = {}) {
  return supabaseApi(path, options);
}

export function loadInitialMap() {
  return loadSupabaseInitialMap();
}

export function save() {
  try {
    localStorage.setItem('fauxlore.map-settings', JSON.stringify(settings));
  } catch {}
  emit('map:settings', settings);
  clearTimeout(ui.saveTimer);
  if (ui.user)
    ui.saveTimer = setTimeout(
      () => api('preferences', {method: 'PUT', body: JSON.stringify(settings)}).catch(e => showStatus(e.message, 4000)),
      600,
    );
}

export const checks = (entries, values, group) =>
  Object.entries(entries)
    .map(
      ([key, label]) =>
        `<label class="check-row"><span>` +
        `${label}` +
        `</span><input type="checkbox" data-group="` +
        `${group}` +
        `" data-key="` +
        `${key}` +
        `" ` +
        `${values[key] ? 'checked' : ''}` +
        `></label>`,
    )
    .join('');

export const group = (title, content) => `<section class="panel-group" data-page-title="${title}">${content}</section>`;

export function pluralRu(n, one, few, many) {
  const a = Math.abs(Number(n)) % 100,
    b = a % 10;
  if (a > 10 && a < 20) return many;
  if (b > 1 && b < 5) return few;
  if (b === 1) return one;
  return many;
}

export function readImageData(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(new Error('Не удалось прочитать изображение'));
    reader.readAsDataURL(file);
  });
}

// В карточке провинции одновременно может быть открыта только одна встроенная
// форма (колонизация, набег, завоевание). Иначе они занимают одну и ту же
// ячейку сетки и текст накладывается друг на друга.
export function clearSelectionInlines() {
  const selection = $('selection');
  selection?.querySelectorAll(':scope > .colonization-inline').forEach(node => node.remove());
  selection?.classList.remove('colonization-open');
  return selection;
}

window.addEventListener('map:refreshed', e => {
  ui.mapDataRevision = String(e.detail.data_revision || 0);
  ui.mapLiveRevision = String(e.detail.live_revision || 0);
  ui.stateProjectionCache.clear();
  ui.categories = e.detail.categories;
  ui.allProvinces = e.detail.provinces;
  if (e.detail.resource_slots) ui.allProvinces.forEach(p => (p.slots = e.detail.resource_slots[p.id] || null));
  if (e.detail.state_cities)
    ui.allProvinces.forEach(p => {
      const info = p.layers?.states?.id != null ? e.detail.state_cities[String(p.layers.states.id)] : null;
      p.city_count = info?.count ?? null;
      p.city_limit = info?.limit ?? null;
    });
  ui.provinceAdjacency = e.detail.adjacency || ui.provinceAdjacency;
  ui.mapMarkers = e.detail.markers || [];
  ui.activeColonies = e.detail.colonies || [];
  ui.tradeAvailability = {};
  if (!ui.economyDirty) ui.economyDraft = null;
});
