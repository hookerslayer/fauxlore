// Ввод и выбор: клики карты, масштаб, выделение провинций, маркеры и редактор.
import {
  $,
  MARKER_HEIGHT,
  canvas,
  gl,
  html,
  labels,
  markerIcons,
  pointers,
  provinceIconId,
  provinceProjectionCache,
  provinceProjectionPending,
  schedule,
  status,
  view,
  viewerState,
} from './viewer-core.js?v=battle-icon-expiry-20261221';
import {neutralMarkersInProvince, uniforms} from './viewer-gl-ui.js?v=battle-icon-expiry-20261221';
import {
  emitSelectedGarrisonInfo,
  pickBattle,
  pickConstruction,
  pickMilitary,
  refreshMapMilitary,
  requestMovementPreview,
} from './viewer-military-ui.js?v=battle-icon-expiry-20261221';
import {closeLocalEvent, showLocalEvent} from './local-events.js?v=battle-icon-expiry-20261221';
import {distance, niceLength, polygonArea, simplePolygon} from './map-tools.js';
import {scheduleAutomaticRetry} from './projection-sync.js?v=auto-recovery-20261031';
import {militaryOrderApi, upgradeProvinceCityApi} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {
  TERRAIN_FIELD_CONFIG,
  api,
  canRenameMarker,
  canRenameProvince,
  consistentProvinceProjectionApi,
  isAdmin,
  isAdminEditing,
  isAdminPainting,
} from './ui.js?v=battle-icon-expiry-20261221';

export function updateScale() {
  const length = niceLength(140 / view.scale),
    pixels = length * view.scale;
  $('scale-distance').textContent = `${length.toLocaleString('ru-RU', {maximumFractionDigits: 2})} km`;
  $('scale-area').textContent = `${(length * length).toLocaleString('ru-RU', {maximumFractionDigits: 2})} km² ▫`;
  $('scale-area').title = 'Площадь квадрата со стороной, равной длине полоски';
  $('scale-line').style.width = `${pixels}px`;
}

export function toolResult(text) {
  window.dispatchEvent(new CustomEvent('tools:result', {detail: text}));
}

export function finishArea() {
  if (viewerState.toolMode !== 'area') return;
  if (!simplePolygon(viewerState.toolPoints)) {
    status('Нужен контур из трёх и более точек без самопересечений', 4000);
    return;
  }
  viewerState.areaClosed = true;
  toolResult(`Площадь: ${polygonArea(viewerState.toolPoints).toLocaleString('ru-RU', {maximumFractionDigits: 2})} km²`);
  schedule();
}

export function mapClick(x, y) {
  const p = [(x - view.x) / view.scale, (y - view.y) / view.scale];
  if (
    p[0] < viewerState.region[0] ||
    p[0] >= viewerState.region[2] ||
    p[1] < viewerState.region[1] ||
    p[1] >= viewerState.region[3]
  )
    return;
  viewerState.lastPoint = p;
  if (viewerState.militaryChipPlacement) {
    const placement = viewerState.militaryChipPlacement,
      id = pickProvinceId(x, y);
    if (!isAdmin() && Number(id) !== Number(placement.province_id)) {
      status('Фишку можно перемещать только внутри её провинции.', 3000);
      return;
    }
    const action = isAdmin() && Number(id) !== Number(placement.province_id) ? 'admin_move' : 'place';
    void militaryOrderApi(action, Number(placement.id), {province_id: Number(id), x: p[0], y: p[1]})
      .then(() => {
        viewerState.militaryChipPlacement = null;
        status('Фишка перемещена.', 2500);
        void refreshMapMilitary();
      })
      .catch(error => status(error.message, 5000));
    return;
  }
  if (viewerState.militaryMoveDraft) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id),
      draft = viewerState.militaryMoveDraft;
    if (!province || province.kind !== (draft.formation.domain === 'naval' ? 'sea' : 'land')) {
      status('Выберите провинцию нужного типа.', 3000);
      return;
    }
    const previous = draft.route.at(-1);
    if (
      Number(previous.province_id) !== Number(id) &&
      !(viewerState.provinceAdjacency[previous.province_id] || []).includes(Number(id))
    ) {
      status('Выберите соседнюю провинцию.', 3000);
      return;
    }
    const port =
      draft.formation.domain === 'naval'
        ? viewerState.mapMarkers.find(
            marker =>
              marker.type === 'port' &&
              Number(marker.province_id) === Number(id) &&
              Number(marker.state_id) === Number(draft.formation.state_id),
          ) ||
          viewerState.mapMarkers.find(marker => marker.type === 'port' && Number(marker.province_id) === Number(id))
        : null;
    const point = port ? {x: Number(port.x), y: Number(port.y)} : {x: p[0], y: p[1]};
    if (Number(previous.province_id) === Number(id))
      draft.route[draft.route.length - 1] = {...point, province_id: Number(id)};
    else draft.route.push({...point, province_id: Number(id)});
    void requestMovementPreview();
    schedule();
    return;
  }
  if (viewerState.colonizationRouteMode) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id);
    if (!province) {
      status('Нажмите внутри морской провинции.', 2500);
      return;
    }
    window.dispatchEvent(new CustomEvent('colonization:route-province-picked', {detail: province}));
    return;
  }
  if (viewerState.tradeRouteMode) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id);
    if (!province) {
      status('Нажмите внутри провинции маршрута.', 2500);
      return;
    }
    window.dispatchEvent(new CustomEvent('trade:route-province-picked', {detail: province}));
    return;
  }
  if (viewerState.eventProvincePick) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id);
    if (!province || province.kind !== 'land') {
      status('Выберите сухопутную провинцию', 2500);
      return;
    }
    viewerState.eventProvincePick = false;
    canvas.classList.remove('placing-marker');
    window.dispatchEvent(
      new CustomEvent('local-event:province-picked', {detail: {id: Number(province.id), name: province.name}}),
    );
    return;
  }
  if (viewerState.applicationPlacement) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id);
    if (!province || province.kind !== 'land') {
      status('Выберите сухопутную провинцию', 2500);
      return;
    }
    if (viewerState.applicationPlacement.mode === 'capital' && !viewerState.applicationPlacement.ids.includes(id)) {
      status('Столица должна находиться в выбранной провинции', 3000);
      return;
    }
    if (viewerState.applicationPlacement.mode === 'provinces' && !province.layers?.trade) {
      status('Нельзя выбрать провинцию без назначенной торговой зоны', 3500);
      return;
    }
    if (
      viewerState.applicationPlacement.mode === 'provinces' &&
      (province.layers?.states || province.application_pending)
    ) {
      status('Провинция занята или зарезервирована', 3000);
      return;
    }
    window.dispatchEvent(new CustomEvent('application:province-picked', {detail: {...province, x: p[0], y: p[1]}}));
    return;
  }
  if (viewerState.portPlacement) {
    const id = pickProvinceId(x, y);
    if (id !== Number(viewerState.portPlacement.province_id)) {
      status('Щёлкните внутри выбранной морской провинции', 2500);
      return;
    }
    const placement = viewerState.portPlacement;
    viewerState.portPlacement = null;
    canvas.classList.remove('placing-marker');
    window.dispatchEvent(
      new CustomEvent('map:port-location-selected', {
        detail: {province_id: id, x: p[0], y: p[1], state_id: placement.state_id},
      }),
    );
    status('Строю порт в выбранной точке…', 0);
    return;
  }
  if (viewerState.fortPlacement) {
    const id = pickProvinceId(x, y);
    if (id !== Number(viewerState.fortPlacement.province_id)) {
      status('Щёлкните внутри выбранной сухопутной провинции', 2500);
      return;
    }
    const placement = viewerState.fortPlacement;
    viewerState.fortPlacement = null;
    canvas.classList.remove('placing-marker');
    window.dispatchEvent(
      new CustomEvent('map:fort-location-selected', {
        detail: {province_id: id, x: p[0], y: p[1], state_id: placement.state_id, level: placement.level},
      }),
    );
    return;
  }
  if (viewerState.markerPlacement) {
    const province_id = pickProvinceId(x, y);
    if (!province_id) {
      status('Укажите точку внутри провинции', 3000);
      return;
    }
    const draft = viewerState.markerPlacement;
    viewerState.markerPlacement = null;
    window.dispatchEvent(
      new CustomEvent('map:marker-location-selected', {detail: {...draft, province_id, x: p[0], y: p[1]}}),
    );
    status('Сохраняю маркер…', 2500);
    return;
  }
  const eventHit = [...viewerState.localEventHitTargets]
    .reverse()
    .find(hit => x >= hit.left && x <= hit.right && y >= hit.top && y <= hit.bottom);
  if (eventHit) {
    showLocalEvent(eventHit.event, {x: eventHit.x, y: eventHit.y});
    viewerState.selectedLocalEventId = String(eventHit.event.id);
    return;
  }
  closeLocalEvent();
  const battleHit = pickBattle(x, y);
  if (battleHit) {
    viewerState.selectedMarkerPopup = null;
    window.dispatchEvent(new Event('map:close-marker-popup'));
    window.dispatchEvent(new Event('map:close-military-popup'));
    window.dispatchEvent(
      new CustomEvent('map:battle-selected', {
        detail: {...battleHit.item, screenX: x, screenY: y},
      }),
    );
    return;
  }
  const militaryHit = pickMilitary(x, y);
  if (militaryHit?.length) {
    viewerState.selectedMarkerPopup = null;
    window.dispatchEvent(new Event('map:close-marker-popup'));
    if (militaryHit.length === 1)
      window.dispatchEvent(
        new CustomEvent('map:military-selected', {detail: {...militaryHit[0].item, screenX: x, screenY: y}}),
      );
    else
      window.dispatchEvent(
        new CustomEvent('map:military-choose', {
          detail: {items: militaryHit.map(hit => hit.item), screenX: x, screenY: y},
        }),
      );
    return;
  }
  const marker = pickMarker(x, y);
  const canOpenMarker = !!marker && (canRenameMarker(marker) || ['fortress', 'capital', 'city'].includes(marker.type));
  if (marker && canOpenMarker) {
    viewerState.selectedMarkerPopup = marker;
    window.dispatchEvent(new CustomEvent('map:marker-selected', {detail: {...marker, screenX: x, screenY: y}}));
    return;
  }
  viewerState.selectedMarkerPopup = null;
  window.dispatchEvent(new CustomEvent('map:close-marker-popup'));
  const constructionHit = pickConstruction(x, y);
  if (constructionHit) {
    window.dispatchEvent(
      new CustomEvent('map:military-selected', {detail: {...constructionHit.item, screenX: x, screenY: y}}),
    );
    return;
  }
  window.dispatchEvent(new Event('map:close-military-popup'));
  if (isAdminPainting() && viewerState.adminPaint) {
    const id = pickProvinceId(x, y),
      province = viewerState.provinces.get(id);
    if (!province) {
      status('Нажмите на провинцию', 2500);
      return;
    }
    if (province.kind !== 'land') {
      status('Морские объекты нельзя редактировать', 2500);
      return;
    }
    select(id);
    api(`admin/provinces/${id}`, {
      method: 'PATCH',
      body: JSON.stringify({[viewerState.adminPaint.field]: viewerState.adminPaint.value}),
    })
      .then(result => window.dispatchEvent(new CustomEvent('province:updated', {detail: result})))
      .catch(error => status(error.message, 4000));
    return;
  }
  if (!viewerState.toolMode) {
    pick(x, y);
    return;
  }
  if (viewerState.toolMode === 'coordinates') {
    viewerState.toolPoints = [p];
    toolResult(`X: ${p[0].toFixed(2)} · Y: ${p[1].toFixed(2)}`);
  }
  if (viewerState.toolMode === 'distance') {
    if (viewerState.toolPoints.length >= 2) viewerState.toolPoints = [];
    viewerState.toolPoints.push(p);
    toolResult(
      viewerState.toolPoints.length === 2
        ? `Расстояние: ${distance(...viewerState.toolPoints).toLocaleString('ru-RU', {maximumFractionDigits: 2})} km`
        : 'Выберите вторую точку',
    );
  }
  if (viewerState.toolMode === 'area') {
    if (viewerState.areaClosed) {
      viewerState.toolPoints = [];
      viewerState.areaClosed = false;
    }
    if (!viewerState.toolPoints.length || distance(viewerState.toolPoints.at(-1), p) > 1e-6)
      viewerState.toolPoints.push(p);
    toolResult(`Точек: ${viewerState.toolPoints.length}. Нажмите «Завершить».`);
  }
  schedule();
}

export function resize() {
  const oldW = Number(canvas.dataset.cssWidth) || viewerState.viewportWidth,
    oldH = Number(canvas.dataset.cssHeight) || viewerState.viewportHeight;
  const rect = canvas.getBoundingClientRect();
  viewerState.viewportWidth = rect.width || window.innerWidth;
  viewerState.viewportHeight = rect.height || window.innerHeight;
  const dpr = Math.min(devicePixelRatio || 1, 2);
  canvas.width = labels.width = Math.round(viewerState.viewportWidth * dpr);
  canvas.height = labels.height = Math.round(viewerState.viewportHeight * dpr);
  canvas.dataset.dpr = dpr;
  canvas.dataset.cssWidth = viewerState.viewportWidth;
  canvas.dataset.cssHeight = viewerState.viewportHeight;
  view.min = Math.min(
    viewerState.viewportWidth / (viewerState.region[2] - viewerState.region[0]),
    viewerState.viewportHeight / (viewerState.region[3] - viewerState.region[1]),
  );
  if (viewerState.ready) {
    view.x += (viewerState.viewportWidth - oldW) / 2;
    view.y += (viewerState.viewportHeight - oldH) / 2;
    clampView();
  }
  schedule();
}

export function clampView() {
  view.scale = Math.max(view.min, Math.min(view.max, view.scale));
  const clampAxis = (v, start, end, screen) =>
    (end - start) * view.scale <= screen
      ? (screen - (start + end) * view.scale) / 2
      : Math.max(screen - end * view.scale, Math.min(-start * view.scale, v));
  view.x = clampAxis(view.x, viewerState.region[0], viewerState.region[2], viewerState.viewportWidth);
  view.y = clampAxis(view.y, viewerState.region[1], viewerState.region[3], viewerState.viewportHeight);
}

export function fit() {
  view.scale = view.min;
  view.x = (viewerState.viewportWidth - (viewerState.region[0] + viewerState.region[2]) * view.scale) / 2;
  view.y = (viewerState.viewportHeight - (viewerState.region[1] + viewerState.region[3]) * view.scale) / 2;
  clampView();
  schedule();
}

export function zoom(factor, x = viewerState.viewportWidth / 2, y = viewerState.viewportHeight / 2) {
  if (!viewerState.ready) return;
  const next = Math.max(view.min, Math.min(view.max, view.scale * factor));
  const ratio = next / view.scale;
  view.x = x - (x - view.x) * ratio;
  view.y = y - (y - view.y) * ratio;
  view.scale = next;
  clampView();
  schedule();
}

export function select(id, focus = false) {
  const p = viewerState.provinces.get(id);
  if (!p) {
    status(`Провинция с ID ${id} не найдена в игровой области`, 4000);
    return;
  }
  viewerState.selected = id;
  $('selection').hidden = false;
  $('selection').classList.toggle('admin-edit', p.kind === 'land' && isAdminEditing());
  $('selection-title').textContent = p.name;
  const iconHost = $('selection-icons');
  iconHost?.replaceChildren();
  if (iconHost && p.kind === 'land') {
    const appendIcon = (iconId, tooltip, ariaLabel) => {
      if (!iconId) return;
      const item = document.createElement('span');
      item.className = 'selection-icon';
      item.tabIndex = 0;
      item.dataset.tooltip = tooltip;
      item.setAttribute('aria-label', ariaLabel);
      const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
      svg.setAttribute('viewBox', '0 0 24 24');
      svg.setAttribute('aria-hidden', 'true');
      svg.classList.add('selection-icon-svg');
      const use = document.createElementNS('http://www.w3.org/2000/svg', 'use');
      use.setAttribute('href', `assets/icons/province-icons.svg#${iconId}`);
      svg.append(use);
      item.append(svg);
      iconHost.append(item);
    };
    for (const [layer, label] of [
      ['races', 'Раса'],
      ['religions', 'Религия'],
    ]) {
      const category = p.layers?.[layer];
      if (!category?.name) continue;
      appendIcon(provinceIconId(layer, category.name), category.name, `${label}: ${category.name}`);
    }
    (p.slots || []).slice(0, 3).forEach((name, index) => {
      if (!name) return;
      appendIcon(provinceIconId('resources', name), `${index + 1}. ${name}`, `Ресурс ${index + 1}: ${name}`);
    });
  }
  const relationLine = $('selection-relations');
  relationLine.replaceChildren();
  if (p.kind === 'land' && p.layers?.states?.id != null) {
    const appendState = (stateId, stateName, label) => {
      const row = document.createElement('div');
      row.className = 'selection-state-link';
      const flag = document.createElement('span');
      flag.className = 'diplomacy-flag';
      flag.dataset.stateFlag = String(stateId);
      const category = viewerState.categoryList.find(
        item => item.layer === 'states' && Number(item.id) === Number(stateId),
      );
      flag.style.setProperty('--state-color', category?.color || '#697264');
      row.append(flag);
      const link = document.createElement('button');
      link.type = 'button';
      link.textContent = `${label}: ${stateName}`;
      link.onclick = () =>
        window.dispatchEvent(new CustomEvent('ui:open-diplomacy-state', {detail: {stateId: Number(stateId)}}));
      row.append(link);
      relationLine.append(row);
    };
    appendState(p.layers.states.id, p.layers.states.name, 'Владелец');
    if (p.occupation) {
      const occupier = viewerState.categoryList.find(
        item =>
          item.layer === 'states' &&
          item.name.toLocaleLowerCase('ru-RU') === String(p.occupation).toLocaleLowerCase('ru-RU'),
      );
      if (occupier && Number(occupier.id) !== Number(p.layers.states.id))
        appendState(occupier.id, occupier.name, 'Контролирует');
    }
    window.dispatchEvent(new CustomEvent('ui:hydrate-state-flags', {detail: {root: relationLine}}));
  }
  const details = $('selection-details');
  details.replaceChildren();
  const val = value => (value === null || value === undefined || value === '' ? '—' : value);
  const fieldLabel = (layer, value) =>
    TERRAIN_FIELD_CONFIG[layer]?.values.find(option => option.code === value)?.label ?? (value || '—');
  // Projections require state inputs supplied only to its controller.
  const occupiedByOther = p.occupation && p.occupation !== p.layers?.states?.name;
  const canSeeEconomy =
    isAdmin() || (occupiedByOther ? p.occupation_estate_tax_rates != null : p.layers?.states?.estate_tax_rates != null);
  const economy = canSeeEconomy ? provinceProjectionCache.get(id) || {} : {};
  const entries =
    p.kind === 'sea'
      ? [
          ['ID', id],
          ['Название', p.name],
          ['Площадь', `${p.area.toLocaleString('ru-RU')} km²`],
          ['Тип объекта', 'Море'],
        ]
      : [
          ['ID', id],
          ['Тип объекта', p.kind === 'lake' ? 'Озеро' : 'Суша'],
          ['Название', p.name],
          ['Раса', p.layers?.races?.name],
          ['Религия', p.layers?.religions?.name],
          ['Государство', p.layers?.states?.name],
          ['Оккупация', p.occupation],
          ['Тип провинции', p.province_class || p.province_type],
          ['Население', Number(p.population ?? 0).toLocaleString('ru-RU')],
          ['Прирост населения (расчёт)', economy.populationGrowth?.toLocaleString('ru-RU')],
          ['Торговый статус', p.trade_status],
          [
            'Ресурсы',
            (p.slots || []).some(Boolean)
              ? p.slots
                  .map((name, index) => (name ? `${index + 1}. ${name}` : null))
                  .filter(Boolean)
                  .join(' · ')
              : '—',
          ],
          ['Торговая зона', p.layers?.trade?.name],
          ['Развитие', p.development],
          ['Текущий контроль', `${Number(p.current_control ?? p.control ?? 100).toLocaleString('ru-RU')}%`],
          ['Потолок КМ', `${Number(p.control_cap ?? 100).toLocaleString('ru-RU')}%`],
          ['Налоги (расчёт)', economy.taxes],
          ['Производство, G (расчёт)', economy.production],
          ['Торговое влияние (расчёт)', economy.tradeInfluence],
          ['Прирост рекрутов (расчёт)', economy.recruitGrowth],
          ['Лимит рекрутов (расчёт)', economy.recruitLimit],
          ['Ценность (расчёт)', economy.value ?? null],
          ['Климат', p.layers?.climate?.name],
          ['Рельеф', fieldLabel('relief', p.relief)],
          ['Местность', fieldLabel('landform', p.landform)],
          ['Почва', fieldLabel('soil', p.soil)],
          ['Площадь', `${p.area.toLocaleString('ru-RU')} km²`],
        ];
  if (p.kind === 'land' && !p.layers?.states?.id && neutralMarkersInProvince(id).length)
    entries.push(['Колонизация', 'Недоступна: в провинции есть нейтральный маркер']);
  const projectionFields = {
    'Прирост населения (расчёт)': 'populationGrowth',
    'Налоги (расчёт)': 'taxes',
    'Производство, G (расчёт)': 'production',
    'Торговое влияние (расчёт)': 'tradeInfluence',
    'Прирост рекрутов (расчёт)': 'recruitGrowth',
    'Лимит рекрутов (расчёт)': 'recruitLimit',
    'Ценность (расчёт)': 'value',
    'Текущий контроль': 'currentControl',
    'Потолок КМ': 'controlCap',
  };
  for (const [label, value] of entries) {
    const div = document.createElement('div');
    div.className = 'province-field';
    if (projectionFields[label]) div.dataset.projectionKey = projectionFields[label];
    if (label === 'Текущий контроль') div.title = 'Текущий контроль с учётом всех модификаторов.';
    if (label === 'Потолок КМ') div.title = 'Потолок КМ с учётом типа провинции и перегруза лимита развития.';
    const name = document.createElement('span');
    name.textContent = `${label}: `;
    const content = document.createElement('strong');
    content.textContent = val(value);
    div.append(name, content);
    details.append(div);
  }
  // Доступность повышения (класс, развитие, лимит городов) проверяет upgrade_province_city.
  if (p.kind === 'land' && p.province_class === 'Городок') {
    const upgradeButton = document.createElement('button');
    upgradeButton.type = 'button';
    upgradeButton.className = 'province-upgrade-button';
    upgradeButton.textContent = 'Повысить до города';
    upgradeButton.onclick = async () => {
      upgradeButton.disabled = true;
      try {
        const result = await upgradeProvinceCityApi(id);
        status(`Провинция повышена до города (${result.city_count}/${result.city_limit})`, 5000);
        window.dispatchEvent(new Event('map:refresh'));
      } catch (error) {
        status(error.message, 5000);
        upgradeButton.disabled = false;
      }
    };
    details.append(upgradeButton);
  }
  if (p.kind === 'land' && canSeeEconomy && !provinceProjectionCache.has(id) && !provinceProjectionPending.has(id)) {
    const request = consistentProvinceProjectionApi(id)
      .then(result => {
        provinceProjectionCache.set(id, result);
        if (viewerState.selected !== id) return;
        document
          .querySelector('#selection-details')
          ?.querySelectorAll('[data-projection-key]')
          .forEach(field => {
            const key = field.dataset.projectionKey,
              value = result[key];
            field.querySelector('strong').textContent =
              value == null
                ? '—'
                : Number(value).toLocaleString('ru-RU') + (['currentControl', 'controlCap'].includes(key) ? '%' : '');
            if (key === 'currentControl' && value != null)
              field.title = `Текущий контроль с учётом всех модификаторов: ${Number(value).toLocaleString('ru-RU')}%`;
            if (key === 'controlCap' && value != null)
              field.title =
                `Потолок КМ с учётом типа провинции и перегруза лимита: ` +
                `${Number(value).toLocaleString('ru-RU')}` +
                `%`;
          });
      })
      .catch(error => {
        if (viewerState.selected === id && details.isConnected) {
          status(`${error.message}. Повторяю автоматически.`, 4000);
          scheduleAutomaticRetry({
            isActive: () => viewerState.selected === id && details.isConnected,
            attempt: () => select(id),
          });
        }
      })
      .finally(() => {
        if (provinceProjectionPending.get(id) === request) provinceProjectionPending.delete(id);
      });
    provinceProjectionPending.set(id, request);
  }
  if (p.kind === 'land')
    for (const [group, label, layer, turnsField, targetField] of [
      ['race', 'Расы', 'races', 'race_assimilation_turns', 'race_assimilation_target_id'],
      ['religion', 'Религии', 'religions', 'religion_assimilation_turns', 'religion_assimilation_target_id'],
    ]) {
      const turns = Number(p[turnsField] || 0);
      if (turns < 1) continue;
      const target = viewerState.categoryList.find(
        category => category.layer === layer && Number(category.id) === Number(p[targetField]),
      );
      const field = document.createElement('div');
      field.className = 'province-field province-assimilation-progress';
      field.textContent =
        `Ассимиляция ` +
        `${label.toLocaleLowerCase('ru-RU')}` +
        `: ` +
        `${turns.toLocaleString('ru-RU')}` +
        ` ход. до ` +
        `${target?.name || 'официальной группы'}` +
        `${p.occupation ? ' · на паузе из-за оккупации' : ''}`;
      details.append(field);
    }
  if (p.kind === 'land' && p.layers?.states?.id != null && (isAdmin() || canRenameProvince(p.layers.states.id))) {
    const link = document.createElement('button');
    link.type = 'button';
    link.className = 'selection-open-data';
    link.textContent = 'Открыть в провинциях';
    link.onclick = () =>
      window.dispatchEvent(new CustomEvent('ui:open-province', {detail: {id: p.id, stateId: p.layers.states.id}}));
    details.append(link);
  }
  if (p.kind === 'land' && isAdminEditing()) renderAdminEditor(p, details);
  else if (p.kind === 'land' && canRenameProvince(p.layers?.states?.id)) renderNameEditor(p, details);
  window.dispatchEvent(new CustomEvent('map:selection-changed', {detail: p}));
  emitSelectedGarrisonInfo();
  if ($('province-id')) $('province-id').value = id;
  // Новая карточка открывается с шапки: название и крестик всегда видны, даже
  // если предыдущую карточку прокручивали вниз.
  $('selection').scrollTop = 0;
  if (focus) {
    const [bx0, by0, bx1, by1] = p.bbox;
    const [x0, y0, x1, y1] = [
      Math.max(bx0, viewerState.region[0]),
      Math.max(by0, viewerState.region[1]),
      Math.min(bx1, viewerState.region[2] - 1),
      Math.min(by1, viewerState.region[3] - 1),
    ];
    const panelSpace = viewerState.viewportWidth > 600 ? 340 : 128;
    view.scale = Math.max(
      view.min,
      Math.min(
        view.max,
        ((viewerState.viewportWidth - panelSpace) / Math.max(x1 - x0 + 1, 40)) * 0.65,
        (viewerState.viewportHeight / Math.max(y1 - y0 + 1, 40)) * 0.65,
      ),
    );
    view.x =
      (viewerState.viewportWidth + (viewerState.viewportWidth > 600 ? 290 : 0)) / 2 - ((x0 + x1) / 2) * view.scale;
    view.y = viewerState.viewportHeight / 2 - ((y0 + y1) / 2) * view.scale;
    clampView();
  }
  schedule();
}

export function renderAdminEditor(p, host) {
  const form = document.createElement('form');
  form.id = 'province-admin-form';
  form.className = 'province-editor';
  const categories = viewerState.categoryList;
  const choice = (name, title, layer) =>
    `<label class="field"><span>` +
    `${title}` +
    `</span><select name="` +
    `${name}` +
    `"><option value="">—</option>` +
    `${categories
      .filter(c => c.layer === layer)
      .map(
        c =>
          `<option value="` +
          `${html(c.name)}` +
          `" ` +
          `${p.layers?.[layer]?.id === c.id ? 'selected' : ''}` +
          `>` +
          `${html(c.name)}` +
          `</option>`,
      )
      .join('')}` +
    `</select></label>`;
  const terrainChoice = (name, title, layer) =>
    `<label class="field"><span>` +
    `${title}` +
    `</span><select name="` +
    `${name}` +
    `"><option value="">—</option>` +
    `${TERRAIN_FIELD_CONFIG[layer].values
      .map(
        ({code, label}) =>
          `<option value="` +
          `${code}` +
          `" ` +
          `${p[layer] === code ? 'selected' : ''}` +
          `>` +
          `${label}` +
          `</option>`,
      )
      .join('')}` +
    `</select></label>`;
  form.innerHTML =
    `<div class="editor-grid"><label class="field"><span>Название</span><input ` +
    `name="name" value="` +
    `${html(p.name)}` +
    `" maxlength="120" required></label>` +
    `${choice('race', 'Раса', 'races')}` +
    `${choice('religion', 'Религия', 'religions')}` +
    `<label class="field"><span>Государство</span><input name="state" list="state-` +
    `options" value="` +
    `${html(p.layers?.states?.name || '')}` +
    `" data-original="` +
    `${html(p.layers?.states?.name || '')}` +
    `"><datalist id="state-options">` +
    `${categories
      .filter(c => c.layer === 'states')
      .map(c => `<option value="${html(c.name)}">`)
      .join('')}` +
    `</datalist></label><label class="field"><span>Оккупация</span><select ` +
    `name="occupation"><option value="">— нет —</option>` +
    `${categories
      .filter(c => c.layer === 'states')
      .map(c => `<option value="${html(c.name)}" ${p.occupation === c.name ? 'selected' : ''}>${html(c.name)}</option>`)
      .join('')}` +
    `</select></label><label class="field"><span>Тип провинции</span><input value="` +
    `${html(p.province_class || p.province_type || 'Поселение')}` +
    `" readonly></label><label class="field"><span>Население</span><input ` +
    `name="population" type="number" min="0" max="2000000000" step="1" value="` +
    `${p.population ?? 0}` +
    `"></label><label class="field"><span>Контроль, %</span><input name="control" ` +
    `type="number" min="0" max="100" step="1" value="` +
    `${p.control ?? 100}` +
    `" required></label><label class="field"><span>Торговый статус</span><select ` +
    `name="trade_status">` +
    `${['Отсутствует', 'Устье реки', 'Природный порт', 'Центр торговли I', 'Центр торговли II', 'Центр торговли III']
      .map(
        value =>
          `<option value="` +
          `${value}` +
          `" ` +
          `${(p.trade_status || 'Отсутствует') === value ? 'selected' : ''}` +
          `>` +
          `${value}` +
          `</option>`,
      )
      .join('')}` +
    `</select></label>` +
    `${choice('resource', 'Ресурс', 'resources')}` +
    `${choice('trade', 'Торговая зона', 'trade')}` +
    `<label class="field"><span>Развитие</span><input name="development" type="number" ` +
    `min="0" step="1" value="` +
    `${p.development ?? ''}` +
    `"></label>` +
    `${choice('climate', 'Климат', 'climate')}` +
    `${terrainChoice('relief', 'Рельеф', 'relief')}` +
    `${terrainChoice('landform', 'Местность', 'landform')}` +
    `${terrainChoice('soil', 'Почва', 'soil')}` +
    `<label class="check-row"><span>Маркер: Столица</span><input name="capital" ` +
    `type="checkbox" data-original="` +
    `${p.has_capital_marker ? 'true' : 'false'}` +
    `" ` +
    `${p.has_capital_marker ? 'checked' : ''}` +
    `></label><label class="check-row"><span>Маркер: Город</span><input name="city" ` +
    `type="checkbox" data-original="` +
    `${p.has_city_marker ? 'true' : 'false'}` +
    `" ` +
    `${p.has_city_marker ? 'checked' : ''}` +
    `></label></div><p class="hint">Тип определяется маркерами; после колонизации без ` +
    `маркеров устанавливается Регион.</p><button class="primary" type="submit">Сохранить ` +
    `изменения</button>`;
  host.append(form);
  form.onsubmit = async event => {
    event.preventDefault();
    const data = new FormData(form),
      payload = {};
    for (const key of ['name', 'race', 'religion', 'resource', 'trade', 'climate', 'relief', 'landform', 'soil'])
      payload[key] = data.get(key) || null;
    payload.control = Number(data.get('control'));
    payload.occupation = data.get('occupation') || null;
    payload.trade_status = data.get('trade_status');
    payload.population = Number(data.get('population'));
    const stateInput = form.elements.state;
    if (stateInput.value.trim() !== stateInput.dataset.original) payload.state = stateInput.value.trim() || null;
    payload.development = data.get('development') === '' ? null : Number(data.get('development'));
    for (const key of ['capital', 'city']) {
      const input = form.elements[key];
      if (input.checked !== (input.dataset.original === 'true')) payload[key] = input.checked;
    }
    const button = form.querySelector('button');
    button.disabled = true;
    try {
      const result = await api(`admin/provinces/${p.id}`, {method: 'PATCH', body: JSON.stringify(payload)});
      window.dispatchEvent(new CustomEvent('province:updated', {detail: result}));
    } catch (error) {
      button.disabled = false;
      status(error.message, 4000);
    }
  };
  const assimilationForm = document.createElement('form');
  assimilationForm.className = 'province-editor province-assimilation-editor';
  assimilationForm.innerHTML =
    `<h4>Ассимиляция</h4><p class="hint">Сроки задаются отдельно для расы и религии. 0 — ` +
    `автоматически по статусу группы; ручное значение — от 1 до 300 ходов.</p><div ` +
    `class="editor-grid"><label class="field"><span>Осталось ходов: раса</span><input ` +
    `name="race_turns" type="number" min="0" max="300" step="1" value="` +
    `${Number(p.race_assimilation_turns || 0)}` +
    `"></label><label class="field"><span>Осталось ходов: религия</span><input ` +
    `name="religion_turns" type="number" min="0" max="300" step="1" value="` +
    `${Number(p.religion_assimilation_turns || 0)}` +
    `"></label></div><button class="primary" type="submit">Сохранить сроки</button>`;
  host.append(assimilationForm);
  assimilationForm.onsubmit = async event => {
    event.preventDefault();
    const data = new FormData(assimilationForm),
      button = assimilationForm.querySelector('button');
    button.disabled = true;
    try {
      await api(`admin/provinces/${p.id}/assimilation`, {
        method: 'PATCH',
        body: JSON.stringify({
          race_turns: Number(data.get('race_turns')),
          religion_turns: Number(data.get('religion_turns')),
        }),
      });
      window.dispatchEvent(new Event('map:refresh'));
      status('Сроки ассимиляции сохранены', 3000);
    } catch (error) {
      button.disabled = false;
      status(error.message, 4000);
    }
  };
}

export function renderNameEditor(p, host) {
  const form = document.createElement('form');
  form.className = 'province-editor';
  form.innerHTML =
    `<label class="field"><span>Название провинции</span><input name="name" ` +
    `maxlength="120" value="` +
    `${html(p.name)}` +
    `" required></label><button type="submit">Сохранить название</button>`;
  host.append(form);
  form.onsubmit = async event => {
    event.preventDefault();
    try {
      const result = await api(`provinces/${p.id}/name`, {
        method: 'PATCH',
        body: JSON.stringify({name: new FormData(form).get('name')}),
      });
      window.dispatchEvent(new CustomEvent('province:renamed', {detail: result}));
    } catch (error) {
      status(error.message, 4000);
    }
  };
}

export function pickProvinceId(x, y) {
  if (!viewerState.ready) return;
  uniforms();
  gl.bindFramebuffer(gl.FRAMEBUFFER, viewerState.pickFramebuffer);
  gl.viewport(0, 0, 1, 1);
  gl.uniform1i(viewerState.loc.Pick, 1);
  gl.uniform2f(viewerState.loc.PickPoint, (x - view.x) / view.scale, (y - view.y) / view.scale);
  gl.drawArrays(gl.TRIANGLES, 0, 3);
  const pixel = new Uint8Array(4);
  gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
  const id = (pixel[0] << 16) | (pixel[1] << 8) | pixel[2];
  return id;
}

export function clearSelection() {
  viewerState.selected = 0;
  $('selection').hidden = true;
  window.dispatchEvent(new CustomEvent('map:selection-changed', {detail: null}));
  window.dispatchEvent(new CustomEvent('map:garrison-info', {detail: null}));
  schedule();
}

export function pick(x, y) {
  const id = pickProvinceId(x, y);
  // Clicking the province that is already selected clears the selection.
  if (!id || Number(id) === Number(viewerState.selected)) clearSelection();
  else select(id);
  schedule();
}

export function pickMarker(x, y) {
  let nearest = null,
    nearestDistance = Infinity;
  for (const marker of viewerState.mapMarkers) {
    if (!viewerState.activeSettings.markers?.[marker.type] || !Number.isFinite(marker.x) || !Number.isFinite(marker.y))
      continue;
    const size = (MARKER_HEIGHT[marker.type] || 10) * view.scale,
      image = markerIcons[marker.type];
    const ratio = image?.naturalWidth && image?.naturalHeight ? image.naturalWidth / image.naturalHeight : 1;
    const dx = x - (marker.x * view.scale + view.x),
      dy = y - (marker.y * view.scale + view.y);
    if (Math.abs(dx) <= Math.max(7, (size * ratio) / 2) && Math.abs(dy) <= Math.max(7, size / 2)) {
      const distance = dx * dx + dy * dy;
      if (distance < nearestDistance) {
        nearest = marker;
        nearestDistance = distance;
      }
    }
  }
  return nearest;
}

export function previewMarkerPosition(x, y) {
  if (!viewerState.markerMoveDraft) return;
  viewerState.markerMoveDraft.x = x;
  viewerState.markerMoveDraft.y = y;
  viewerState.mapMarkers = viewerState.mapMarkers.map(marker =>
    Number(marker.id) === viewerState.markerMoveDraft.id ? {...marker, x, y} : marker,
  );
  window.dispatchEvent(
    new CustomEvent('map:marker-move-preview', {detail: {id: viewerState.markerMoveDraft.id, x, y}}),
  );
  schedule();
}

export function snapshotGesture() {
  const points = [...pointers.values()];
  if (!points.length) {
    viewerState.gesture = null;
    return;
  }
  const center =
    points.length > 1 ? {x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2} : points[0];
  viewerState.gesture = {
    center,
    x: view.x,
    y: view.y,
    scale: view.scale,
    distance: points.length > 1 ? Math.hypot(points[0].x - points[1].x, points[0].y - points[1].y) : 0,
  };
}

export function endPointer(e) {
  if (viewerState.markerDragPointer === e.pointerId) {
    viewerState.markerDragPointer = null;
    canvas.classList.remove('dragging-marker');
    return;
  }
  if (!pointers.has(e.pointerId)) return;
  const click = !viewerState.moved && pointers.size === 1 && e.type === 'pointerup';
  pointers.delete(e.pointerId);
  if (!pointers.size) canvas.classList.remove('dragging');
  snapshotGesture();
  if (click) mapClick(e.clientX, e.clientY);
}
