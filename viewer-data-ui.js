// Загрузка и установка снимка карты, фоновая синхронизация.
import {
  provinceProjectionCache,
  provinceProjectionPending,
  schedule,
  thematicComponents,
  view,
  viewerState,
} from './viewer-core.js?v=population-losses-modular-20261220';
import {
  resetTileCache,
  updateFogVisibility,
  updateLayerColors,
  updateTerrainTypes,
} from './viewer-gl-ui.js?v=population-losses-modular-20261220';
import {select} from './viewer-input-ui.js?v=population-losses-modular-20261220';
import {isOlderMapRevision} from './projection-sync.js?v=auto-recovery-20261031';
import {api} from './ui.js?v=population-losses-modular-20261220';

export function buildProvinceMap(data) {
  const slotMap = data.resource_slots || {};
  const cityMap = data.state_cities || {};
  return new Map(
    data.provinces.map(p => {
      const slots = slotMap[p.id] || p.slots || null;
      const cityInfo = p.layers?.states?.id != null ? cityMap[String(p.layers.states.id)] : null;
      let layers = p.layers;
      if (slots && slots.length) {
        const primary = slots[2] || slots[1] || slots[0];
        const category = (data.categories || []).find(item => item.layer === 'resources' && item.name === primary);
        if (category) layers = {...p.layers, resources: {...category}};
      }
      return [
        p.id,
        {...p, slots, layers, city_count: cityInfo?.count ?? null, city_limit: cityInfo?.limit ?? null, rgb: p.id},
      ];
    }),
  );
}

export function installMapData(data) {
  if (
    viewerState.ready &&
    isOlderMapRevision(data, {data_revision: viewerState.dataRevision, live_revision: viewerState.liveRevision})
  )
    return;
  const nextTileRevision = String(data.tile_revision || 0),
    nextRegion = data.region || viewerState.region,
    regionChanged = JSON.stringify(nextRegion) !== JSON.stringify(viewerState.region),
    tileChanged = nextTileRevision !== viewerState.tileRevision;
  viewerState.tileRevision = nextTileRevision;
  viewerState.dataRevision = String(data.data_revision || 0);
  viewerState.liveRevision = String(data.live_revision || viewerState.liveRevision);
  viewerState.region = nextRegion;
  viewerState.regionSlots =
    (Math.ceil(viewerState.region[2] / viewerState.tileSize) -
      Math.floor(viewerState.region[0] / viewerState.tileSize)) *
    (Math.ceil(viewerState.region[3] / viewerState.tileSize) -
      Math.floor(viewerState.region[1] / viewerState.tileSize));
  if (viewerState.ready && (tileChanged || regionChanged))
    resetTileCache(Math.min(viewerState.regionSlots, view.scale > view.min * 1.8 ? 12 : 25));
  viewerState.categoryList = data.categories;
  viewerState.mapMarkers = data.markers || [];
  viewerState.mapColonies = data.colonies || [];
  viewerState.mapTradeRoutes = data.trade_routes || [];
  viewerState.provinces = buildProvinceMap(data);
  viewerState.provinceAdjacency = data.adjacency || {};
  provinceProjectionCache.clear();
  provinceProjectionPending.clear();
  thematicComponents.clear();
  window.dispatchEvent(new CustomEvent('map:refreshed', {detail: data}));
  if (viewerState.selected && !viewerState.provinces.has(viewerState.selected)) viewerState.selected = 0;
  if (viewerState.selected) select(viewerState.selected);
  updateLayerColors();
  updateTerrainTypes();
  updateFogVisibility();
  schedule();
}

export async function syncMapInBackground() {
  clearTimeout(viewerState.syncTimer);
  if (
    !viewerState.ready ||
    document.hidden ||
    viewerState.syncInProgress ||
    window.FAUXLORE_CONFIG?.backend !== 'supabase'
  ) {
    if (viewerState.ready && window.FAUXLORE_CONFIG?.backend === 'supabase')
      viewerState.syncTimer = setTimeout(syncMapInBackground, 60000);
    return;
  }
  viewerState.syncInProgress = true;
  try {
    const revision = await api('map/revision'),
      nextData = String(revision.data_revision || 0),
      nextLive = String(revision.live_revision || 0),
      nextTiles = String(revision.tile_revision || '');
    if (
      nextData !== viewerState.dataRevision ||
      nextLive !== viewerState.liveRevision ||
      nextTiles !== viewerState.tileRevision
    ) {
      const data = await api('map');
      installMapData(data);
    }
  } catch (error) {
    console.debug('Фоновое обновление карты не выполнено:', error.message);
  } finally {
    viewerState.syncInProgress = false;
    if (viewerState.ready && window.FAUXLORE_CONFIG?.backend === 'supabase')
      viewerState.syncTimer = setTimeout(syncMapInBackground, 60000);
  }
}
