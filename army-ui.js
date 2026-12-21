// Военный раздел: содержание армии, гарнизоны и крепости, набеги, осады,
// формирования на карте и карточки военных объектов/маркеров.
import {garrisonApi, militaryApi, neutralForcesApi} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {
  $,
  api,
  clearSelectionInlines,
  emit,
  escape,
  group,
  showStatus,
  ui,
  uiActions,
} from './ui-core.js?v=battle-icon-expiry-20261221';

export function armyBudgetMarkup() {
  const states = ui.categories.filter(c => c.layer === 'states');
  const report = ui.armyReport?.states?.length
    ? `<div class="army-report"><strong>Отчёт за ` +
      `${ui.armyReport.year}` +
      ` год, ход ` +
      `${ui.armyReport.turn}` +
      `</strong>` +
      `${ui.armyReport.states
        .map(
          s =>
            `<div class="army-report-row"><b>` +
            `${escape(s.name)}` +
            `</b><span>Содержание ` +
            `${Number(s.army_upkeep || 0).toLocaleString('ru-RU')}` +
            ` G · оплачено ` +
            `${Number(s.army_upkeep_paid || 0).toLocaleString('ru-RU')}` +
            ` G · долг +` +
            `${Number(s.army_upkeep_arrears || 0).toLocaleString('ru-RU')}` +
            ` G · погашено ` +
            `${Number(s.debt_repaid || 0).toLocaleString('ru-RU')}` +
            ` G · долг всего ` +
            `${Number(s.treasury_debt || 0).toLocaleString('ru-RU')}` +
            ` G` +
            `${
              s.food_coverage_pct == null
                ? ''
                : ` · продовольственная обеспеченность ` +
                  `${Number(s.food_coverage_pct).toLocaleString('ru-RU')}` +
                  `% (` +
                  `${Number(s.food_deficit_units || 0).toLocaleString('ru-RU')}` +
                  ` / ` +
                  `${Number(s.food_required_units || 0).toLocaleString('ru-RU')}` +
                  ` ед. дефицита / потребления)`
            }` +
            `</span></div>`,
        )
        .join('')}` +
      `<p class="hint">Обеспеченность считается после договоров и рыночного распределения. ` +
      `Преступность меняется после расчёта пищи с поправкой стабильности и влияет на ` +
      `производство следующего хода. Население автоматически не меняется.</p></div>`
    : '';
  return group(
    'Содержание армии',
    `<label class="field"><span>Государство</span><select id="army-state">` +
      `${states
        .map(
          s =>
            `<option value="` +
            `${s.id}` +
            `" ` +
            `${Number(ui.armyBudget.state_id) === Number(s.id) ? 'selected' : ''}` +
            `>` +
            `${escape(s.name)}` +
            `</option>`,
        )
        .join('')}` +
      `</select></label><div class="tool-result">Казна: ` +
      `${Number(ui.armyBudget.treasury || 0).toLocaleString('ru-RU')}` +
      ` G</div><p class="hint">Расход за ход считается как количество × содержание одного ` +
      `юнита. Если средств недостаточно, казна становится отрицательной; до восстановления ` +
      `до 0 G государство теряет 2 ОП за ход. Ставка типа части общая для всех государств.` +
      `</p><div class="army-unit-labels"><span>Название</span><span>Количество</span><span>` +
      `G / юнит за ход</span><span></span></div><div class="army-unit-list">` +
      `${ui.armyBudget.units
        .map(
          (unit, index) =>
            `<div class="army-unit-row"><input data-army-name="` +
            `${index}` +
            `" value="` +
            `${escape(unit.name)}` +
            `" maxlength="80" placeholder="Тип части" aria-label="Тип части"><input data-army-` +
            `quantity="` +
            `${index}` +
            `" type="number" min="0" max="1000000" step="1" value="` +
            `${Number(unit.quantity) || 0}` +
            `" aria-label="Количество"><input data-army-upkeep="` +
            `${index}` +
            `" type="number" min="0" max="1000000" step="0.01" value="` +
            `${Number(unit.upkeep_per_unit) || 0}` +
            `" aria-label="Содержание на единицу, G"><button type="button" data-army-remove="` +
            `${index}` +
            `" aria-label="Удалить тип части">×</button></div>`,
        )
        .join('')}` +
      `</div><button type="button" id="army-add">Добавить тип части</button><button ` +
      `type="button" id="army-save" ` +
      `${ui.armyBudgetLoading ? 'disabled' : ''}` +
      `>` +
      `${ui.armyBudgetDirty ? 'Сохранить состав и ставки' : 'Сохранить'}` +
      `</button><button type="button" id="army-report-load">Загрузить последний отчёт хода` +
      `</button>` +
      `${report}` +
      `<p class="hint">Расчётная стоимость: ` +
      `${Number(ui.armyBudget.forecast_upkeep || 0).toLocaleString('ru-RU')}` +
      ` G за ход.</p>`,
  );
}

export function loadColonizationMilitary(stateId) {
  const cached = ui.colonizationMilitaryCache.get(stateId);
  if (cached && Date.now() - cached.time < 30000) return cached.promise;
  const promise = militaryApi('snapshot', stateId).catch(error => {
    ui.colonizationMilitaryCache.delete(stateId);
    throw error;
  });
  ui.colonizationMilitaryCache.set(stateId, {time: Date.now(), promise});
  return promise;
}

window.addEventListener('state:resources-changed', () => ui.colonizationMilitaryCache.clear());

window.addEventListener('map:military-data', event => {
  ui.visibleGarrisonsByProvince = new Map(
    (event.detail?.garrisons || []).map(item => [Number(item.province_id), item]),
  );
  ui.visibleFormations = event.detail?.formations || [];
  ui.visibleBattles = event.detail?.battles || [];
});

window.addEventListener('ui:military-map-action', event => {
  const {eventName, formation} = event.detail || {};
  if (!eventName || !formation) return;
  uiActions.showMap();
  emit(eventName, formation);
});

window.addEventListener('map:garrison-info', event => {
  const details = $('selection-details');
  if (!details) return;
  details.querySelector('.province-garrison-summary')?.remove();
  const item = event.detail;
  if (!item || $('selection')?.hidden) return;
  const section = document.createElement('section');
  section.className = 'province-garrison-summary';
  const title = document.createElement('h3');
  title.textContent = 'Гарнизон';
  section.append(title);
  const fortLabels = ['Нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'],
    wallLabels = ['Нет', 'Городские стены I', 'Городские стены II', 'Городские стены III'];
  const levels = document.createElement('p');
  levels.textContent =
    `Укрепления: ` +
    `${fortLabels[Number(item.fort_level) || 0] || 'Укрепление'}` +
    `${Number(item.wall_level) > 0 ? ` · ` + `${wallLabels[Number(item.wall_level)] || 'Стены'}` : ''}`;
  section.append(levels);
  const units = item.units || [];
  if (units.length) {
    const list = document.createElement('ul');
    for (const unit of units) {
      const row = document.createElement('li');
      row.textContent = `${unit.name} × ${Number(unit.quantity || 0).toLocaleString('ru-RU')}`;
      list.append(row);
    }
    section.append(list);
  } else {
    const empty = document.createElement('p');
    empty.className = 'hint';
    empty.textContent = 'Войск нет.';
    section.append(empty);
  }
  const total = document.createElement('p');
  total.className = 'province-garrison-total';
  total.textContent =
    `Всего: ` +
    `${Number(item.total_quantity || units.reduce((sum, unit) => sum + Number(unit.quantity || 0), 0)).toLocaleString(
      'ru-RU',
    )}`;
  section.append(total);
  details.append(section);
});

window.addEventListener('map:selection-changed', e => {
  void renderSelectedRaid(e.detail, ui.selectionActionRevision);
});

window.addEventListener('map:selection-changed', e => {
  renderSelectedGarrisonAction(e.detail, ui.selectionActionRevision);
});

export const fortLabels = ['Нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'];

export const wallLabels = ['Нет', 'Городские стены I', 'Городские стены II', 'Городские стены III'];

export const fortCapacity = [0, 100, 300, 800, 1300],
  wallCapacity = [0, 500, 1000, 2000];

export function closeFortDialog() {
  document.querySelector('.fort-build-dialog')?.remove();
}

export function openFortDialog(province, stateId, site, kind) {
  closeFortDialog();
  const currentLevel = Number(kind === 'fort' ? site.fort_level : site.wall_level) || 0;
  const labels = kind === 'fort' ? fortLabels : wallLabels,
    capacity = kind === 'fort' ? fortCapacity : wallCapacity;
  const maxLevel = kind === 'fort' ? (site.neutral ? 1 : 4) : 3;
  const choices = Array.from({length: maxLevel - currentLevel}, (_, i) => i + currentLevel + 1);
  if (!choices.length) {
    showStatus('Максимальный уровень уже достигнут', 3000);
    return;
  }
  const dialog = document.createElement('section');
  dialog.className = 'surface fort-build-dialog';
  dialog.setAttribute('role', 'dialog');
  dialog.setAttribute('aria-modal', 'true');
  dialog.setAttribute('aria-label', kind === 'fort' ? 'Построить или улучшить крепость' : 'Улучшить городские стены');
  dialog.innerHTML =
    `<header><h2>` +
    `${kind === 'fort' ? 'Крепость' : 'Городские стены'}` +
    ` · ` +
    `${escape(province.name)}` +
    `</h2><button type="button" data-fort-close aria-label="Закрыть">×</button></header>` +
    `<p>Текущий уровень: ` +
    `${escape(labels[currentLevel])}` +
    `. Выберите уровень: стоимость улучшения учитывает уже построенное укрепление.</p>` +
    `<label class="field"><span>Уровень</span><select data-fort-level>` +
    `${choices
      .map(level => `<option value="` + `${level}` + `">` + `${escape(labels[level])}` + `</option>`)
      .join('')}` +
    `</select></label><p data-fort-details></p><div class="fort-build-actions"><button ` +
    `type="button" class="primary" data-fort-submit>Построить</button><button ` +
    `type="button" data-fort-close>Отмена</button></div>`;
  document.body.append(dialog);
  const select = dialog.querySelector('[data-fort-level]'),
    details = dialog.querySelector('[data-fort-details]');
  let quoteRevision = 0;
  const update = async () => {
    const revision = ++quoteRevision,
      level = Number(select.value),
      turns = (kind === 'fort' ? level === 4 : level === 3) ? 2 : 1;
    details.textContent = 'Рассчитываю стоимость…';
    try {
      const quote = await garrisonApi('quote_build', stateId, Number(province.id), {kind, level});
      if (revision !== quoteRevision) return null;
      details.textContent =
        `Цена: ` +
        `${Number(quote.cost).toLocaleString('ru-RU')}` +
        ` G · Вместимость: +` +
        `${capacity[level].toLocaleString('ru-RU')}` +
        ` · Строительство: ` +
        `${turns}` +
        ` ход.`;
      return {level, cost: Number(quote.cost)};
    } catch (error) {
      if (revision === quoteRevision) details.textContent = error.message;
      return null;
    }
  };
  select.onchange = update;
  void update();
  dialog.querySelectorAll('[data-fort-close]').forEach(button => (button.onclick = closeFortDialog));
  dialog.querySelector('[data-fort-submit]').onclick = async () => {
    const quote = await update();
    if (!quote) return;
    const {level, cost} = quote;
    if (!confirm(`Построить ${labels[level]} в провинции «${province.name}» за ${cost.toLocaleString('ru-RU')} G?`))
      return;
    if (kind === 'fort' && currentLevel === 0) {
      ui.fortPlacementUI = {provinceId: Number(province.id), stateId, level};
      closeFortDialog();
      closeMarkerPopover();
      emit('map:place-fort', {province_id: Number(province.id), state_id: stateId, level});
      showStatus('Укажите точку крепости внутри провинции. Esc — отмена.', 0);
      return;
    }
    const button = dialog.querySelector('[data-fort-submit]');
    button.disabled = true;
    try {
      await garrisonApi('build', stateId, Number(province.id), {kind, level});
      closeFortDialog();
      showStatus('Строительство началось', 3000);
      emit('map:refresh');
      window.dispatchEvent(new Event('state:resources-changed'));
    } catch (error) {
      button.disabled = false;
      showStatus(error.message, 5000);
    }
  };
  select.focus();
}

export function renderSelectedGarrisonAction(province, revision) {
  if (province?.kind !== 'land' || !ui.user) return;
  const stateId = Number(ui.user.role === 'admin' ? ui.lastAdminStateId : ui.user.state_ids?.[0]);
  if (!stateId) return;
  const owned = Number(province.layers?.states?.id) === stateId,
    neutral = province.layers?.states?.id == null;
  const adjacent = (ui.provinceAdjacency?.[province.id] || []).some(id =>
    ui.allProvinces.some(
      p => Number(p.id) === Number(id) && p.kind === 'land' && Number(p.layers?.states?.id) === stateId,
    ),
  );
  if (
    !owned &&
    !(neutral && adjacent && !ui.activeColonies.some(item => Number(item.province_id) === Number(province.id)))
  )
    return;
  if (
    ui.mapMarkers.some(
      marker => Number(marker.province_id) === Number(province.id) && ['fortress', 'capital'].includes(marker.type),
    )
  )
    return;
  const details = $('selection-details');
  if (!details || $('selection')?.hidden || revision !== ui.selectionActionRevision) return;
  addFortBuildButton(province, stateId, details, owned);
}

export function addFortBuildButton(province, stateId, details, owned) {
  if (
    details.querySelector('[data-build-fort]') ||
    ui.mapMarkers.some(
      marker => Number(marker.province_id) === Number(province.id) && ['fortress', 'capital'].includes(marker.type),
    )
  )
    return;
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'selection-open-data';
  button.dataset.buildFort = '';
  button.textContent = 'Построить Крепость';
  button.onclick = async () => {
    button.disabled = true;
    try {
      const info = await garrisonApi('info', null, Number(province.id));
      if (!info || Number(info.fort_level) > 0 || info.building?.some(project => project.kind === 'fort'))
        throw new Error('Крепость уже построена или строится');
      openFortDialog(
        province,
        stateId,
        {fort_level: info.fort_level, wall_level: info.wall_level, neutral: !owned, owned},
        'fort',
      );
    } catch (error) {
      showStatus(error.message, 4000);
    } finally {
      button.disabled = false;
    }
  };
  const colonyButton = details.querySelector('[data-colonize-land]') || details.querySelector('[data-colonize-sea]');
  if (colonyButton) colonyButton.after(button);
  else details.prepend(button);
}

window.addEventListener('map:fort-placement-cancelled', () => {
  ui.fortPlacementUI = null;
});

window.addEventListener('map:fort-location-selected', async event => {
  const placement = ui.fortPlacementUI;
  ui.fortPlacementUI = null;
  if (!placement) return;
  try {
    await garrisonApi('build', placement.stateId, placement.provinceId, {
      kind: 'fort',
      level: placement.level,
      x: Number(event.detail.x),
      y: Number(event.detail.y),
    });
    showStatus('Строительство крепости началось', 3500);
    emit('map:refresh');
    window.dispatchEvent(new Event('state:resources-changed'));
  } catch (error) {
    showStatus(error.message, 5000);
  }
});

export async function renderSelectedRaid(province, revision) {
  if (!ui.user || province?.kind !== 'land') return;
  const stateId = Number(ui.user.role === 'admin' ? ui.lastAdminStateId : ui.user.state_ids?.[0]);
  const details = $('selection-details');
  if (!details || $('selection').hidden) return;
  details.querySelector('[data-raid]')?.remove();
  let armies = [];
  if (stateId) {
    try {
      const military = await loadColonizationMilitary(stateId);
      armies = (military.formations || []).filter(
        f => f.domain === 'land' && f.active && Number(f.province_id) === Number(province.id) && !f.transported_by,
      );
    } catch {}
  }
  if (ui.user.role === 'admin') {
    try {
      const neutral = await neutralForcesApi('snapshot');
      armies = armies.concat(
        (neutral.formations || [])
          .filter(
            f => f.domain === 'land' && f.active && Number(f.province_id) === Number(province.id) && !f.transported_by,
          )
          .map(f => ({...f, neutral: true})),
      );
    } catch {}
  }
  if (
    revision !== ui.selectionActionRevision ||
    Number(ui.selectedProvince?.id) !== Number(province.id) ||
    !$('selection') ||
    $('selection').hidden
  )
    return;
  if (!armies.length) return;
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'selection-open-data';
  button.dataset.raid = '';
  button.textContent = 'Разграбить';
  button.onclick = () => openRaidDialog(province, stateId, armies);
  const anchor =
    details.querySelector('[data-conquer]') ||
    details.querySelector('[data-colonize-land]') ||
    details.querySelector('[data-colonize-sea]');
  if (anchor) anchor.after(button);
  else details.prepend(button);
}

export function openRaidDialog(province, stateId, armies) {
  const selection = clearSelectionInlines();
  selection.classList.add('colonization-open');
  $('raid-inline')?.remove();
  const inline = document.createElement('aside');
  inline.id = 'raid-inline';
  inline.className = 'colonization-inline';
  inline.innerHTML =
    `<div class="colonization-inline-heading"><strong>Набег</strong><button ` +
    `type="button" class="colonization-inline-close" aria-label="Закрыть">×</button></` +
    `div><form class="stack"><p>Провинция: <strong>` +
    `${escape(province.name)}` +
    `</strong>. Успешных набегов за ход: не больше 3. Провал обнуляет лимит и запрещает ` +
    `повторные набеги этой армией до конца хода.</p><label class="field"><span>Армия</` +
    `span><select name="formation_id" required>` +
    `${armies.map(f => `<option value="` + `${Number(f.id)}` + `">` + `${escape(f.name)}` + `</option>`).join('')}` +
    `</select></label><div data-raid-preview class="stack"><p class="hint">Расчёт…</p></` +
    `div><button type="submit" class="primary">Совершить набег</button><p class="hint" ` +
    `data-raid-message></p></form>`;
  selection.append(inline);
  const form = inline.querySelector('form'),
    previewHost = inline.querySelector('[data-raid-preview]'),
    message = inline.querySelector('[data-raid-message]');
  const close = () => {
    inline.remove();
    selection.classList.remove('colonization-open');
  };
  inline.querySelector('.colonization-inline-close').onclick = close;
  const prefix = ui.user.role === 'admin' ? 'admin' : 'my';
  const loadPreview = async () => {
    const formationId = Number(form.elements.formation_id.value);
    previewHost.innerHTML = '<p class="hint">Расчёт…</p>';
    try {
      const p = await api(`${prefix}/raids/preview`, {
        method: 'POST',
        body: JSON.stringify({province_id: Number(province.id), formation_id: formationId}),
      });
      if (!form.isConnected) return;
      const list = items =>
        items?.length ? items.map(i => `${escape(i.name)} × ${Number(i.quantity || 0)}`).join(', ') : 'нет';
      const defenders =
        (p.defender_formations || []).map(f => `${escape(f.name)} (${Number(f.soldiers)})`).join(', ') || 'нет';
      previewHost.innerHTML =
        `<div class="province-field">Шанс набега: <strong>` +
        `${Number(p.chance)}` +
        `%</strong> · осталось набегов: <strong>` +
        `${Number(p.remaining_raids)}` +
        `</strong></div><div class="province-field">Атакующие: ` +
        `${list(p.army)}` +
        `</div><div class="province-field">Гарнизон: ` +
        `${list(p.garrison)}` +
        `</div><div class="province-field">Полевые армии защитника: ` +
        `${escape(defenders)}` +
        `</div><div class="province-field">Факторы: ` +
        `${(p.factors || [])
          .map(f => `${escape(f.label)}` + ` ` + `${Number(f.value) > 0 ? '+' : ''}` + `${Number(f.value)}`)
          .join(' · ')}` +
        `</div>` +
        `${p.blocked ? `<p class="hint">` + `${escape(p.blocked_reason)}` + `</p>` : ''}`;
      const submit = form.querySelector('[type="submit"]');
      submit.disabled = Boolean(p.blocked);
    } catch (error) {
      previewHost.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
    }
  };
  form.elements.formation_id.onchange = () => void loadPreview();
  void loadPreview();
  form.onsubmit = async event => {
    event.preventDefault();
    const button = form.querySelector('[type="submit"]');
    button.disabled = true;
    message.textContent = '';
    try {
      const result = await api(`${prefix}/raids/execute`, {
        method: 'POST',
        body: JSON.stringify({
          province_id: Number(province.id),
          formation_id: Number(form.elements.formation_id.value),
        }),
      });
      if (result.success) {
        message.textContent =
          `Набег удался: потеряно ` +
          `${Number(result.development_lost)}` +
          ` развития, добыча ` +
          `${Number(result.loot).toLocaleString('ru-RU')}` +
          ` G.`;
      } else {
        message.textContent =
          `Набег провалился. Потери армии: ` +
          `${(result.army_losses || []).map(x => `${x.name}` + ` −` + `${x.lost}`).join(', ') || 'нет'}` +
          `.`;
      }
      showStatus(result.success ? 'Набег удался' : 'Набег провалился', 4000);
      emit('map:refresh');
      window.dispatchEvent(new Event('state:resources-changed'));
      void loadPreview();
    } catch (error) {
      message.textContent = error.message;
      button.disabled = false;
    }
  };
  window.addEventListener(
    'map:selection-changed',
    () => {
      if (inline.isConnected) close();
    },
    {once: true},
  );
}

export function closeMarkerPopover() {
  if (ui.markerMoveState) {
    emit('map:marker-move-cancel');
    ui.markerMoveState = null;
  }
  ui.markerPopover?.remove();
  ui.markerPopover = null;
}

window.addEventListener('map:close-marker-popup', closeMarkerPopover);

export function positionMarkerPopover({x, y, visible}) {
  if (!ui.markerPopover) return;
  ui.markerPopover.hidden = !visible;
  if (!visible) return;
  const rect = ui.markerPopover.getBoundingClientRect(),
    gap = 12,
    margin = 8;
  const left = x + gap + rect.width <= innerWidth - margin ? x + gap : x - gap - rect.width;
  const top = y + gap + rect.height <= innerHeight - margin ? y + gap : y - gap - rect.height;
  ui.markerPopover.style.left = `${Math.max(margin, Math.min(innerWidth - rect.width - margin, left))}px`;
  ui.markerPopover.style.top = `${Math.max(margin, Math.min(innerHeight - rect.height - margin, top))}px`;
}

window.addEventListener('map:marker-position', event => {
  if (ui.markerPopover?.dataset.markerId === String(event.detail.id)) positionMarkerPopover(event.detail);
});

export {closeMilitaryMapPopover} from './army-formations-ui.js?v=battle-icon-expiry-20261221';
