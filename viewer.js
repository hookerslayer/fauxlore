// Точка входа карты: подписки на события, запуск карты и регистрация моста draw.
import {
  $,
  canvas,
  gl,
  pointers,
  provinceProjectionCache,
  schedule,
  status,
  thematicComponents,
  view,
  viewerActions,
  viewerState,
} from './viewer-core.js?v=population-losses-modular-20261220';
import {
  buildProvinceMap,
  installMapData,
  syncMapInBackground,
} from './viewer-data-ui.js?v=population-losses-modular-20261220';
import {draw} from './viewer-draw-ui.js?v=population-losses-modular-20261220';
import {
  setupGL,
  updateLayerColors,
  updateNeutralFlags,
  updateTerrainTypes,
} from './viewer-gl-ui.js?v=population-losses-modular-20261220';
import {
  clampView,
  clearSelection,
  endPointer,
  finishArea,
  fit,
  pickMarker,
  pickProvinceId,
  previewMarkerPosition,
  resize,
  select,
  snapshotGesture,
  toolResult,
  zoom,
} from './viewer-input-ui.js?v=population-losses-modular-20261220';
import {
  refreshMapMilitary,
  requestMovementPreview,
  scheduleMilitaryRefresh,
} from './viewer-military-ui.js?v=population-losses-modular-20261220';
import {refreshLocalEvents} from './viewer-overlays-ui.js?v=population-losses-modular-20261220';
import {closeLocalEvent} from './local-events.js?v=population-losses-modular-20261220';
import {api, hydrateUI, initUI, isAdmin, loadInitialMap} from './ui.js?v=population-losses-modular-20261220';

Object.assign(viewerActions, {draw});

window.addEventListener('map:local-event-closed', () => {
  viewerState.selectedLocalEventId = null;
});

window.addEventListener('map:close-local-event', closeLocalEvent);

initUI(status);

window.addEventListener('trade:route-pick', e => {
  viewerState.tradeRouteMode = Boolean(e.detail?.active);
  if (viewerState.tradeRouteMode || e.detail?.clear || Array.isArray(e.detail?.ids))
    viewerState.tradeRouteIds = (e.detail?.ids || []).map(Number);
  if (viewerState.tradeRouteMode)
    status('Выбор маршрута торговли: кликайте соседние провинции. Повторный клик по выбранной убирает её.', 0);
  schedule();
});

window.addEventListener('map:movement-start', event => {
  const item = event.detail;
  if (
    !item ||
    !['land', 'naval'].includes(item.domain) ||
    !Number.isFinite(Number(item.x)) ||
    !Number.isFinite(Number(item.y))
  )
    return;
  if (item.domain === 'naval' && !item.is_port) {
    status('Флотилия должна начать маршрут в доступном порту.', 3500);
    return;
  }
  viewerState.militaryMoveDraft = {
    formation: item,
    route: [{x: Number(item.x), y: Number(item.y), province_id: Number(item.province_id)}],
  };
  void requestMovementPreview();
  status(
    item.domain === 'naval'
      ? 'Коснитесь морских провинций по пути и завершите маршрут в доступном порту. Затем нажмите «Отправить приказ».'
      : 'Коснитесь суши, чтобы добавить точки маршрута. Затем нажмите «Отправить приказ».',
    0,
  );
  schedule();
});

window.addEventListener('map:chip-place', event => {
  viewerState.militaryChipPlacement = event.detail;
  status(
    isAdmin()
      ? 'Выберите точку для фишки. Администратор может выбрать другую провинцию.'
      : 'Выберите точку внутри текущей провинции.',
    0,
  );
});

window.addEventListener('map:movement-clear', () => {
  viewerState.militaryPreviewRevision++;
  viewerState.militaryMoveDraft = null;
  window.dispatchEvent(new CustomEvent('map:movement-progress', {detail: {route: []}}));
  status('', 0);
  schedule();
});

window.addEventListener('map:movement-submit', () => {
  if (!viewerState.militaryMoveDraft || viewerState.militaryMoveDraft.route.length < 2) {
    status('Добавьте хотя бы одну точку маршрута.', 3000);
    return;
  }
  if (viewerState.militaryMoveDraft.submitting) return;
  viewerState.militaryMoveDraft.submitting = true;
  window.dispatchEvent(
    new CustomEvent('map:movement-ready', {
      detail: {formation: viewerState.militaryMoveDraft.formation, route: viewerState.militaryMoveDraft.route},
    }),
  );
  schedule();
});

window.addEventListener('map:movement-submit-failed', () => {
  if (viewerState.militaryMoveDraft) viewerState.militaryMoveDraft.submitting = false;
});

window.addEventListener('keydown', event => {
  if (event.key === 'Escape' && viewerState.militaryMoveDraft) {
    viewerState.militaryPreviewRevision++;
    viewerState.militaryMoveDraft = null;
    window.dispatchEvent(new CustomEvent('map:movement-cancelled'));
    schedule();
  } else if (event.key === 'Enter' && viewerState.militaryMoveDraft) {
    event.preventDefault();
    window.dispatchEvent(new Event('map:movement-submit'));
  }
});

window.addEventListener('trade:route-progress', e => {
  viewerState.tradeRouteIds = (e.detail?.ids || []).map(Number);
  schedule();
});

window.addEventListener('colonization:route-pick', e => {
  viewerState.colonizationRouteMode = Boolean(e.detail?.active);
  if (e.detail?.clear || !viewerState.colonizationRouteMode) viewerState.colonizationRouteIds = [];
  if (viewerState.colonizationRouteMode) status('Выбор морского маршрута: кликайте морские провинции по порядку.', 0);
  schedule();
});

window.addEventListener('colonization:route-progress', e => {
  viewerState.colonizationRouteIds = (e.detail?.ids || []).slice(0, 40).map(Number);
  schedule();
});

window.addEventListener('keydown', e => {
  if (e.key === 'Escape' && viewerState.colonizationRouteMode) {
    viewerState.colonizationRouteMode = false;
    viewerState.colonizationRouteIds = [];
    window.dispatchEvent(new CustomEvent('colonization:route-cancelled'));
    schedule();
  } else if (e.key === 'Escape' && viewerState.tradeRouteMode) {
    viewerState.tradeRouteMode = false;
    window.dispatchEvent(new CustomEvent('trade:route-cancelled'));
    schedule();
  }
});

canvas.addEventListener('pointerdown', e => {
  if (!viewerState.ready || (e.pointerType === 'mouse' && e.button !== 0)) return;
  if (viewerState.markerMoveDraft && Number(pickMarker(e.clientX, e.clientY)?.id) === viewerState.markerMoveDraft.id) {
    viewerState.markerDragPointer = e.pointerId;
    canvas.setPointerCapture(e.pointerId);
    canvas.classList.add('dragging-marker');
    return;
  }
  window.dispatchEvent(new Event('map:close-military-popup'));
  canvas.setPointerCapture(e.pointerId);
  pointers.set(e.pointerId, {x: e.clientX, y: e.clientY});
  if (pointers.size === 1) viewerState.moved = false;
  else viewerState.moved = true;
  snapshotGesture();
  canvas.classList.add('dragging');
});

canvas.addEventListener('pointermove', e => {
  if (viewerState.markerDragPointer === e.pointerId && viewerState.markerMoveDraft) {
    if (Number(pickProvinceId(e.clientX, e.clientY)) === viewerState.markerMoveDraft.province_id) {
      previewMarkerPosition((e.clientX - view.x) / view.scale, (e.clientY - view.y) / view.scale);
    }
    return;
  }
  if (!pointers.has(e.pointerId) || !viewerState.gesture) return;
  pointers.set(e.pointerId, {x: e.clientX, y: e.clientY});
  const points = [...pointers.values()];
  const center =
    points.length > 1 ? {x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2} : points[0];
  if (Math.hypot(center.x - viewerState.gesture.center.x, center.y - viewerState.gesture.center.y) > 4)
    viewerState.moved = true;
  const ratio =
    points.length > 1 && viewerState.gesture.distance > 0
      ? Math.hypot(points[0].x - points[1].x, points[0].y - points[1].y) / viewerState.gesture.distance
      : 1;
  view.scale = Math.max(view.min, Math.min(view.max, viewerState.gesture.scale * ratio));
  view.x = center.x - ((viewerState.gesture.center.x - viewerState.gesture.x) * view.scale) / viewerState.gesture.scale;
  view.y = center.y - ((viewerState.gesture.center.y - viewerState.gesture.y) * view.scale) / viewerState.gesture.scale;
  clampView();
  schedule();
});

canvas.addEventListener('pointerup', endPointer);

canvas.addEventListener('pointercancel', endPointer);

canvas.addEventListener(
  'wheel',
  e => {
    e.preventDefault();
    window.dispatchEvent(new Event('map:close-military-popup'));
    zoom(Math.exp(-e.deltaY * (e.deltaMode === 1 ? 0.045 : 0.0015)), e.clientX, e.clientY);
  },
  {passive: false},
);

canvas.addEventListener('dblclick', e => {
  e.preventDefault();
  if (viewerState.toolMode === 'area') finishArea();
});

window.addEventListener('map:settings', e => {
  viewerState.activeSettings = e.detail;
  viewerState.showIds = !!e.detail.showIds;
  if (viewerState.ready) updateLayerColors();
  schedule();
});

window.addEventListener('map:focus', event => {
  const detail = event.detail || {},
    ids = (detail.provinces || []).map(Number).filter(Number.isFinite);
  if (detail.layer) {
    viewerState.activeSettings.layer = detail.layer;
    if (viewerState.ready) updateLayerColors();
    schedule();
  }
  if (!ids.length || !viewerState.provinces.size) return;
  const list = ids.map(id => viewerState.provinces.get(id)).filter(Boolean);
  if (!list.length) return;
  let x0 = Infinity,
    y0 = Infinity,
    x1 = -Infinity,
    y1 = -Infinity;
  for (const p of list) {
    const b = p.bbox;
    if (!b) continue;
    x0 = Math.min(x0, Number(b[0]));
    y0 = Math.min(y0, Number(b[1]));
    x1 = Math.max(x1, Number(b[2]));
    y1 = Math.max(y1, Number(b[3]));
  }
  if (!Number.isFinite(x0)) return;
  const panelSpace = viewerState.viewportWidth > 600 ? 340 : 128;
  view.scale = Math.max(
    view.min,
    Math.min(
      view.max,
      ((viewerState.viewportWidth - panelSpace) / Math.max(x1 - x0 + 1, 40)) * 0.65,
      (viewerState.viewportHeight / Math.max(y1 - y0 + 1, 40)) * 0.65,
    ),
  );
  view.x = (viewerState.viewportWidth + (viewerState.viewportWidth > 600 ? 290 : 0)) / 2 - ((x0 + x1) / 2) * view.scale;
  view.y = viewerState.viewportHeight / 2 - ((y0 + y1) / 2) * view.scale;
  clampView();
  schedule();
});

window.addEventListener('auth:user-changed', () => {
  void refreshMapMilitary();
  scheduleMilitaryRefresh();
});

window.addEventListener('map:refreshed', () => {
  void refreshMapMilitary();
  void refreshLocalEvents();
});

window.addEventListener('map:refresh', () => {
  void refreshMapMilitary();
});

window.addEventListener('state:resources-changed', () => provinceProjectionCache.clear());

document.addEventListener('visibilitychange', () => {
  if (document.hidden) clearTimeout(viewerState.militaryRefreshTimer);
  else {
    void refreshMapMilitary();
    scheduleMilitaryRefresh();
  }
});

window.addEventListener('admin:editing', () => {
  if (viewerState.selected) select(viewerState.selected);
});

window.addEventListener('map:admin-paint', e => {
  viewerState.adminPaint = e.detail || null;
  if (viewerState.adminPaint) status('Нанесение включено: нажимайте на сухопутные провинции', 3000);
});

window.addEventListener('map:place-marker', e => {
  viewerState.markerPlacement = e.detail || null;
  canvas.classList.toggle('placing-marker', !!viewerState.markerPlacement);
  if (viewerState.markerPlacement) status('Щёлкните по точке провинции для размещения маркера', 0);
  else status('', 0);
});

window.addEventListener('map:marker-move-start', e => {
  const marker = e.detail;
  if (!isAdmin() || !marker) return;
  viewerState.markerMoveDraft = {
    id: Number(marker.id),
    province_id: Number(marker.province_id),
    original_x: Number(marker.x),
    original_y: Number(marker.y),
    x: Number(marker.x),
    y: Number(marker.y),
  };
  viewerState.selectedMarkerPopup = null;
  canvas.classList.add('moving-marker');
  status('Зажмите маркер и перетащите его внутри той же провинции. Затем нажмите «Сохранить».', 0);
});

window.addEventListener('map:marker-move-cancel', () => {
  if (!viewerState.markerMoveDraft) return;
  previewMarkerPosition(viewerState.markerMoveDraft.original_x, viewerState.markerMoveDraft.original_y);
  viewerState.markerMoveDraft = null;
  viewerState.markerDragPointer = null;
  canvas.classList.remove('moving-marker', 'dragging-marker');
  status('Перемещение маркера отменено', 2500);
});

window.addEventListener('map:marker-move-saved', e => {
  const marker = e.detail;
  if (marker)
    viewerState.mapMarkers = viewerState.mapMarkers.map(item =>
      Number(item.id) === Number(marker.id) ? {...item, ...marker} : item,
    );
  viewerState.markerMoveDraft = null;
  viewerState.markerDragPointer = null;
  canvas.classList.remove('moving-marker', 'dragging-marker');
  schedule();
});

window.addEventListener('map:place-port', e => {
  viewerState.portPlacement = e.detail || null;
  canvas.classList.toggle('placing-marker', !!viewerState.portPlacement);
  if (viewerState.portPlacement) status('Щёлкните по точке внутри выбранной морской провинции · Esc — отмена', 0);
  else status('', 0);
});

window.addEventListener('map:place-fort', e => {
  viewerState.fortPlacement = e.detail || null;
  canvas.classList.toggle('placing-marker', !!viewerState.fortPlacement);
  if (viewerState.fortPlacement) status('Выберите точку крепости внутри провинции · Esc — отмена', 0);
  else status('', 0);
});

window.addEventListener('keydown', e => {
  if (e.key === 'Escape' && viewerState.portPlacement) {
    viewerState.portPlacement = null;
    canvas.classList.remove('placing-marker');
    window.dispatchEvent(new Event('map:port-placement-cancelled'));
    status('Размещение порта отменено', 2500);
  }
  if (e.key === 'Escape' && viewerState.fortPlacement) {
    viewerState.fortPlacement = null;
    canvas.classList.remove('placing-marker');
    window.dispatchEvent(new Event('map:fort-placement-cancelled'));
    status('Размещение крепости отменено', 2500);
  }
});

window.addEventListener('local-event:pick', e => {
  viewerState.eventProvincePick = Boolean(e.detail?.active);
  canvas.classList.toggle('placing-marker', viewerState.eventProvincePick);
  status(
    viewerState.eventProvincePick ? 'Щёлкните провинцию на карте, чтобы выбрать её для события · Esc — отмена' : '',
    0,
  );
});

window.addEventListener('keydown', e => {
  if (e.key === 'Escape' && viewerState.eventProvincePick) {
    viewerState.eventProvincePick = false;
    canvas.classList.remove('placing-marker');
    status('Выбор провинции отменён', 2500);
    window.dispatchEvent(new Event('local-event:pick-cancelled'));
  }
});

window.addEventListener('application:pick', e => {
  viewerState.applicationPlacement = e.detail || null;
  status(
    viewerState.applicationPlacement?.message ||
      (viewerState.applicationPlacement?.mode === 'capital' ? 'Выберите провинцию столицы' : ''),
    0,
  );
  if (e.detail?.mode === 'provinces') {
    viewerState.applicationSelectedIds = new Set((e.detail.ids || []).map(Number));
    if (viewerState.ready) updateLayerColors();
    schedule();
  }
});

window.addEventListener('application:selection-updated', e => {
  viewerState.applicationSelectedIds = new Set((e.detail?.ids || []).map(Number));
  if (viewerState.ready) updateLayerColors();
  schedule();
});

window.addEventListener('application:clear-selection', () => {
  viewerState.applicationSelectedIds.clear();
  if (viewerState.ready) updateLayerColors();
  schedule();
});

window.addEventListener('province:updated', e => {
  const p = e.detail;
  viewerState.provinces.set(p.id, {...viewerState.provinces.get(p.id), ...p});
  thematicComponents.clear();
  for (const [layer, category] of Object.entries(p.layers || {}))
    if (!viewerState.categoryList.some(c => c.layer === layer && c.id === category.id))
      viewerState.categoryList.push({layer, ...category});
  if (viewerState.selected === p.id) select(p.id);
  updateLayerColors();
  updateTerrainTypes();
  schedule();
});

window.addEventListener('map:cache-update', e => {
  if (viewerState.ready) installMapData(e.detail);
});

window.addEventListener('map:cache-error', e =>
  status(e.detail?.message || 'Не удалось обновить карту с сервера', 4000),
);

window.addEventListener('map:refresh', async () => {
  try {
    installMapData(await api('map'));
  } catch (error) {
    status(error.message, 5000);
  }
});

document.addEventListener('visibilitychange', () => {
  if (document.hidden) clearTimeout(viewerState.syncTimer);
  else void syncMapInBackground();
});

window.addEventListener('focus', () => {
  if (!document.hidden) void syncMapInBackground();
});

window.addEventListener('map:marker-created', e => {
  viewerState.mapMarkers.push(e.detail);
  updateNeutralFlags();
  schedule();
});

window.addEventListener('map:marker-renamed', e => {
  const marker = e.detail;
  if (!marker) return;
  viewerState.mapMarkers = viewerState.mapMarkers.map(item =>
    Number(item.id) === Number(marker.id) ? {...item, ...marker} : item,
  );
  if (Number(viewerState.selectedMarkerPopup?.id) === Number(marker.id))
    viewerState.selectedMarkerPopup = {...viewerState.selectedMarkerPopup, ...marker};
  schedule();
});

window.addEventListener('map:refreshed', () => {
  if (viewerState.markerMoveDraft)
    viewerState.mapMarkers = viewerState.mapMarkers.map(item =>
      Number(item.id) === viewerState.markerMoveDraft.id
        ? {...item, x: viewerState.markerMoveDraft.x, y: viewerState.markerMoveDraft.y}
        : item,
    );
  updateNeutralFlags();
  schedule();
});

window.addEventListener('map:marker-deleted', e => {
  viewerState.mapMarkers = viewerState.mapMarkers.filter(marker => marker.id !== e.detail);
  if (viewerState.selectedMarkerPopup?.id === e.detail) viewerState.selectedMarkerPopup = null;
  updateNeutralFlags();
  schedule();
});

window.addEventListener('map:close-marker-popup', () => {
  viewerState.selectedMarkerPopup = null;
});

window.addEventListener('province:renamed', e => {
  const p = viewerState.provinces.get(e.detail.id);
  if (p) {
    p.name = e.detail.name;
    if (viewerState.selected === p.id) select(p.id);
    schedule();
  }
});

window.addEventListener('map:search', e => {
  if (viewerState.ready) select(e.detail, true);
});

window.addEventListener('map:tool', e => {
  viewerState.toolMode = e.detail;
  viewerState.toolPoints = [];
  viewerState.areaClosed = false;
  canvas.classList.toggle('measuring', !!viewerState.toolMode);
  toolResult(viewerState.toolMode ? 'Нажмите на карту' : 'Выберите инструмент');
  schedule();
});

window.addEventListener('map:finish', finishArea);

window.addEventListener('map:undo', () => {
  viewerState.toolPoints.pop();
  viewerState.areaClosed = false;
  toolResult(`Точек: ${viewerState.toolPoints.length}`);
  schedule();
});

window.addEventListener('map:clear-tool', () => {
  viewerState.toolPoints = [];
  viewerState.areaClosed = false;
  toolResult('Измерение очищено');
  schedule();
});

window.addEventListener('map:coordinate', e => {
  const [x, y] = e.detail;
  if (
    x < viewerState.region[0] ||
    x >= viewerState.region[2] ||
    y < viewerState.region[1] ||
    y >= viewerState.region[3]
  ) {
    status('Точка находится вне игровой области', 4000);
    return;
  }
  view.scale = Math.max(view.scale, 1);
  view.x = viewerState.viewportWidth / 2 - x * view.scale;
  view.y = viewerState.viewportHeight / 2 - y * view.scale;
  clampView();
  schedule();
});

window.addEventListener('map:copy-coordinates', async () => {
  if (!viewerState.lastPoint) {
    status('Сначала выберите точку на карте', 3000);
    return;
  }
  try {
    await navigator.clipboard.writeText(viewerState.lastPoint.map(v => v.toFixed(2)).join(', '));
    status('Координаты скопированы', 2500);
  } catch {
    status('Не удалось скопировать координаты', 3000);
  }
});

$('clear-selection').onclick = clearSelection;

window.addEventListener('resize', resize);

window.visualViewport?.addEventListener('resize', resize);

canvas.addEventListener('webglcontextlost', e => {
  e.preventDefault();
  viewerState.ready = false;
  status('Графический контекст потерян. Перезагрузите страницу.');
});

async function init() {
  if (!gl) throw new Error('Для просмотра карты требуется браузер с WebGL 2.');
  const data = await loadInitialMap();
  viewerState.region = data.region;
  viewerState.tileRevision = String(data.tile_revision || 0);
  viewerState.dataRevision = String(data.data_revision || 0);
  viewerState.liveRevision = String(data.live_revision || 0);
  viewerState.categoryList = data.categories;
  viewerState.mapMarkers = data.markers || [];
  viewerState.mapColonies = data.colonies || [];
  viewerState.mapTradeRoutes = data.trade_routes || [];
  viewerState.provinceAdjacency = data.adjacency || {};
  if (
    !Array.isArray(viewerState.region) ||
    viewerState.region.length !== 4 ||
    !viewerState.region.every(Number.isFinite) ||
    viewerState.region[0] < 0 ||
    viewerState.region[1] < 0 ||
    viewerState.region[2] > viewerState.width ||
    viewerState.region[3] > viewerState.height ||
    viewerState.region[0] >= viewerState.region[2] ||
    viewerState.region[1] >= viewerState.region[3]
  )
    throw new Error('Некорректные границы игровой области');
  viewerState.provinces = buildProvinceMap(data);
  viewerState.regionSlots =
    (Math.ceil(viewerState.region[2] / viewerState.tileSize) -
      Math.floor(viewerState.region[0] / viewerState.tileSize)) *
    (Math.ceil(viewerState.region[3] / viewerState.tileSize) -
      Math.floor(viewerState.region[1] / viewerState.tileSize));
  viewerState.cacheSlots = Math.min(25, viewerState.regionSlots);
  viewerState.width = 10000;
  viewerState.height = 10000;
  viewerState.tileSize = 2048;
  viewerState.columns = 5;
  viewerState.rows = 5;
  if (
    gl.getParameter(gl.MAX_TEXTURE_SIZE) < viewerState.tileSize ||
    gl.getParameter(gl.MAX_ARRAY_TEXTURE_LAYERS) < viewerState.cacheSlots
  )
    throw new Error('Браузер не поддерживает нужный размер тайлов WebGL.');
  setupGL();
  viewerState.ready = true;
  resize();
  fit();
  await hydrateUI(data);
  void refreshLocalEvents();
  status('', 0);
  void api('map/revision')
    .then(revision => {
      if (
        String(revision.data_revision || 0) !== viewerState.dataRevision ||
        String(revision.live_revision || 0) !== viewerState.liveRevision ||
        String(revision.tile_revision || '') !== viewerState.tileRevision
      )
        void syncMapInBackground();
    })
    .catch(error => console.debug('Не удалось проверить версию карты:', error.message));
  viewerState.syncTimer = setTimeout(syncMapInBackground, 60000);
}

init().catch(error => {
  console.error(error);
  status(error.message);
});
