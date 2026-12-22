// Подписи и тематические обозначения на карте.
import {
  MARKER_HEIGHT,
  MILITARY_TOKEN_HIT_PADDING,
  MILITARY_TOKEN_RADIUS,
  ctx,
  labels,
  markerIcons,
  schedule,
  thematicComponents,
  view,
  viewerState,
} from './viewer-core.js?v=battle-sides-20261222';
import {pickProvinceId} from './viewer-input-ui.js?v=battle-sides-20261222';
import {tintedMilitaryIcon} from './viewer-military-ui.js?v=battle-sides-20261222';
import {
  drawLocalEvents,
  drawMilitaryRoute,
  drawTradeRoutes,
} from './viewer-overlays-ui.js?v=battle-sides-20261222';

export function getThematicComponents(layer) {
  if (thematicComponents.has(layer)) return thematicComponents.get(layer);
  const visited = new Set(),
    components = [];
  for (const start of viewerState.provinces.values()) {
    const category = start.layers?.[layer];
    if (!category || visited.has(start.id)) continue;
    const members = [],
      queue = [start];
    visited.add(start.id);
    for (let cursor = 0; cursor < queue.length; cursor++) {
      const province = queue[cursor];
      members.push(province);
      for (const neighborId of viewerState.provinceAdjacency[province.id] || []) {
        const neighbor = viewerState.provinces.get(neighborId);
        if (neighbor && !visited.has(neighborId) && neighbor.layers?.[layer]?.id === category.id) {
          visited.add(neighborId);
          queue.push(neighbor);
        }
      }
    }
    const area = members.reduce((sum, p) => sum + p.area, 0);
    const center = members
      .reduce((sum, p) => [sum[0] + p.center[0] * p.area, sum[1] + p.center[1] * p.area], [0, 0])
      .map(value => value / area);
    const bounds = members.reduce(
      (b, p) => {
        const r = Math.sqrt(Math.max(1, p.area) / Math.PI);
        return [
          Math.min(b[0], p.center[0] - r),
          Math.min(b[1], p.center[1] - r),
          Math.max(b[2], p.center[0] + r),
          Math.max(b[3], p.center[1] + r),
        ];
      },
      [Infinity, Infinity, -Infinity, -Infinity],
    );
    components.push({name: category.name, layer, categoryId: category.id, members, area, center, bounds});
  }
  components.sort((a, b) => b.area - a.area);
  thematicComponents.set(layer, components);
  return components;
}

export function pointOnPath(path, distance) {
  let remaining = distance;
  for (let i = 1; i < path.length; i++) {
    const a = path[i - 1],
      b = path[i],
      length = Math.hypot(b[0] - a[0], b[1] - a[1]);
    if (remaining <= length || i === path.length - 1) {
      const t = length ? Math.max(0, Math.min(1, remaining / length)) : 0;
      return {x: a[0] + (b[0] - a[0]) * t, y: a[1] + (b[1] - a[1]) * t, angle: Math.atan2(b[1] - a[1], b[0] - a[0])};
    }
    remaining -= length;
  }
  return {x: path[0][0], y: path[0][1], angle: 0};
}

export function thematicLabelPlacement(component) {
  const members = component.members;
  if (!members.length) return null;
  let xx = 0,
    xy = 0,
    yy = 0,
    total = 0;
  for (const p of members) {
    const weight = Math.max(1, p.area),
      dx = p.center[0] - component.center[0],
      dy = p.center[1] - component.center[1];
    xx += weight * dx * dx;
    xy += weight * dx * dy;
    yy += weight * dy * dy;
    total += weight;
  }
  const angle = 0.5 * Math.atan2(2 * xy, xx - yy),
    axis = [Math.cos(angle), Math.sin(angle)];
  if (axis[0] < 0) {
    axis[0] *= -1;
    axis[1] *= -1;
  }
  const normal = [-axis[1], axis[0]],
    points = members.map(p => {
      const dx = p.center[0] - component.center[0],
        dy = p.center[1] - component.center[1],
        radius = Math.sqrt(Math.max(1, p.area) / Math.PI);
      return {t: dx * axis[0] + dy * axis[1], n: dx * normal[0] + dy * normal[1], radius, weight: Math.max(1, p.area)};
    });
  const low = Math.min(...points.map(p => p.t - p.radius)),
    high = Math.max(...points.map(p => p.t + p.radius));
  const nLow = Math.min(...points.map(p => p.n - p.radius)),
    nHigh = Math.max(...points.map(p => p.n + p.radius));
  const major = high - low,
    minor = nHigh - nLow;
  if (major < 1 || minor < 1) return null;
  const bins = Math.max(3, Math.min(9, Math.round(Math.sqrt(members.length)))),
    sums = Array.from({length: bins}, () => ({n: 0, w: 0}));
  for (const p of points) {
    const index = Math.max(0, Math.min(bins - 1, Math.floor(((p.t - low) / major) * bins)));
    sums[index].n += p.n * p.weight;
    sums[index].w += p.weight;
  }
  const values = sums.map((bin, i) => (bin.w ? bin.n / bin.w : null));
  for (let i = 0; i < bins; i++)
    if (values[i] === null) {
      let before = i - 1,
        after = i + 1;
      while (before >= 0 && values[before] === null) before--;
      while (after < bins && values[after] === null) after++;
      values[i] =
        before >= 0 && after < bins
          ? values[before] + ((values[after] - values[before]) * (i - before)) / (after - before)
          : before >= 0
            ? values[before]
            : after < bins
              ? values[after]
              : 0;
    }
  const smoothed = values.map(
    (value, i) => (values[Math.max(0, i - 1)] + 2 * value + values[Math.min(bins - 1, i + 1)]) / 4,
  );
  const path = smoothed.map((n, i) => {
    const t = low + (major * i) / (bins - 1);
    return [component.center[0] + axis[0] * t + normal[0] * n, component.center[1] + axis[1] * t + normal[1] * n];
  });
  const pathLength = path.slice(1).reduce((sum, p, i) => sum + Math.hypot(p[0] - path[i][0], p[1] - path[i][1]), 0);
  ctx.save();
  ctx.font = '600 100px system-ui';
  const textRatio = ctx.measureText(component.name).width / 100;
  ctx.restore();
  let fontSize = Math.min(minor * 0.29, (major * 0.34) / Math.max(textRatio, 0.1));
  if (fontSize * view.scale < 8) return {deferred: true};
  for (let attempt = 0; attempt < 4; attempt++, fontSize *= 0.82) {
    const textWidth = textRatio * fontSize;
    if (textWidth > pathLength * 0.9) continue;
    const start = (pathLength - textWidth) / 2,
      samples = 5;
    let fits = true,
      waiting = false;
    for (let i = 0; i < samples && fits; i++) {
      const point = pointOnPath(path, start + (textWidth * i) / (samples - 1)),
        nx = -Math.sin(point.angle),
        ny = Math.cos(point.angle);
      for (const offset of [-fontSize * 0.5, 0, fontSize * 0.5]) {
        const wx = point.x + nx * offset,
          wy = point.y + ny * offset,
          tx = Math.floor(wx / viewerState.tileSize),
          ty = Math.floor(wy / viewerState.tileSize);
        if (
          wx < viewerState.region[0] ||
          wy < viewerState.region[1] ||
          wx >= viewerState.region[2] ||
          wy >= viewerState.region[3]
        ) {
          fits = false;
          break;
        }
        const sx = wx * view.scale + view.x,
          sy = wy * view.scale + view.y;
        if (sx < 0 || sx > viewerState.viewportWidth || sy < 0 || sy > viewerState.viewportHeight) continue;
        if (!viewerState.tileCache.has(`${tx},${ty}`)) {
          waiting = true;
          fits = false;
          break;
        }
        const id = pickProvinceId(wx * view.scale + view.x, wy * view.scale + view.y),
          province = viewerState.provinces.get(id);
        if (!province || String(province.layers?.[component.layer]?.id) !== String(component.categoryId)) {
          fits = false;
          break;
        }
      }
    }
    if (waiting) return undefined;
    if (fits) return {path, pathLength, fontSize, hidden: false};
  }
  return null;
}

export function drawThematicLabel(component, placement, paint = true) {
  if (placement.hidden) return null;
  const fontSize = placement.fontSize * view.scale;
  if (fontSize < 8) return null;
  ctx.save();
  ctx.font = `700 ${fontSize}px system-ui`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.lineJoin = 'round';
  ctx.lineWidth = Math.max(0.75, fontSize * 0.06);
  ctx.strokeStyle = '#13232ddd';
  ctx.fillStyle = '#e7c667';
  const chars = Array.from(component.name),
    widths = chars.map(char => ctx.measureText(char).width),
    textWidth = widths.reduce((a, b) => a + b, 0),
    start = (placement.pathLength - textWidth / view.scale) / 2;
  let cursor = 0,
    minX = Infinity,
    minY = Infinity,
    maxX = -Infinity,
    maxY = -Infinity;
  for (let i = 0; i < chars.length; i++) {
    const point = pointOnPath(placement.path, start + (cursor + widths[i] / 2) / view.scale);
    cursor += widths[i];
    const x = point.x * view.scale + view.x,
      y = point.y * view.scale + view.y,
      halfWidth = (widths[i] + fontSize) * 0.5;
    minX = Math.min(minX, x - halfWidth);
    maxX = Math.max(maxX, x + halfWidth);
    minY = Math.min(minY, y - fontSize);
    maxY = Math.max(maxY, y + fontSize);
    if (paint) {
      ctx.save();
      ctx.translate(x, y);
      ctx.rotate(point.angle);
      ctx.strokeText(chars[i], 0, 0);
      ctx.fillText(chars[i], 0, 0);
      ctx.restore();
    }
  }
  const outline = Math.max(0.75, fontSize * 0.06);
  ctx.restore();
  return {left: minX - outline, right: maxX + outline, top: minY - outline, bottom: maxY + outline};
}

function drawBattleBadges() {
  if (viewerState.activeSettings.layer !== 'military') return;
  const battles = [...(viewerState.mapBattles || [])].sort(
    (a, b) => Number(a.status === 'resolved') - Number(b.status === 'resolved'),
  );
  const safeColor = value => (/^#[0-9a-f]{6}$/i.test(value || '') ? value : '#a89984');
  const roundRect = (x, y, width, height, radius) => {
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.arcTo(x + width, y, x + width, y + height, radius);
    ctx.arcTo(x + width, y + height, x, y + height, radius);
    ctx.arcTo(x, y + height, x, y, radius);
    ctx.arcTo(x, y, x + width, y, radius);
    ctx.closePath();
  };
  for (const battle of battles) {
    const province = viewerState.provinces.get(Number(battle.province_id));
    if (!province) continue;
    const centerX = Number(province.center?.[0]) * view.scale + view.x,
      centerY = Number(province.center?.[1]) * view.scale + view.y;
    if (!Number.isFinite(centerX) || !Number.isFinite(centerY)) continue;
    if (centerX < -80 || centerY < -80 || centerX > viewerState.viewportWidth + 80 ||
        centerY > viewerState.viewportHeight + 80) continue;
    const size = Math.max(13, Math.min(21, 8 + view.scale * 2.8));
    const offsets = [[1, -1], [1, 1], [-1, -1], [-1, 1], [0, -1.6], [0, 1.6], [1.7, 0], [-1.7, 0]];
    let x = centerX + size * 1.1,
      y = centerY - size * 1.1;
    for (const [dx, dy] of offsets) {
      const candidateX = centerX + dx * size * 1.25,
        candidateY = centerY + dy * size * 1.25;
      if (!viewerState.militaryHitTargets.some(token =>
        Math.hypot(token.x - candidateX, token.y - candidateY) < size + Math.max(3, MILITARY_TOKEN_RADIUS * view.scale),
      )) {
        x = candidateX;
        y = candidateY;
        break;
      }
    }
    const resolved = battle.status === 'resolved';
    const needsAdmin = battle.status === 'needs_admin';
    ctx.save();
    roundRect(x - size, y - size, size * 2, size * 2, size * 0.35);
    ctx.fillStyle = resolved ? '#2f3a2b' : '#1d2021';
    ctx.fill();
    ctx.lineWidth = Math.max(1, size * 0.12);
    ctx.strokeStyle = resolved ? '#a9b665' : needsAdmin ? '#fb4934' : '#e7c667';
    ctx.stroke();
    ctx.lineCap = 'round';
    ctx.lineWidth = Math.max(1, size * 0.14);
    ctx.strokeStyle = safeColor(battle.attacker_color);
    ctx.beginPath();
    ctx.arc(x, y, size * 0.82, Math.PI * 0.64, Math.PI * 1.36);
    ctx.stroke();
    ctx.strokeStyle = safeColor(battle.defender_color);
    ctx.beginPath();
    ctx.arc(x, y, size * 0.82, -Math.PI * 0.36, Math.PI * 0.36);
    ctx.stroke();
    if (battle.third_state_name) {
      ctx.strokeStyle = safeColor(battle.third_color);
      ctx.lineWidth = Math.max(1, size * 0.1);
      ctx.beginPath();
      ctx.arc(x, y, size * 0.56, 0, Math.PI * 2);
      ctx.stroke();
      ctx.lineWidth = Math.max(1, size * 0.14);
    }
    ctx.strokeStyle = '#fbf1c7';
    ctx.lineWidth = Math.max(1.2, size * 0.16);
    ctx.beginPath();
    ctx.moveTo(x - size * 0.45, y - size * 0.48);
    ctx.lineTo(x + size * 0.45, y + size * 0.48);
    ctx.moveTo(x + size * 0.45, y - size * 0.48);
    ctx.lineTo(x - size * 0.45, y + size * 0.48);
    ctx.stroke();
    const markX = x + size * 0.68,
      markY = y + size * 0.68,
      markR = size * 0.36;
    ctx.fillStyle = '#282828';
    ctx.strokeStyle = resolved ? '#a9b665' : needsAdmin ? '#fb4934' : '#e7c667';
    ctx.lineWidth = Math.max(1, size * 0.11);
    ctx.beginPath();
    ctx.arc(markX, markY, markR, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();
    ctx.fillStyle = '#fbf1c7';
    ctx.strokeStyle = '#fbf1c7';
    ctx.lineWidth = Math.max(1, size * 0.1);
    if (resolved) {
      ctx.beginPath();
      ctx.moveTo(markX - markR * 0.35, markY);
      ctx.lineTo(markX - markR * 0.05, markY + markR * 0.32);
      ctx.lineTo(markX + markR * 0.45, markY - markR * 0.32);
      ctx.stroke();
    } else if (needsAdmin) {
      ctx.font = `700 ${Math.max(8, size * 0.62)}px system-ui`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText('!', markX, markY + 0.5);
    } else {
      ctx.beginPath();
      ctx.moveTo(markX - markR * 0.36, markY - markR * 0.34);
      ctx.lineTo(markX + markR * 0.36, markY - markR * 0.34);
      ctx.lineTo(markX - markR * 0.36, markY + markR * 0.34);
      ctx.lineTo(markX + markR * 0.36, markY + markR * 0.34);
      ctx.closePath();
      ctx.stroke();
    }
    if (size >= 16) {
      ctx.font = '600 11px system-ui';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'top';
      const winnerName =
        battle.winner_side === 'attacker'
          ? battle.attacker_state_name
          : battle.winner_side === 'third'
            ? battle.third_state_name
            : battle.defender_state_name;
      const label = resolved
        ? `Победа: ${winnerName || '—'}`
        : needsAdmin
          ? 'Бой · нужны стороны'
          : 'Бой · ожидает расчёта';
      const textWidth = ctx.measureText(label).width,
        labelX = x - textWidth / 2 - 5,
        labelY = y + size + 4;
      ctx.fillStyle = '#1d2021e6';
      roundRect(labelX, labelY, textWidth + 10, 18, 3);
      ctx.fill();
      ctx.fillStyle = resolved ? '#d5c4a1' : '#fabd2f';
      ctx.fillText(label, x, labelY + 3);
    }
    ctx.restore();
    const coarse = matchMedia('(pointer:coarse)').matches,
      padding = Math.max(size + 3, coarse ? 22 : 0);
    viewerState.battleHitTargets.push({
      left: x - padding,
      right: x + padding,
      top: y - padding,
      bottom: y + padding,
      x,
      y,
      item: battle,
    });
  }
}

export function drawLabels() {
  const dprX = labels.width / viewerState.viewportWidth,
    dprY = labels.height / viewerState.viewportHeight;
  // Markers are part of the map composition: their anchors, icon sizes, and label offsets all follow map zoom.
  ctx.setTransform(dprX, 0, 0, dprY, 0, 0);
  ctx.clearRect(0, 0, viewerState.viewportWidth, viewerState.viewportHeight);
  drawTradeRoutes();
  drawLocalEvents();
  const pendingBattleByFormation = new Map();
  for (const battle of viewerState.mapBattles || []) {
    if (!['pending', 'needs_admin'].includes(battle.status)) continue;
    for (const id of battle.participant_formation_ids || []) pendingBattleByFormation.set(Number(id), battle);
  }
  const showMarkers =
    (Object.keys(markerIcons).some(type => viewerState.activeSettings.markers?.[type]) &&
      viewerState.mapMarkers.length > 0) ||
    viewerState.activeSettings.markers?.capital ||
    viewerState.activeSettings.markers?.city;
  if (
    !viewerState.showIds &&
    !Object.values(viewerState.activeSettings.information).some(Boolean) &&
    !showMarkers &&
    viewerState.activeSettings.layer !== 'military' &&
    !viewerState.militaryMoveDraft?.exhaustionMap?.losses?.length
  )
    return;
  const markersByProvince = new Map();
  for (const marker of viewerState.mapMarkers)
    if (viewerState.activeSettings.markers?.[marker.type]) {
      const list = markersByProvince.get(marker.province_id) || [];
      list.push(marker);
      markersByProvince.set(marker.province_id, list);
    }
  ctx.font = '600 11px system-ui';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.lineWidth = 3;
  ctx.strokeStyle = '#13232ddd';
  ctx.fillStyle = '#fff9e8';
  const occupied = new Set(),
    labelRects = [],
    markerIconRects = [],
    markerLabels = [],
    provinceLabels = [];
  const ordered = [...viewerState.provinces.values()].sort(
    (a, b) => (b.id === viewerState.selected) - (a.id === viewerState.selected) || b.area - a.area,
  );
  const markersForProvince = p => {
    const list = markersByProvince.get(p.id) || [];
    if (viewerState.activeSettings.markers?.capital && p.has_capital_marker && !list.some(m => m.type === 'capital'))
      list.push({type: 'capital', name: p.name});
    if (viewerState.activeSettings.markers?.city && p.has_city_marker && !list.some(m => m.type === 'city'))
      list.push({type: 'city', name: p.name});
    return list;
  };
  // Сначала рисуем все маркеры и запоминаем их прямоугольники. Маркеры
  // являются препятствиями для подписей, но сами никогда не смещаются.
  for (const p of ordered) {
    if (
      p.center[0] < viewerState.region[0] ||
      p.center[1] < viewerState.region[1] ||
      p.center[0] >= viewerState.region[2] ||
      p.center[1] >= viewerState.region[3]
    )
      continue;
    const visibleMarkers = markersForProvince(p);
    const markerRows = viewerState.activeSettings.markers?.names ? visibleMarkers.filter(marker => marker.name) : [];
    for (const marker of visibleMarkers) {
      const mx = (Number.isFinite(marker.x) ? marker.x : p.center[0]) * view.scale + view.x;
      const my = (Number.isFinite(marker.y) ? marker.y : p.center[1]) * view.scale + view.y;
      const size = (MARKER_HEIGHT[marker.type] || 10) * view.scale,
        image = markerIcons[marker.type];
      const imageRatio = image?.naturalWidth && image?.naturalHeight ? image.naturalWidth / image.naturalHeight : 1;
      const iconWidth = size * imageRatio;
      if (
        mx < -iconWidth ||
        my < -size ||
        mx > viewerState.viewportWidth + iconWidth ||
        my > viewerState.viewportHeight + size
      )
        continue;
      if (image?.complete && image.naturalWidth) {
        ctx.drawImage(image, mx - iconWidth / 2, my - size / 2, iconWidth, size);
        const rect = {
          left: mx - iconWidth / 2 - 2,
          right: mx + iconWidth / 2 + 2,
          top: my - size / 2 - 2,
          bottom: my + size / 2 + 2,
        };
        markerIconRects.push(rect);
        labelRects.push(rect);
      }
      if (markerRows.includes(marker) && marker.name) markerLabels.push({name: marker.name, mx, my, size, iconWidth});
    }
  }
  // Подписи маркеров размещаем после всех иконок, чтобы ни один маркер не
  // оказался поверх текста. Смещаем только текст, маркеры не двигаем.
  for (const label of markerLabels) {
    const {name, mx, my, size, iconWidth} = label;
    const labelSize = Math.max(9, size * (2 / 3));
    ctx.font = `600 ${labelSize}px system-ui`;
    const width = ctx.measureText(name).width;
    const gap = 4,
      pad = 2;
    const candidates = [
      {x: mx + iconWidth / 2 + gap, y: my, align: 'left', left: mx + iconWidth / 2 + gap, top: my - labelSize / 2},
      {
        x: mx - iconWidth / 2 - gap - width,
        y: my,
        align: 'left',
        left: mx - iconWidth / 2 - gap - width,
        top: my - labelSize / 2,
      },
      {
        x: mx,
        y: my - size / 2 - labelSize / 2 - gap,
        align: 'center',
        left: mx - width / 2,
        top: my - size / 2 - labelSize - gap,
      },
      {x: mx, y: my + size / 2 + labelSize / 2 + gap, align: 'center', left: mx - width / 2, top: my + size / 2 + gap},
    ];
    const rectFor = candidate => ({
      left: candidate.left - pad,
      right: candidate.left + width + pad,
      top: candidate.top - pad,
      bottom: candidate.top + labelSize + pad,
    });
    const overlapArea = (rect, list) =>
      list.reduce((sum, other) => {
        const w = Math.min(rect.right, other.right) - Math.max(rect.left, other.left);
        const h = Math.min(rect.bottom, other.bottom) - Math.max(rect.top, other.top);
        return sum + (w > 0 && h > 0 ? w * h : 0);
      }, 0);
    const inside = rect =>
      rect.right > 0 &&
      rect.left < viewerState.viewportWidth &&
      rect.bottom > 0 &&
      rect.top < viewerState.viewportHeight;
    const options = candidates
      .map((candidate, index) => ({candidate, index, rect: rectFor(candidate)}))
      .filter(item => inside(item.rect));
    const markerFree = options.filter(item => overlapArea(item.rect, markerIconRects) === 0);
    const byTextOverlap = (a, b) => overlapArea(a.rect, labelRects) - overlapArea(b.rect, labelRects);
    // Подпись всегда ставим вплотную к маркеру; пересечение с другим текстом
    // допустимо, а перекрывать сами маркеры — нет.
    const chosen = markerFree.sort(byTextOverlap)[0];
    if (!chosen) continue;
    ctx.textAlign = chosen.candidate.align;
    ctx.textBaseline = 'middle';
    ctx.lineWidth = 0.75 * view.scale;
    ctx.lineJoin = 'round';
    ctx.strokeStyle = '#000';
    ctx.fillStyle = '#fff';
    ctx.strokeText(name, chosen.candidate.x, chosen.candidate.y);
    ctx.fillText(name, chosen.candidate.x, chosen.candidate.y);
    labelRects.push(chosen.rect);
  }
  // Названия провинций уступают маркерам и их подписям.
  for (const p of ordered) {
    if (
      p.center[0] < viewerState.region[0] ||
      p.center[1] < viewerState.region[1] ||
      p.center[0] >= viewerState.region[2] ||
      p.center[1] >= viewerState.region[3]
    )
      continue;
    const x = p.center[0] * view.scale + view.x,
      y = p.center[1] * view.scale + view.y;
    const key = `${Math.floor(x / 42)},${Math.floor(y / 18)}`;
    if (x < -30 || y < -10 || x > viewerState.viewportWidth + 30 || y > viewerState.viewportHeight + 10) continue;
    if (occupied.has(key) && p.id !== viewerState.selected) continue;
    const hasVisibleMarker = markersForProvince(p).length > 0;
    const text = viewerState.showIds
      ? String(p.id)
      : (!hasVisibleMarker || !viewerState.activeSettings.markers?.names) &&
          viewerState.activeSettings.information.provinces
        ? p.name
        : '';
    if (!text) continue;
    ctx.font = '600 11px system-ui';
    const textWidth = ctx.measureText(text).width;
    const labelRect = {left: x - textWidth / 2 - 3, right: x + textWidth / 2 + 3, top: y - 9, bottom: y + 9};
    provinceLabels.push({text, x, y, rect: labelRect});
    occupied.add(key);
  }
  for (const item of provinceLabels) {
    if (
      labelRects.some(
        other =>
          item.rect.left < other.right + 4 &&
          item.rect.right > other.left - 4 &&
          item.rect.top < other.bottom + 4 &&
          item.rect.bottom > other.top - 4,
      )
    )
      continue;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.font = '600 11px system-ui';
    ctx.lineWidth = 3;
    ctx.strokeStyle = '#13232ddd';
    ctx.fillStyle = '#fff9e8';
    labelRects.push(item.rect);
    ctx.strokeText(item.text, item.x, item.y);
    ctx.fillText(item.text, item.x, item.y);
  }
  // Во время выбора маршрута у каждой подходящей провинции показываем ставку
  // небоевых потерь, которую сервер рассчитал для выбранного формирования.
  const lossRows = viewerState.militaryMoveDraft?.exhaustionMap?.losses;
  if (Array.isArray(lossRows) && lossRows.length) {
    const lossByProvince = new Map(lossRows.map(row => [Number(row.province_id), Number(row.loss_percent)]));
    ctx.save();
    ctx.font = '700 11px system-ui';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    for (const p of ordered) {
      if (!lossByProvince.has(Number(p.id))) continue;
      const x = p.center[0] * view.scale + view.x,
        y = p.center[1] * view.scale + view.y + 14;
      if (x < -28 || y < -16 || x > viewerState.viewportWidth + 28 || y > viewerState.viewportHeight + 16) continue;
      const loss = lossByProvince.get(Number(p.id)),
        text = `${loss.toLocaleString('ru-RU', {maximumFractionDigits: 1})}%`,
        width = ctx.measureText(text).width + 10;
      ctx.globalAlpha = 0.94;
      ctx.fillStyle = loss >= 10 ? '#a12a2a' : loss > 0 ? '#a75b13' : '#42534b';
      ctx.beginPath();
      if (ctx.roundRect) ctx.roundRect(x - width / 2, y - 8, width, 16, 5);
      else ctx.rect(x - width / 2, y - 8, width, 16);
      ctx.fill();
      ctx.globalAlpha = 1;
      ctx.fillStyle = '#fffdf4';
      ctx.fillText(text, x, y + 0.5);
    }
    ctx.restore();
  }
  let pendingLabelLayout = false,
    layoutsThisFrame = 0;
  for (const layer of ['states', 'races', 'religions', 'resources', 'trade']) {
    if (!viewerState.activeSettings.information[layer]) continue;
    const components = getThematicComponents(layer);
    for (const component of components) {
      const [minX, minY, maxX, maxY] = component.bounds.map(
        (value, index) => value * view.scale + (index % 2 === 0 ? view.x : view.y),
      );
      if (maxX < 0 || minX > viewerState.viewportWidth || maxY < 0 || minY > viewerState.viewportHeight) continue;
      if (
        !component.labelPlacement &&
        !component.labelWaiting &&
        component.labelDeferredScale !== view.scale &&
        layoutsThisFrame < 2
      ) {
        layoutsThisFrame++;
        const placement = thematicLabelPlacement(component);
        if (placement === undefined) component.labelWaiting = true;
        else if (placement?.deferred) component.labelDeferredScale = view.scale;
        else component.labelPlacement = placement || {hidden: true};
      }
      if (!component.labelPlacement) {
        if (!component.labelWaiting && component.labelDeferredScale !== view.scale && layoutsThisFrame >= 2)
          pendingLabelLayout = true;
        continue;
      }
      const rect = drawThematicLabel(component, component.labelPlacement, false);
      if (!rect) continue;
      if (
        rect.right < 0 ||
        rect.left > viewerState.viewportWidth ||
        rect.bottom < 0 ||
        rect.top > viewerState.viewportHeight
      )
        continue;
      const key = `${Math.floor((rect.left + rect.right) / 84)},${Math.floor((rect.top + rect.bottom) / 36)}`;
      if (
        occupied.has(key) ||
        labelRects.some(
          other =>
            rect.left < other.right + 4 &&
            rect.right > other.left - 4 &&
            rect.top < other.bottom + 4 &&
            rect.bottom > other.top - 4,
        )
      )
        continue;
      occupied.add(key);
      labelRects.push(rect);
      drawThematicLabel(component, component.labelPlacement, true);
    }
  }
  viewerState.militaryHitTargets = [];
  viewerState.battleHitTargets = [];
  if (viewerState.activeSettings.layer === 'military') {
    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    for (const item of viewerState.mapMilitary.formations || []) {
      const order = item.pending_order;
      if (!order) continue;
      if (pendingBattleByFormation.has(Number(item.id))) continue;
      const route = order.route.map((id, index) =>
        index === 0
          ? {x: Number(item.x), y: Number(item.y)}
          : index === order.route.length - 1
            ? {x: Number(order.destination_x), y: Number(order.destination_y)}
            : {
                x: Number(viewerState.provinces.get(Number(id))?.center?.[0]),
                y: Number(viewerState.provinces.get(Number(id))?.center?.[1]),
              },
      );
      ctx.globalAlpha = 1;
      drawMilitaryRoute(route);
    }
    ctx.restore();
  }
  if (viewerState.militaryMoveDraft?.route?.length > 1) {
    ctx.save();
    ctx.globalAlpha = 1;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    drawMilitaryRoute(viewerState.militaryMoveDraft.route);
    ctx.restore();
  }
  if (viewerState.activeSettings.layer === 'military') {
    const tokens = (viewerState.mapMilitary.formations || []).map(item => ({
      ...item,
      token_type: item.domain === 'naval' ? 'fleet' : 'army',
    }));
    tokens.sort(
      (a, b) =>
        Number(a.province_id) - Number(b.province_id) ||
        String(a.token_type).localeCompare(String(b.token_type)) ||
        Number(a.id || 0) - Number(b.id || 0),
    );
    for (const item of tokens) {
      const province = viewerState.provinces.get(Number(item.province_id));
      if (!province) continue;
      const x = Number(item.x ?? province.center[0]) * view.scale + view.x,
        y = Number(item.y ?? province.center[1]) * view.scale + view.y;
      const r = MILITARY_TOKEN_RADIUS * view.scale,
        padding = matchMedia('(pointer:coarse)').matches
          ? Math.max(MILITARY_TOKEN_HIT_PADDING * view.scale, 22 - r)
          : MILITARY_TOKEN_HIT_PADDING * view.scale;
      if (x < -240 || y < -240 || x > viewerState.viewportWidth + 240 || y > viewerState.viewportHeight + 240) continue;
      const color = /^#[0-9a-f]{6}$/i.test(item.state_color) ? item.state_color : '#6e7669';
      ctx.save();
      ctx.fillStyle = '#fff';
      ctx.strokeStyle = color;
      ctx.lineWidth = 1 * view.scale;
      ctx.beginPath();
      ctx.arc(x, y, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
      const icon = tintedMilitaryIcon(item.token_type, color),
        iconSize = r * 1.8;
      if (icon) ctx.drawImage(icon, x - iconSize / 2, y - iconSize / 2, iconSize, iconSize);
      if (pendingBattleByFormation.has(Number(item.id))) {
        const markX = x + r * 0.72,
          markY = y - r * 0.72,
          markR = Math.max(3.5, r * 0.48);
        ctx.fillStyle = '#1d2021';
        ctx.strokeStyle = '#e7c667';
        ctx.lineWidth = Math.max(1, r * 0.12);
        ctx.beginPath();
        ctx.arc(markX, markY, markR, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
        ctx.strokeStyle = '#fbf1c7';
        ctx.lineWidth = Math.max(1, r * 0.1);
        ctx.beginPath();
        ctx.moveTo(markX - markR * 0.53, markY - markR * 0.53);
        ctx.lineTo(markX + markR * 0.53, markY + markR * 0.53);
        ctx.moveTo(markX + markR * 0.53, markY - markR * 0.53);
        ctx.lineTo(markX - markR * 0.53, markY + markR * 0.53);
        ctx.stroke();
      }
      ctx.restore();
      viewerState.militaryHitTargets.push({
        left: x - r - padding,
        right: x + r + padding,
        top: y - r - padding,
        bottom: y + r + padding,
        x,
        y,
        item,
      });
    }
    drawBattleBadges();
  }
  viewerState.constructionHitTargets = [];
  for (const item of viewerState.mapMilitary.constructions || []) {
    const x = Number(item.x) * view.scale + view.x,
      y = Number(item.y) * view.scale + view.y;
    if (
      !Number.isFinite(x) ||
      !Number.isFinite(y) ||
      x < -32 ||
      y < -32 ||
      x > viewerState.viewportWidth + 32 ||
      y > viewerState.viewportHeight + 32
    )
      continue;
    const size = Math.max(16, Math.min(26, 18 * view.scale)),
      image = markerIcons[item.object_type === 'port' ? 'port' : 'fortress'];
    if (image?.complete && image.naturalWidth) {
      const width = (size * image.naturalWidth) / image.naturalHeight;
      ctx.save();
      ctx.globalAlpha = 0.42;
      ctx.drawImage(image, x - width / 2, y - size / 2, width, size);
      ctx.restore();
    }
    ctx.save();
    ctx.fillStyle = '#111612ed';
    ctx.strokeStyle = /^#[0-9a-f]{6}$/i.test(item.state_color) ? item.state_color : '#e7c667';
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.arc(x + size * 0.38, y - size * 0.34, 7, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();
    ctx.translate(x + size * 0.38, y - size * 0.34);
    ctx.rotate(-Math.PI / 4);
    ctx.fillStyle = '#f0cf67';
    ctx.fillRect(-1, 0, 2, 7);
    ctx.fillRect(-4, -3, 8, 3);
    ctx.restore();
    viewerState.constructionHitTargets.push({
      left: x - size * 0.7,
      right: x + size * 0.7,
      top: y - size * 0.7,
      bottom: y + size * 0.7,
      item: {...item, token_type: 'construction'},
    });
  }
  if (pendingLabelLayout) schedule();
}
