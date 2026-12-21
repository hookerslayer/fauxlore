// Общее состояние карты, DOM-хелперы, GL-объекты, константы и контекстные кэши.
import {settings} from './ui.js?v=battle-icon-expiry-20261221';

export const viewerActions = Object.create(null);

export const viewerState = {
  viewportWidth: window.innerWidth,
  viewportHeight: window.innerHeight,
  width: 10000,
  height: 10000,
  tileSize: 2048,
  columns: 5,
  rows: 5,
  tileRevision: '0',
  dataRevision: '0',
  liveRevision: '0',
  syncTimer: 0,
  syncInProgress: false,
  ready: false,
  showIds: false,
  selected: 0,
  provinces: new Map(),
  categoryList: [],
  provinceAdjacency: {},
  frame: 0,
  adminPaint: null,
  tradeRouteMode: false,
  tradeRouteIds: [],
  colonizationRouteMode: false,
  colonizationRouteIds: [],
  militaryMoveDraft: null,
  militaryChipPlacement: null,
  portPlacement: null,
  fortPlacement: null,
  program: undefined,
  texture: undefined,
  tileSlotsTexture: undefined,
  pickFramebuffer: undefined,
  loc: undefined,
  statusTimer: undefined,
  cacheSlots: 25,
  tileCache: new Map(),
  tileLoading: new Map(),
  tileUse: 0,
  region: [0, 0, 10000, 10000],
  regionSlots: 25,
  colorsTexture: undefined,
  occupationColorsTexture: undefined,
  neutralMarkersTexture: undefined,
  terrainTexture: undefined,
  fogVisibilityTexture: undefined,
  slot1Texture: undefined,
  slot2Texture: undefined,
  slot3Texture: undefined,
  slotCountTexture: undefined,
  slotBoundsTexture: undefined,
  activeSettings: settings,
  toolMode: '',
  toolPoints: [],
  areaClosed: false,
  lastPoint: null,
  mapMilitary: [],
  mapBattles: [],
  militaryHitTargets: [],
  battleHitTargets: [],
  constructionHitTargets: [],
  militaryRefreshTimer: null,
  militaryRequestToken: 0,
  mapMarkers: [],
  mapColonies: [],
  applicationPlacement: null,
  applicationSelectedIds: new Set(),
  eventProvincePick: false,
  mapLocalEvents: [],
  localEventHitTargets: [],
  localEventRequest: 0,
  selectedLocalEventId: null,
  selectedMarkerPopup: null,
  mapTradeRoutes: [],
  militaryPreviewRevision: 0,
  markerMoveDraft: null,
  markerDragPointer: null,
  gesture: null,
  moved: false,
  markerPlacement: null,
};

export // PostgreSQL metadata + tiled WebGL geometry, no full CPU pixel copy.
const $ = id => document.getElementById(id);

export const html = value =>
  String(value ?? '').replace(
    /[&<>"']/g,
    c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'})[c],
  );

export const PROVINCE_ICON_MAP = {
  races: {
    Люди: 'race-humans',
    Дварфы: 'race-dwarves',
    Эльфы: 'race-elves',
    Полуэльфы: 'race-half-elves',
    Зверолюди: 'race-beastfolk',
  },
  religions: {
    Правоверие: 'religion-pravoverie',
    Стратерианство: 'religion-straterianstvo',
    Атомизм: 'religion-atomism',
    Астроизм: 'religion-astroism',
    Витализм: 'religion-vitalism',
  },
  resources: {
    Морепродукты: 'resource-fish',
    Лес: 'resource-wood',
    Металлы: 'resource-metals',
    'Драгоценные металлы': 'resource-precious-metals',
    Мех: 'resource-fur',
    Жемчуг: 'resource-pearl',
    Зерно: 'resource-grain',
    Животноводство: 'resource-livestock',
    Хлопок: 'resource-cotton',
    Соль: 'resource-salt',
    Фрукты: 'resource-fruit',
    Эфемера: 'resource-ephemera',
    Красители: 'resource-dye',
    Табак: 'resource-tobacco',
    Селитра: 'resource-saltpeter',
    Сахар: 'resource-sugar',
    Чай: 'resource-tea',
    Кофе: 'resource-coffee',
    Шёлк: 'resource-silk',
    'Магическая пустошь': 'resource-magic-waste',
    'Эфемерная пустошь': 'resource-ephemeral-waste',
  },
};

export const provinceIconId = (layer, name) =>
  PROVINCE_ICON_MAP[layer]?.[name] || (layer === 'resources' ? 'resource-generic' : null);

export const canvas = $('map'),
  labels = $('labels'),
  ctx = labels.getContext('2d');

export const gl = canvas.getContext('webgl2', {alpha: false, antialias: false, preserveDrawingBuffer: false});

export const view = {x: 0, y: 0, scale: 1, min: 0.01, max: 12};

export const provinceProjectionCache = new Map(),
  provinceProjectionPending = new Map();

export const MILITARY_TOKEN_RADIUS = 2.695;

export const MILITARY_TOKEN_HIT_PADDING = 0.98;

export const militaryTokenIcons = Object.fromEntries(
  ['army', 'fleet'].map(type => {
    const image = new Image();
    image.src = `assets/icons/military-${type}.svg?v=military-token-colors-20261027`;
    image.onload = schedule;
    return [type, image];
  }),
);

export const tintedMilitaryIconCache = new Map();

export const thematicComponents = new Map();

export const markerIcons = Object.fromEntries(
  ['capital', 'city', 'fortress', 'port'].map(type => {
    const image = new Image();
    image.src = `assets/markers/${type}.svg`;
    image.onload = schedule;
    return [type, image];
  }),
);

export const MARKER_HEIGHT = {capital: 12, city: 10, fortress: 8, port: 6};

export const status = (text, timeout = 0) => {
  clearTimeout(viewerState.statusTimer);
  $('status').textContent = text;
  if (timeout)
    viewerState.statusTimer = setTimeout(() => {
      $('status').textContent = '';
    }, timeout);
};

export // Альфа-канал тайлов хранит рельеф и реки, а RGB — id провинции. WebKit
// премножает RGB на альфу в createImageBitmap (игнорируя premultiplyAlpha),
// поэтому пиксели с alpha=0 превращаются в id 0 и море становится чёрным.
// На WebKit декодируем тайл в <img>: такой источник грузится без премультипликации.
const tileSourceNeedsImage = navigator.vendor === 'Apple Computer, Inc.';

export const pointers = new Map();

export function schedule() {
  if (!viewerState.frame) viewerState.frame = requestAnimationFrame(viewerActions.draw);
}
