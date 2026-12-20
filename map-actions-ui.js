// Действия карточки провинции: колонизация, завоевание и строительство порта.
import {
  $,
  showStatus,
  escape,
  clearSelectionInlines,
  emit,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';
import {loadColonizationMilitary, addFortBuildButton} from './army-ui.js?v=population-losses-modular-20261220';
import {syncLegendWithSelection} from './map-ui.js?v=population-losses-modular-20261220';
import {colonizationApi, conquestApi, militaryApi} from './supabase-api.js?v=population-losses-modular-20261220';

window.addEventListener('map:selection-changed', e => {
  ui.selectedProvince = e.detail || null;
  ui.selectionActionRevision++;
  $('raid-inline')?.remove();
  $('conquest-inline')?.remove();
  if (ui.colonizationDraft && Number(ui.colonizationDraft.provinceId) !== Number(ui.selectedProvince?.id)) {
    ui.colonizationDraft = null;
    $('selection')?.classList.remove('colonization-open');
    $('colonization-inline')?.remove();
  }
  if ($('selection') && !$('selection').querySelector('.colonization-inline'))
    $('selection').classList.remove('colonization-open');
  syncLegendWithSelection();
});

window.addEventListener('map:selection-changed', e => {
  void renderSelectedPortAction(e.detail, ui.selectionActionRevision);
});

window.addEventListener('map:selection-changed', e => {
  void renderSelectedColonization(e.detail, ui.selectionActionRevision);
});

export async function renderSelectedColonization(province, revision) {
  if (province?.kind !== 'land' || !ui.user) return;
  const existing = ui.activeColonies.find(item => Number(item.province_id) === Number(province.id));
  if (existing) {
    const details = $('selection-details');
    if (details && !$('selection').hidden) {
      const field = document.createElement('div');
      field.className = 'province-field';
      field.textContent = `Колония государства «${existing.state_name}»`;
      details.append(field);
    }
    return;
  }
  const stateId = Number(ui.user.role === 'admin' ? ui.lastAdminStateId : ui.user.state_ids?.[0]);
  if (!stateId || province.layers?.states?.id != null) return;
  const details = $('selection-details');
  if (!details || $('selection').hidden) return;
  const neighbors = (ui.provinceAdjacency?.[province.id] || []).map(Number);
  const adjacent = neighbors.some(id =>
    ui.allProvinces.some(p => Number(p.id) === id && p.kind === 'land' && Number(p.layers?.states?.id) === stateId),
  );
  const coastal = neighbors.some(id => ui.allProvinces.some(p => Number(p.id) === id && p.kind === 'sea'));
  const hasNeutralMarker = ui.mapMarkers.some(
    marker =>
      Number(marker.province_id) === Number(province.id) && (marker.state_id === null || marker.state_id === undefined),
  );
  if (hasNeutralMarker) {
    const hint = document.createElement('p');
    hint.className = 'hint';
    hint.textContent = 'Провинцию с нейтральным маркером нельзя колонизировать или завоевать.';
    details.append(hint);
    return;
  }
  {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'selection-open-data';
    button.dataset.conquer = '';
    button.textContent = 'Завоевать';
    button.onclick = async () => {
      button.disabled = true;
      try {
        await openConquestDialog(province, stateId);
      } catch (error) {
        showStatus(error.message, 4000);
      } finally {
        button.disabled = false;
      }
    };
    details.prepend(button);
  }
  const loadMilitary = () => loadColonizationMilitary(stateId);
  if (adjacent) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'selection-open-data';
    button.dataset.colonizeLand = '';
    button.textContent = 'Колонизировать';
    button.onclick = async () => {
      button.disabled = true;
      try {
        await openColonizationDialog(province, stateId, await loadMilitary(), false);
      } catch (error) {
        showStatus(error.message, 4000);
      } finally {
        button.disabled = false;
      }
    };
    details.prepend(button);
  }
  if (!coastal) return;
  try {
    const military = await loadMilitary();
    if (
      revision !== ui.selectionActionRevision ||
      Number(ui.selectedProvince?.id) !== Number(province.id) ||
      !$('selection') ||
      $('selection').hidden
    )
      return;
    const fleets = (military.formations || []).filter(
      f =>
        f.domain === 'naval' &&
        f.active &&
        f.leader_id &&
        (f.units || []).reduce((sum, u) => sum + Number(u.capacity || 0) * Number(u.quantity || 0), 0) >= 50 &&
        !(f.units || []).some(u => Number(u.capacity) > 0 && Number(u.quantity) > 0 && u.locked),
    );
    if (!fleets.length) {
      const hint = document.createElement('p');
      hint.className = 'hint';
      hint.textContent =
        'Для морской колонизации нужна активная свободная флотилия с адмиралом и вместимостью не менее 50 человек.';
      details.append(hint);
      return;
    }
    {
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'selection-open-data';
      button.dataset.colonizeSea = '';
      button.textContent = 'Морская колонизация';
      button.onclick = () => void openColonizationDialog(province, stateId, military, true);
      details.insertBefore(
        button,
        details.querySelector('[data-colonize-land]') ||
          details.querySelector('[data-build-fort]') ||
          details.firstChild,
      );
      if (
        !adjacent &&
        !ui.mapMarkers.some(marker => Number(marker.province_id) === Number(province.id) && marker.type === 'fortress')
      )
        addFortBuildButton(province, stateId, details, false);
    }
  } catch (error) {
    showStatus(error.message, 4000);
  }
}

export async function openColonizationDialog(province, stateId, military, sea) {
  if (
    ui.colonizationDraft &&
    Number(ui.colonizationDraft.provinceId) === Number(province.id) &&
    ui.colonizationDraft.sea === sea
  ) {
    ui.colonizationDraft = null;
    $('selection').classList.remove('colonization-open');
    $('colonization-inline')?.remove();
    window.dispatchEvent(new CustomEvent('colonization:route-pick', {detail: {active: false}}));
    return;
  }
  let base;
  try {
    const modifiers = await colonizationApi('modifiers', stateId, {province_id: province.id, sea});
    base = Math.floor(Number(modifiers?.gold_base));
    if (!Number.isFinite(base) || base <= 0) throw new Error('Сервер не вернул минимальную ставку колонизации');
  } catch (error) {
    showStatus(error.message, 5000);
    return;
  }
  ui.colonizationDraft = {
    provinceId: Number(province.id),
    provinceName: province.name,
    stateId,
    sea,
    fleetId: null,
    route: [],
    military,
  };
  const fleetOptions = (military.formations || [])
    .filter(f => f.domain === 'naval' && f.active && f.leader_id)
    .map(
      f =>
        `<option value="` +
        `${Number(f.id)}` +
        `">` +
        `${escape(f.name)}` +
        ` · ` +
        `${escape((military.leaders || []).find(l => Number(l.id) === Number(f.leader_id))?.name || 'Адмирал')}` +
        ` · вместимость ` +
        `${(f.units || [])
          .reduce((sum, u) => sum + Number(u.capacity || 0) * Number(u.quantity || 0), 0)
          .toLocaleString('ru-RU')}` +
        `</option>`,
    )
    .join('');
  const selection = clearSelectionInlines();
  selection.classList.add('colonization-open');
  const inline = document.createElement('aside');
  inline.id = 'colonization-inline';
  inline.className = 'colonization-inline';
  inline.innerHTML =
    `<div class="colonization-inline-heading"><strong>` +
    `${sea ? 'Морская колонизация' : 'Колонизация'}` +
    `</strong><button type="button" class="colonization-inline-close" aria-` +
    `label="Закрыть">×</button></div><form id="colonization-form" class="stack"><p>Цель: ` +
    `<strong>` +
    `${escape(province.name)}` +
    `</strong>. <span data-colony-min>Минимум ` +
    `${base.toLocaleString('ru-RU')}` +
    ` G и 50 рекрутов</span>. Дополнительные 1 000 G и 100 рекрутов дают по +5 к броску, ` +
    `максимум +15 за каждый источник.</p>` +
    `${
      sea
        ? `<label class="field"><span>Флотилия с адмиралом</span><select name="fleet_id" ` +
          `required>` +
          `${fleetOptions}` +
          `</select></label><p class="hint" data-colony-route>Маршрут пока не выбран. Нажмите ` +
          `«Выбрать маршрут», затем кликайте морские провинции от собственного берега к цели.</` +
          `p><button type="button" data-colony-route-start>Выбрать маршрут</button>`
        : ''
    }` +
    `<label class="field"><span>Золото</span><input name="gold" type="number" min="` +
    `${base}` +
    `" step="1" value="` +
    `${base}` +
    `" required></label><label class="field"><span>Рекруты</span><input name="recruits" ` +
    `type="number" min="50" max="` +
    `${Math.max(50, Number(military.recruits || 0))}` +
    `" step="1" value="50" required></label><p class="hint" data-colony-preview></p><p ` +
    `class="hint">Базовый срок миссии — 4 хода с учётом текущего; модификаторы могут его ` +
    `изменить — фактический срок показан в расчёте ниже и в списке колоний. Базовое ` +
    `содержание — 1 000 G за последующий ход; итоговая сумма зависит от коррупции и ` +
    `преступности. Если в казне не хватает средств, миссия срывается, провинция снова ` +
    `становится нейтральной.</p><button type="submit" class="primary">Отправить миссию</` +
    `button></form>`;
  selection.append(inline);
  const modifiersLabel = document.createElement('p');
  modifiersLabel.className = 'hint';
  modifiersLabel.setAttribute('aria-live', 'polite');
  inline.querySelector('[data-colony-preview]').before(modifiersLabel);
  inline.querySelector('.colonization-inline-close').onclick = () => {
    ui.colonizationDraft = null;
    selection.classList.remove('colonization-open');
    inline.remove();
    window.dispatchEvent(new CustomEvent('colonization:route-pick', {detail: {active: false}}));
  };
  const form = inline.querySelector('#colonization-form');
  const goldInput = form.elements.gold;
  let goldBase = base,
    goldTouched = false;
  // Минимальную ставку считает сервер: модификаторы вроде «Металлы» (+20%) меняют базу.
  const applyGoldBase = value => {
    const next = Math.floor(Number(value));
    if (!Number.isFinite(next) || next <= 0 || next === goldBase) return;
    goldBase = next;
    goldInput.min = String(next);
    const hint = inline.querySelector('[data-colony-min]');
    if (hint) hint.textContent = `Минимум ${next.toLocaleString('ru-RU')} G и 50 рекрутов`;
    if (!goldTouched || Number(goldInput.value) < next) goldInput.value = String(next);
  };
  goldInput.addEventListener('input', () => {
    goldTouched = true;
  });
  let previewTimer,
    previewRevision = 0;
  const preview = () => {
    clearTimeout(previewTimer);
    const revision = ++previewRevision,
      draft = ui.colonizationDraft,
      label = form.querySelector('[data-colony-preview]');
    if (!draft || draft.provinceId !== Number(province.id) || !form.isConnected) return;
    let fullPreviewReady = false;
    const values = {
      province_id: province.id,
      sea,
      gold: Number(goldInput.value),
      recruits: Number(form.elements.recruits.value),
    };
    const runPreview = () => {
      if (
        sea &&
        !(
          draft.route.length &&
          (ui.provinceAdjacency[draft.route.at(-1)] || []).some(id => Number(id) === Number(province.id))
        )
      ) {
        label.textContent = 'Завершите морской маршрут у цели, чтобы получить расчёт.';
        return;
      }
      label.textContent = 'Проверяю условия миссии…';
      previewTimer = setTimeout(async () => {
        try {
          const result = await colonizationApi('preview', stateId, {
            province_id: province.id,
            sea,
            gold: Number(goldInput.value),
            recruits: Number(form.elements.recruits.value),
            fleet_id: Number(form.elements.fleet_id?.value) || null,
            route: [...draft.route],
          });
          if (revision !== previewRevision || ui.colonizationDraft !== draft || !form.isConnected) return;
          fullPreviewReady = true;
          const modifiers = result.modifiers || [];
          modifiersLabel.textContent =
            `Модификаторы куба: ` +
            `${
              modifiers.length
                ? modifiers
                    .map(
                      item =>
                        `${item.source}` + `: ` + `${Number(item.value) > 0 ? '+' : ''}` + `${Number(item.value)}`,
                    )
                    .join(' · ')
                : 'нет'
            }` +
            `.`;
          label.textContent =
            `Стоимость: ` +
            `${Number(result.gold_cost ?? result.gold).toLocaleString('ru-RU')}` +
            ` G · рекруты: ` +
            `${Number(result.recruits).toLocaleString('ru-RU')}` +
            `${Number(result.duration) ? ` · срок: ` + `${Number(result.duration)}` + ` ход.` : ''}` +
            `.`;
        } catch (error) {
          if (revision === previewRevision && ui.colonizationDraft === draft && form.isConnected)
            label.textContent = error.message;
        }
      }, 250);
    };
    // Сначала берём у сервера минимальную ставку, затем считаем полный предпросмотр.
    void colonizationApi('modifiers', stateId, values)
      .then(result => {
        if (fullPreviewReady || revision !== previewRevision || ui.colonizationDraft !== draft || !form.isConnected)
          return;
        result = result || {};
        applyGoldBase(result.gold_base);
        const items = result.modifiers || [];
        modifiersLabel.textContent =
          `Модификаторы куба: ` +
          `${
            items.length
              ? items
                  .map(
                    item => `${item.source}` + `: ` + `${Number(item.value) > 0 ? '+' : ''}` + `${Number(item.value)}`,
                  )
                  .join(' · ')
              : 'нет'
          }` +
          `${sea ? ' · штраф маршрута определяется после выбора маршрута' : ''}` +
          `.`;
        runPreview();
      })
      .catch(error => {
        if (fullPreviewReady || revision !== previewRevision || ui.colonizationDraft !== draft || !form.isConnected)
          return;
        modifiersLabel.textContent = error.message;
        runPreview();
      });
  };
  ui.colonizationDraft.refreshPreview = preview;
  form.elements.fleet_id?.addEventListener('change', () => {
    ui.colonizationDraft.fleetId = Number(form.elements.fleet_id.value);
    preview();
  });
  form.elements.gold.addEventListener('input', preview);
  form.elements.recruits.addEventListener('input', preview);
  preview();
  const start = form.querySelector('[data-colony-route-start]');
  start?.addEventListener('click', () => {
    ui.colonizationDraft.route = [];
    preview();
    window.dispatchEvent(new CustomEvent('colonization:route-pick', {detail: {active: true, clear: true}}));
    showStatus('Выберите морской маршрут: начинайте у своей суши и завершите у цели.', 0);
  });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const data = new FormData(form);
    if (sea && !ui.colonizationDraft.route.length) {
      showStatus('Сначала выберите маршрут на карте.', 4000);
      return;
    }
    if (sea && !ui.colonizationDraft.fleetId) ui.colonizationDraft.fleetId = Number(data.get('fleet_id'));
    const button = form.querySelector('[type="submit"]');
    button.disabled = true;
    try {
      const result = await colonizationApi('attempt', stateId, {
        province_id: province.id,
        sea,
        gold: Number(data.get('gold')),
        recruits: Number(data.get('recruits')),
        fleet_id: ui.colonizationDraft.fleetId,
        route: ui.colonizationDraft.route,
      });
      selection.classList.remove('colonization-open');
      inline.remove();
      ui.colonizationDraft = null;
      showStatus(
        result.success
          ? `Успех! Итог ${result.result}. Началась колонизация. Срок указан в списке миссий.`
          : `Провал. Итог ` +
              `${result.result}` +
              `; потери рекрутов: ` +
              `${Number(result.recruits_lost).toLocaleString('ru-RU')}` +
              `${result.catastrophic ? '. Флотилия потеряна.' : ''}`,
        6500,
      );
      window.dispatchEvent(new Event('state:resources-changed'));
      window.dispatchEvent(new Event('map:refresh'));
    } catch (error) {
      button.disabled = false;
      showStatus(error.message, 5000);
    }
  });
}

export async function openConquestDialog(province, stateId) {
  clearSelectionInlines();
  const snapshot = await conquestApi('snapshot', stateId);
  const armies = (snapshot.armies || []).filter(
    a => Number(a.province_id) === Number(province.id) && Number(a.soldiers) >= 300,
  );
  if (!armies.length) {
    showStatus('В провинции нет армии сильнее 300 солдат. Ополчение в завоевании не участвует.', 5000);
    return;
  }
  if (Number(snapshot.attempts_left) <= 0) {
    showStatus('На этот ход попытки завоевания исчерпаны (2 из 2).', 4500);
    return;
  }
  const selection = $('selection');
  selection.classList.add('colonization-open');
  const inline = document.createElement('aside');
  inline.id = 'conquest-inline';
  inline.className = 'colonization-inline';
  inline.innerHTML =
    `<div class="colonization-inline-heading"><strong>Завоевание</strong><button ` +
    `type="button" class="colonization-inline-close" aria-label="Закрыть">×</button></` +
    `div><form id="conquest-form" class="stack"><p>Цель: <strong>` +
    `${escape(province.name)}` +
    `</strong>. Провинция станет вашей сразу после успеха; развитие упадёт вдвое, ` +
    `население — до 10% + 500 переселенцев.</p><label class="field"><span>Армия</span>` +
    `<select name="formation_id" required>` +
    `${armies
      .map(
        a =>
          `<option value="` +
          `${Number(a.id)}` +
          `">` +
          `${escape(a.name)}` +
          ` · ` +
          `${Number(a.soldiers).toLocaleString('ru-RU')}` +
          ` солдат</option>`,
      )
      .join('')}` +
    `</select></label><p class="hint" data-conquest-preview></p><p class="hint">Попыток ` +
    `завоевания осталось: ` +
    `${Number(snapshot.attempts_left)}` +
    ` из 2. Ополчение не участвует; потери всегда применяются к выбранной армии.</p>` +
    `<button type="submit" class="primary">Завоевать</button></form>`;
  selection.append(inline);
  const form = inline.querySelector('#conquest-form');
  const label = form.querySelector('[data-conquest-preview]');
  const close = () => {
    inline.remove();
    selection.classList.remove('colonization-open');
  };
  inline.querySelector('.colonization-inline-close').onclick = close;
  const preview = async () => {
    const id = Number(form.elements.formation_id.value);
    label.textContent = 'Проверяю условия…';
    try {
      const result = await conquestApi('preview', stateId, {province_id: Number(province.id), formation_id: id});
      if (!form.isConnected) return;
      const mods =
        (result.modifiers || [])
          .map(m => `${m.source}: ${Number(m.value) > 0 ? '+' : ''}${Number(m.value)}`)
          .join(' · ') || 'нет';
      label.textContent =
        `Развитие ` +
        `${Number(result.development)}` +
        ` · население ` +
        `${Number(result.population).toLocaleString('ru-RU')}` +
        ` · модификаторы: ` +
        `${mods}` +
        ` (итого ` +
        `${Number(result.modifiers_total) > 0 ? '+' : ''}` +
        `${Number(result.modifiers_total)}` +
        `).`;
    } catch (error) {
      if (form.isConnected) label.textContent = error.message;
    }
  };
  form.elements.formation_id.addEventListener('change', () => void preview());
  void preview();
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const button = form.querySelector('[type="submit"]');
    button.disabled = true;
    try {
      const result = await conquestApi('attempt', stateId, {
        province_id: Number(province.id),
        formation_id: Number(form.elements.formation_id.value),
      });
      close();
      showStatus(
        result.success
          ? `Провинция завоёвана! Бросок ` +
              `${Number(result.roll)}` +
              `, итог ` +
              `${Number(result.result)}` +
              `. Потери: ` +
              `${Number(result.loss_percent)}` +
              `% армии.`
          : `Завоевание не удалось. Бросок ` +
              `${Number(result.roll)}` +
              `, итог ` +
              `${Number(result.result)}` +
              `. Потери: ` +
              `${Number(result.loss_percent)}` +
              `% армии.`,
        7000,
      );
      window.dispatchEvent(new Event('state:resources-changed'));
      window.dispatchEvent(new Event('map:refresh'));
    } catch (error) {
      button.disabled = false;
      showStatus(error.message, 5000);
    }
  });
}

window.addEventListener('colonization:route-province-picked', event => {
  if (!ui.colonizationDraft?.sea) return;
  const p = event.detail,
    id = Number(p?.id),
    route = ui.colonizationDraft.route,
    last = route.at(-1);
  if (!p || p.kind !== 'sea') {
    showStatus('Морской маршрут должен проходить по морским провинциям.', 3000);
    return;
  }
  if (route.includes(id)) {
    showStatus('Провинция уже есть в маршруте.', 2500);
    return;
  }
  if (!last) {
    const fromOwnLand = (ui.provinceAdjacency[id] || []).some(n =>
      ui.allProvinces.some(
        land =>
          Number(land.id) === Number(n) &&
          land.kind === 'land' &&
          Number(land.layers?.states?.id) === ui.colonizationDraft.stateId,
      ),
    );
    if (!fromOwnLand) {
      showStatus('Начните маршрут с моря, соседнего с вашей сушей.', 3500);
      return;
    }
  } else if (!(ui.provinceAdjacency[last] || []).some(n => Number(n) === id)) {
    showStatus('Следующая морская провинция должна быть соседней.', 3000);
    return;
  }
  if (route.length >= 40) {
    showStatus('Морской маршрут ограничен 40 провинциями.', 3000);
    return;
  }
  route.push(id);
  window.dispatchEvent(new CustomEvent('colonization:route-progress', {detail: {ids: [...route]}}));
  const reachesTarget = (ui.provinceAdjacency[id] || []).some(n => Number(n) === ui.colonizationDraft.provinceId);
  const label = $('colonization-inline')?.querySelector('[data-colony-route]');
  if (label) label.textContent = `Маршрут: ${route.length} мор. пров.${reachesTarget ? ' · цель достигнута' : ''}`;
  ui.colonizationDraft.refreshPreview?.();
  if (reachesTarget) {
    window.dispatchEvent(new CustomEvent('colonization:route-pick', {detail: {active: false}}));
    showStatus('Маршрут завершён у цели.', 2500);
  } else showStatus(`Морская провинция добавлена (${route.length}). Выберите следующую соседнюю.`, 0);
});

window.addEventListener('colonization:route-cancelled', () => {
  if (ui.colonizationDraft) showStatus('Выбор маршрута отменён.', 2500);
});

export async function renderSelectedPortAction(province, revision) {
  if (province?.kind !== 'sea' || !ui.user) return;
  const stateId = Number(ui.user.role === 'admin' ? ui.lastAdminStateId : ui.user.state_ids?.[0]);
  if (!stateId) return;
  const hasPort = ui.mapMarkers.some(
    marker =>
      Number(marker.province_id) === Number(province.id) &&
      marker.type === 'port' &&
      Number(marker.state_id) === Number(stateId),
  );
  const neighbors = ui.provinceAdjacency?.[province.id] || [];
  const hasControlledShore = neighbors.some(id => {
    const shore = ui.allProvinces.find(item => Number(item.id) === Number(id));
    return shore?.kind === 'land' && Number(shore.layers?.states?.id) === stateId;
  });
  if (hasPort || !hasControlledShore) return;
  try {
    const snapshot = await militaryApi('snapshot', stateId);
    if (
      revision !== ui.selectionActionRevision ||
      Number(ui.selectedProvince?.id) !== Number(province.id) ||
      Number(snapshot.crown) < Number(snapshot.port_build_cost)
    )
      return;
    const details = $('selection-details');
    if (!details || $('selection').hidden) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'selection-open-data';
    button.textContent = `Выбрать место для порта · ${Number(snapshot.port_build_cost).toLocaleString('ru-RU')} G`;
    button.onclick = () => {
      button.disabled = true;
      cancel.hidden = false;
      ui.activePortPlacementUI = {button, cancel};
      emit('map:place-port', {province_id: Number(province.id), state_id: stateId});
      showStatus('Укажите точку порта на карте. Нажмите Esc для отмены.', 0);
    };
    const cancel = document.createElement('button');
    cancel.type = 'button';
    cancel.className = 'selection-open-data';
    cancel.textContent = 'Отмена';
    cancel.hidden = true;
    details.append(button, cancel);
    cancel.onclick = () => {
      emit('map:place-port', null);
      button.disabled = false;
      cancel.hidden = true;
      ui.activePortPlacementUI = null;
    };
  } catch (error) {
    showStatus(error.message, 4000);
  }
}

window.addEventListener('map:port-placement-cancelled', () => {
  if (!ui.activePortPlacementUI) return;
  ui.activePortPlacementUI.button.disabled = false;
  ui.activePortPlacementUI.cancel.hidden = true;
  ui.activePortPlacementUI = null;
});

window.addEventListener('map:port-location-selected', async event => {
  const {province_id, x, y, state_id} = event.detail || {};
  const placementUI = ui.activePortPlacementUI;
  ui.activePortPlacementUI = null;
  if (placementUI) placementUI.cancel.hidden = true;
  try {
    const snapshot = await militaryApi('snapshot', Number(state_id));
    const cost = Number(snapshot.port_build_cost || 0),
      crown = Number(snapshot.crown || 0);
    if (!(cost > 0)) throw new Error('Сервер не вернул стоимость порта');
    if (crown < cost) {
      showStatus(`Для порта нужно ${cost.toLocaleString('ru-RU')} G, в казне ${crown.toLocaleString('ru-RU')} G`, 5000);
      if (placementUI) placementUI.button.disabled = false;
      return;
    }
    if (
      !confirm(
        `Построить порт за ` +
          `${cost.toLocaleString('ru-RU')}` +
          ` G? Остаток казны: ` +
          `${(crown - cost).toLocaleString('ru-RU')}` +
          ` G`,
      )
    ) {
      if (placementUI) placementUI.button.disabled = false;
      return;
    }
    await militaryApi('build_port', Number(state_id), {province_id: Number(province_id), x: Number(x), y: Number(y)});
    showStatus('Строительство порта началось · 1 ход', 3000);
    window.dispatchEvent(new Event('state:resources-changed'));
    emit('map:refresh');
  } catch (error) {
    if (placementUI) placementUI.button.disabled = false;
    showStatus(error.message, 5000);
  }
});
