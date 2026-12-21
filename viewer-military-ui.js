// Военные данные карты: значки, выбор формирований, прогноз движения и обновление.
import {
  militaryTokenIcons,
  schedule,
  tintedMilitaryIconCache,
  viewerState,
} from './viewer-core.js?v=battle-icon-expiry-20261221';
import {updateFogVisibility} from './viewer-gl-ui.js?v=battle-icon-expiry-20261221';
import {
  militaryBattleMapApi,
  militaryExhaustionApi,
  militaryMapApi,
  militaryOrderApi,
} from './supabase-api.js?v=battle-icon-expiry-20261221';

export function tintedMilitaryIcon(type, color) {
  const source = militaryTokenIcons[type];
  if (!source?.complete || !source.naturalWidth) return null;
  const tint = /^#[0-9a-f]{6}$/i.test(color) ? color : '#6e7669',
    key = `${type}:${tint}`;
  if (tintedMilitaryIconCache.has(key)) return tintedMilitaryIconCache.get(key);
  const icon = document.createElement('canvas');
  icon.width = 32;
  icon.height = 32;
  const iconContext = icon.getContext('2d');
  iconContext.drawImage(source, 0, 0, 32, 32);
  iconContext.globalCompositeOperation = 'source-in';
  iconContext.fillStyle = tint;
  iconContext.fillRect(0, 0, 32, 32);
  tintedMilitaryIconCache.set(key, icon);
  return icon;
}

export function pickMilitary(x, y) {
  if (viewerState.activeSettings.layer !== 'military') return null;
  const hits = viewerState.militaryHitTargets.filter(
    hit => x >= hit.left && x <= hit.right && y >= hit.top && y <= hit.bottom,
  );
  return hits.sort((a, b) => Math.hypot(x - a.x, y - a.y) - Math.hypot(x - b.x, y - b.y));
}

export function pickBattle(x, y) {
  if (viewerState.activeSettings.layer !== 'military') return null;
  const hits = viewerState.battleHitTargets.filter(
    hit => x >= hit.left && x <= hit.right && y >= hit.top && y <= hit.bottom,
  );
  return hits.sort((a, b) => Math.hypot(x - a.x, y - a.y) - Math.hypot(x - b.x, y - b.y))[0] || null;
}

export function pickConstruction(x, y) {
  for (let i = viewerState.constructionHitTargets.length - 1; i >= 0; i--) {
    const hit = viewerState.constructionHitTargets[i];
    if (x >= hit.left && x <= hit.right && y >= hit.top && y <= hit.bottom) return hit;
  }
  return null;
}

export async function refreshMapMilitary() {
  const token = ++viewerState.militaryRequestToken;
  try {
    const [data, orderData, battleData] = await Promise.all([
      militaryMapApi(),
      militaryOrderApi('snapshot').catch(() => ({orders: []})),
      militaryBattleMapApi().catch(() => ({battles: []})),
    ]);
    if (token !== viewerState.militaryRequestToken) return;
    viewerState.mapBattles = battleData?.battles || [];
    viewerState.mapMilitary = {...(data || {formations: [], garrisons: []}), battles: viewerState.mapBattles};
    for (const item of viewerState.mapMilitary.formations || [])
      item.pending_order = (orderData.orders || []).find(order => Number(order.formation_id) === Number(item.id));
    updateFogVisibility();
    window.dispatchEvent(new CustomEvent('map:military-data', {detail: viewerState.mapMilitary}));
    if (viewerState.selected) emitSelectedGarrisonInfo();
    schedule();
  } catch {
    if (token === viewerState.militaryRequestToken) {
      viewerState.mapBattles = [];
      viewerState.mapMilitary = {formations: [], garrisons: [], battles: []};
      updateFogVisibility();
      window.dispatchEvent(new CustomEvent('map:military-data', {detail: viewerState.mapMilitary}));
      if (viewerState.selected) emitSelectedGarrisonInfo();
      schedule();
    }
  }
}

export function emitSelectedGarrisonInfo() {
  const item = (viewerState.mapMilitary.garrisons || []).find(
    row => Number(row.province_id) === Number(viewerState.selected),
  );
  window.dispatchEvent(new CustomEvent('map:garrison-info', {detail: item || null}));
}

export async function requestMovementPreview() {
  const draft = viewerState.militaryMoveDraft,
    revision = ++viewerState.militaryPreviewRevision;
  if (!draft) return;
  const route = [...draft.route];
  window.dispatchEvent(
    new CustomEvent('map:movement-progress', {detail: {route, formation: draft.formation, forecast: null}}),
  );
  const stationaryPreview = militaryExhaustionApi('formation_preview', Number(draft.formation.id))
    .then(data => {
      if (revision !== viewerState.militaryPreviewRevision || viewerState.militaryMoveDraft !== draft) return;
      draft.exhaustionMap = data;
      schedule();
    })
    .catch(() => {});
  if (route.length < 2) {
    await stationaryPreview;
    return;
  }
  try {
    const last = route.at(-1),
      routeIds = route.map(point => point.province_id),
      [forecast, exhaustion] = await Promise.all([
        militaryOrderApi('preview', Number(draft.formation.id), {route: routeIds, x: last.x, y: last.y}),
        militaryExhaustionApi('route_preview', Number(draft.formation.id), {route: routeIds}).catch(() => null),
        stationaryPreview,
      ]);
    if (revision !== viewerState.militaryPreviewRevision || viewerState.militaryMoveDraft !== draft) return;
    if (exhaustion) forecast.exhaustion = exhaustion;
    window.dispatchEvent(
      new CustomEvent('map:movement-progress', {detail: {route, formation: draft.formation, forecast}}),
    );
  } catch (error) {
    if (revision !== viewerState.militaryPreviewRevision || viewerState.militaryMoveDraft !== draft) return;
    window.dispatchEvent(
      new CustomEvent('map:movement-progress', {
        detail: {route, formation: draft.formation, forecast: {error: error.message}},
      }),
    );
  }
}

export function scheduleMilitaryRefresh() {
  clearTimeout(viewerState.militaryRefreshTimer);
  if (document.hidden) return;
  viewerState.militaryRefreshTimer = setTimeout(async () => {
    await refreshMapMilitary();
    scheduleMilitaryRefresh();
  }, 45000);
}
