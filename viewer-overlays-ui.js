// Отрисовка локальных событий, торговых путей, маршрута армии и измерений.
import {ctx, schedule, view, viewerState} from './viewer-core.js?v=population-losses-modular-20261220';
import {closeLocalEvent, positionLocalEvent} from './local-events.js?v=population-losses-modular-20261220';
import {localEventsApi} from './supabase-api.js?v=population-losses-modular-20261220';

export async function refreshLocalEvents() {
  const request = ++viewerState.localEventRequest;
  try {
    const events = await localEventsApi('list');
    if (request === viewerState.localEventRequest) {
      viewerState.mapLocalEvents = events;
      if (
        viewerState.selectedLocalEventId !== null &&
        !events.some(event => String(event.id) === viewerState.selectedLocalEventId)
      )
        closeLocalEvent();
      schedule();
    }
  } catch (error) {
    console.debug('Не удалось обновить местные события:', error.message);
  }
}

export function drawLocalEvents() {
  viewerState.localEventHitTargets = [];
  if (viewerState.activeSettings.information.events === false) {
    closeLocalEvent();
    return;
  }
  const groups = new Map();
  for (const event of viewerState.mapLocalEvents) {
    const list = groups.get(Number(event.province_id)) || [];
    list.push(event);
    groups.set(Number(event.province_id), list);
  }
  ctx.save();
  ctx.lineWidth = 1.5;
  ctx.font = '700 15px system-ui';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  for (const [id, events] of groups) {
    const province = viewerState.provinces.get(id);
    if (!province?.center) continue;
    const anchorX = province.center[0] * view.scale + view.x,
      anchorY = province.center[1] * view.scale + view.y;
    const size = 28,
      gap = 4;
    events.forEach((event, index) => {
      const x = anchorX + (index - (events.length - 1) / 2) * (size + gap),
        y = anchorY - 22;
      if (x < -50 || y < -50 || x > viewerState.viewportWidth + 50 || y > viewerState.viewportHeight + 50) return;
      const l = x - size / 2,
        r = x + size / 2,
        t = y - size / 2,
        b = y + size / 2,
        corner = 8;
      ctx.fillStyle = '#1c211c';
      ctx.strokeStyle = '#e7c667';
      ctx.lineJoin = 'round';
      ctx.beginPath();
      ctx.moveTo(l + corner, t);
      ctx.lineTo(r - corner, t);
      ctx.quadraticCurveTo(r, t, r, t + corner);
      ctx.lineTo(r, b - corner);
      ctx.quadraticCurveTo(r, b, r - corner, b);
      ctx.lineTo(x + 5, b);
      ctx.lineTo(x, b + 7);
      ctx.lineTo(x - 5, b);
      ctx.lineTo(l + corner, b);
      ctx.quadraticCurveTo(l, b, l, b - corner);
      ctx.lineTo(l, t + corner);
      ctx.quadraticCurveTo(l, t, l + corner, t);
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = '#e7c667';
      ctx.fillText('!', x, y + 0.5);
      viewerState.localEventHitTargets.push({left: l, right: r, top: t, bottom: b + 7, x, y, event});
    });
  }
  ctx.restore();
  if (viewerState.selectedLocalEventId !== null) {
    const hit = viewerState.localEventHitTargets.find(
      item => String(item.event.id) === viewerState.selectedLocalEventId,
    );
    positionLocalEvent(
      hit
        ? {
            x: hit.x,
            y: hit.y,
            visible:
              hit.x >= 0 && hit.x <= viewerState.viewportWidth && hit.y >= 0 && hit.y <= viewerState.viewportHeight,
          }
        : {visible: false},
    );
  }
}

export function drawTradeRoutes() {
  if (!viewerState.activeSettings.information.routes || !viewerState.mapTradeRoutes.length) return;
  const provincePoint = id => {
    const province = viewerState.provinces.get(Number(id));
    if (!province) return null;
    const center = Array.isArray(province.center) ? province.center : null;
    return center && Number.isFinite(Number(center[0])) && Number.isFinite(Number(center[1]))
      ? [Number(center[0]), Number(center[1])]
      : null;
  };
  const cityPoint = (provinceId, stateId) => {
    const marker = viewerState.mapMarkers.find(
      item =>
        Number(item.province_id) === Number(provinceId) &&
        ['city', 'capital'].includes(item.type) &&
        (!stateId || Number(item.state_id) === Number(stateId)),
    );
    if (marker && Number.isFinite(Number(marker.x)) && Number.isFinite(Number(marker.y)))
      return [Number(marker.x), Number(marker.y)];
    return provincePoint(provinceId);
  };
  ctx.save();
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  for (const route of viewerState.mapTradeRoutes) {
    const ids = route.route_province_ids || [];
    if (ids.length < 2) continue;
    const points = [
      cityPoint(ids[0], route.from_state_id),
      ...ids.slice(1, -1).map(provincePoint),
      cityPoint(ids[ids.length - 1], route.to_state_id),
    ];
    if (points.some(point => !point)) continue;
    ctx.beginPath();
    points.forEach(([x, y], i) => {
      x = x * view.scale + view.x;
      y = y * view.scale + view.y;
      i ? ctx.lineTo(x, y) : ctx.moveTo(x, y);
    });
    ctx.setLineDash([7, 5]);
    ctx.strokeStyle = '#10100d';
    ctx.lineWidth = 4;
    ctx.stroke();
    ctx.strokeStyle = '#f0cf66';
    ctx.lineWidth = 2;
    ctx.stroke();
  }
  ctx.restore();
}

export function drawMilitaryRoute(route) {
  if (!Array.isArray(route) || route.length < 2) return;
  const points = route.map(point => ({
    x: Number(point.x) * view.scale + view.x,
    y: Number(point.y) * view.scale + view.y,
  }));
  if (points.some(point => !Number.isFinite(point.x) || !Number.isFinite(point.y))) return;
  ctx.beginPath();
  ctx.moveTo(points[0].x, points[0].y);
  for (const point of points.slice(1)) ctx.lineTo(point.x, point.y);
  ctx.setLineDash([7, 5]);
  ctx.strokeStyle = '#101311';
  ctx.lineWidth = 5;
  ctx.stroke();
  ctx.strokeStyle = '#ffe06a';
  ctx.lineWidth = 2.5;
  ctx.stroke();
  ctx.setLineDash([]);
  for (const point of [points[0], points.at(-1)]) {
    ctx.beginPath();
    ctx.arc(point.x, point.y, 4, 0, Math.PI * 2);
    ctx.fillStyle = '#ffe06a';
    ctx.fill();
    ctx.lineWidth = 1.75;
    ctx.strokeStyle = '#101311';
    ctx.stroke();
  }
}

export function drawMeasurements() {
  if (!viewerState.toolPoints.length) return;
  ctx.save();
  ctx.strokeStyle = '#e7c667';
  ctx.fillStyle = '#e7c667';
  ctx.lineWidth = 2;
  ctx.setLineDash([5, 4]);
  ctx.beginPath();
  viewerState.toolPoints.forEach((p, i) => {
    const x = p[0] * view.scale + view.x,
      y = p[1] * view.scale + view.y;
    if (i) ctx.lineTo(x, y);
    else ctx.moveTo(x, y);
  });
  if (viewerState.areaClosed) {
    ctx.closePath();
    ctx.fillStyle = '#e7c66730';
    ctx.fill();
  }
  ctx.stroke();
  ctx.setLineDash([]);
  for (const p of viewerState.toolPoints) {
    ctx.beginPath();
    ctx.arc(p[0] * view.scale + view.x, p[1] * view.scale + view.y, 4, 0, Math.PI * 2);
    ctx.fillStyle = '#e7c667';
    ctx.fill();
  }
  ctx.restore();
}
