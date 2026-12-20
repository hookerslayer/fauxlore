// Карта и док-панели: слои, легенда, раскладка, настройки и ящик редактора карты.
import {
  $,
  LAYERS,
  TERRAIN_FIELD_CONFIG,
  TERRAIN_FIELD_LAYERS,
  MARKERS,
  INFO,
  escape,
  emit,
  showStatus,
  settings,
  api,
  save,
  checks,
  group,
  PANELS,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';
import {armyBudgetMarkup} from './army-ui.js?v=population-losses-modular-20261220';
import {
  TRADE_STATUS_VALUES,
  ADMIN_TOOLS,
  categoryColorsMarkup,
  markerCreateMarkup,
  updateMarkerAdminList,
  bulkRulesMarkup,
} from './admin-map-ui.js?v=population-losses-modular-20261220';

export function updateDockState() {
  document.querySelectorAll('.dock-button').forEach(b => {
    const active = b.dataset.panel === 'legend' ? ui.legendOpen : b.dataset.panel === ui.current;
    b.classList.toggle('active', active);
    b.setAttribute('aria-expanded', String(active));
  });
  document.body.classList.toggle('legend-open', ui.legendOpen);
}

export function closeDrawer() {
  ui.current = null;
  $('drawer').hidden = true;
  updateDockState();
  queueLayout();
}

export function closeLegend() {
  ui.legendOpen = false;
  $('legend-drawer').hidden = true;
  updateDockState();
  queueLayout();
}

// В ретро-режиме легенда и карточка объекта делят левый нижний угол, поэтому
// одновременно видна только одна: карточка вытесняет легенду, а её закрытие
// возвращает легенду, если та была открыта до выделения. Кнопка легенды в доке
// на время карточки скрыта — иначе она висит поверх неё.
export function syncLegendWithSelection() {
  const cardOpen = !$('selection').hidden;
  const legendButton = $('panel-legend');
  if (legendButton) legendButton.style.display = cardOpen ? 'none' : '';
  if (cardOpen) {
    if (!$('legend-drawer').hidden) ui.legendBeforeSelection = true;
    $('legend-drawer').hidden = true;
  } else {
    if (ui.legendBeforeSelection && ui.legendOpen) $('legend-drawer').hidden = false;
    ui.legendBeforeSelection = false;
  }
  updateDockState();
  queueLayout();
}

export function closeAllDrawers() {
  closeDrawer();
  closeLegend();
}

export const searchForm = () =>
  `<form id="search-form" class="stack"><label for="province-id">Поиск провинции по ID` +
  `</label><div class="search-row"><input id="province-id" type="number" min="1" ` +
  `max="16777215" step="1" placeholder="ID" required><button type="submit">Найти</` +
  `button></div></form>`;

export function queueLayout() {
  if (!ui.layoutFrame)
    ui.layoutFrame = requestAnimationFrame(() => {
      ui.layoutFrame = 0;
      layoutPanels();
    });
}

export function layoutPanels() {
  const card = $('selection'),
    scale = $('map-scale');
  const header = $('app-brand').closest('.app-header');
  const shellTop = header.getBoundingClientRect().bottom + 12;
  // Anchor to the corner. Only lift the card on narrow screens if it would
  // physically intersect the scale bar; desktop always uses 12px at both edges.
  card.style.bottom = '12px';
  card.style.width = '';
  card.style.maxHeight = '';
  // Открытая форма колонизации/завоевания занимает широкую панель и сама
  // перекрывает шкалу; сжимать её под шкалу нельзя — форма обрежется.
  if (!card.hidden && !card.classList.contains('colonization-open')) {
    const c = card.getBoundingClientRect(),
      s = scale.getBoundingClientRect();
    if (c.right + 8 > s.left && c.left < s.right) {
      const room = s.left - 24;
      if (room >= 160) card.style.width = `${Math.min(310, room)}px`;
      else card.style.bottom = `${innerHeight - s.top + 8}px`;
    }
  }
  // Подъём карточки над шкалой и высокая карточка не должны заводить её шапку
  // с названием и крестиком под верхнюю панель: высота считается от её низа.
  const bottomOffset = parseFloat(card.style.bottom) || 12;
  card.style.maxHeight = `${Math.max(140, innerHeight - bottomOffset - shellTop)}px`;
  const drawer = $('drawer');
  const legend = $('legend-drawer');
  if (!legend.hidden) {
    // Легенда прижата к левому нижнему углу, размер задаёт retro.css.
    legend.style.top = 'auto';
    legend.style.bottom = '12px';
    legend.style.maxHeight = '';
  }
  if (drawer.hidden) return;
  const host = $('drawer-content'),
    sections = [...host.children];
  drawer.querySelector('.panel-pages')?.remove();
  drawer.classList.remove('paged');
  sections.forEach(s => (s.hidden = false));
  drawer.classList.toggle('compact', innerHeight < 650);
  const maxWidth = Math.max(180, innerWidth - 128);
  const available = () => {
    const d = drawer.getBoundingClientRect(),
      c = card.getBoundingClientRect(),
      s = scale.getBoundingClientRect();
    const overlaps = r => d.left < r.right + 8 && d.right > r.left - 8;
    const top = shellTop;
    let bottom = innerHeight - 12;
    if (!card.hidden && overlaps(c)) bottom = Math.min(bottom, c.top - 8);
    if (overlaps(s)) bottom = Math.min(bottom, s.top - 8);
    drawer.style.top = `${top}px`;
    return bottom - top;
  };
  const candidates = [];
  for (const width of [...new Set([310, 380, 440, 520, maxWidth].map(w => Math.min(w, maxWidth)))]) {
    drawer.style.width = `${width}px`;
    drawer.classList.toggle('wide', width >= 340);
    const space = available();
    candidates.push({width, space});
    if (drawer.getBoundingClientRect().height <= space) return;
  }
  // A wider panel can collide with the corner card. Prefer the width with the
  // most usable vertical space before switching to compact logical pages.
  const best = candidates.sort((a, b) => b.space - a.space || b.width - a.width)[0];
  drawer.style.width = `${best.width}px`;
  drawer.classList.toggle('wide', best.width >= 340);
  available();
  // On short/mobile viewports use pages, never a clipped or scrolling panel.
  if (sections.length > 1 && ui.current !== 'admin') {
    drawer.classList.add('paged');
    const chosen = Math.min(ui.panelPages[ui.current] || 0, sections.length - 1);
    sections.forEach((section, i) => (section.hidden = i !== chosen));
    const nav = document.createElement('nav');
    nav.className = 'panel-pages';
    nav.setAttribute('aria-label', 'Разделы панели');
    sections.forEach((section, i) => {
      const b = document.createElement('button');
      b.textContent = section.dataset.pageTitle || String(i + 1);
      b.classList.toggle('active', i === chosen);
      b.setAttribute('aria-pressed', i === chosen);
      b.onclick = () => {
        ui.panelPages[ui.current] = i;
        queueLayout();
      };
      nav.append(b);
    });
    drawer.insertBefore(nav, host);
  }
}

export function renderDrawer() {
  const host = $('drawer-content');
  if (ui.current === 'control')
    host.innerHTML = group(
      'Слои',
      `<div class="radio-list">` +
        `${Object.entries(LAYERS)
          .map(
            ([key, label]) =>
              `<button class="layer-choice ` +
              `${settings.layer === key ? 'active' : ''}` +
              `" data-layer="` +
              `${key}` +
              `" aria-pressed="` +
              `${settings.layer === key}` +
              `">` +
              `${label}` +
              `</button>`,
          )
          .join('')}` +
        `</div>`,
    );
  if (ui.current === 'markers')
    host.innerHTML =
      group('Названия', checks({names: 'Названия маркеров'}, settings.markers, 'markers')) +
      group(
        'Типы',
        `<div class="check-grid">` +
          `${Object.entries(MARKERS)
            .map(
              ([key, label]) =>
                `<label class="check-row"><span class="marker-option"><img src="assets/markers/` +
                `${key}` +
                `.svg" alt="">` +
                `${label}` +
                `</span><input type="checkbox" data-group="markers" data-key="` +
                `${key}` +
                `" ` +
                `${settings.markers[key] ? 'checked' : ''}` +
                `></label>`,
            )
            .join('')}` +
          `</div>`,
      );
  if (ui.current === 'info')
    host.innerHTML =
      group('Поиск', searchForm()) +
      group(
        'Карта',
        `<div class="check-grid">` +
          `${checks({ids: 'ID провинций'}, {ids: settings.showIds}, 'ids')}` +
          `${checks({routes: INFO.routes, events: 'Маркеры событий'}, settings.information, 'information')}` +
          `</div>`,
      ) +
      group(
        'Подписи',
        `<div class="check-grid">` +
          `${checks(
            Object.fromEntries(Object.entries(INFO).filter(([k]) => k !== 'routes')),
            settings.information,
            'information',
          )}` +
          `</div>`,
      );
  if (ui.current === 'tools')
    host.innerHTML =
      group(
        'Инструмент',
        `<div class="tool-grid"><button data-tool="distance" aria-pressed="` +
          `${ui.toolMode === 'distance'}` +
          `">Расстояние</button><button data-tool="area" aria-pressed="` +
          `${ui.toolMode === 'area'}` +
          `">Площадь</button><button data-tool="coordinates" aria-pressed="` +
          `${ui.toolMode === 'coordinates'}` +
          `">Координаты</button><button id="copy-coordinates">Копировать точку</button></div>`,
      ) +
      group(
        'Измерение',
        `<p class="hint">Две точки — расстояние. Три и более — площадь.</p><div id="tool-` +
          `result" class="tool-result">` +
          `${escape(ui.lastToolResult || 'Выберите инструмент')}` +
          `</div><div class="tool-actions"><button id="finish-area">Завершить</button><button ` +
          `id="undo-point">Отменить точку</button><button id="clear-tool">Очистить</button></` +
          `div>`,
      ) +
      group(
        'Переход',
        `<form id="coordinate-form" class="stack"><label>Перейти к координатам</label><div ` +
          `class="coordinate-row"><input name="x" type="number" min="0" max="9999" step="any" ` +
          `placeholder="X" aria-label="Координата X" required><input name="y" type="number" ` +
          `min="0" max="9999" step="any" placeholder="Y" aria-label="Координата Y" required></` +
          `div><button type="submit">Перейти</button></form>`,
      );
  if (ui.current === 'admin') {
    const fields = [
      ['name', 'Название'],
      ['race', 'Раса'],
      ['religion', 'Религия'],
      ['state', 'Государство'],
      ['occupation', 'Оккупация'],
      ['population', 'Население'],
      ['trade_status', 'Торговый статус'],
      ['resource', 'Ресурс'],
      ['trade', 'Торговая зона'],
      ['development', 'Развитие'],
      ['control', 'Контроль, %'],
      ['climate', 'Климат'],
      ['relief', 'Рельеф'],
      ['landform', 'Местность'],
      ['soil', 'Почва'],
      ['capital', 'Маркер столицы'],
      ['city', 'Маркер города'],
    ];
    const field = fields.some(([key]) => key === ui.paintField) ? ui.paintField : 'climate';
    let valueControl = '';
    if (['race', 'religion', 'resource', 'climate'].includes(field)) {
      const layer = {race: 'races', religion: 'religions', resource: 'resources', trade: 'trade', climate: 'climate'}[
        field
      ];
      valueControl =
        `<select id="admin-paint-value"><option value="">— очистить значение —</option>` +
        `${ui.categories
          .filter(c => c.layer === layer)
          .map(
            c =>
              `<option value="` +
              `${escape(c.name)}` +
              `" ` +
              `${ui.paintValue === c.name ? 'selected' : ''}` +
              `>` +
              `${escape(c.name)}` +
              `</option>`,
          )
          .join('')}` +
        `</select>`;
    } else if (field === 'occupation')
      valueControl =
        `<select id="admin-paint-value"><option value="">— снять оккупацию —</option>` +
        `${ui.categories
          .filter(c => c.layer === 'states')
          .map(
            c =>
              `<option value="` +
              `${escape(c.name)}` +
              `" ` +
              `${ui.paintValue === c.name ? 'selected' : ''}` +
              `>` +
              `${escape(c.name)}` +
              `</option>`,
          )
          .join('')}` +
        `</select>`;
    else if (TERRAIN_FIELD_CONFIG[field])
      valueControl =
        `<select id="admin-paint-value"><option value="">— не задано —</option>` +
        `${TERRAIN_FIELD_CONFIG[field].values
          .map(
            ({code, label}) =>
              `<option value="` +
              `${code}` +
              `" ` +
              `${ui.paintValue === code ? 'selected' : ''}` +
              `>` +
              `${label}` +
              `</option>`,
          )
          .join('')}` +
        `</select>`;
    else if (['capital', 'city'].includes(field))
      valueControl =
        `<select id="admin-paint-value"><option value="true" ` +
        `${ui.paintValue === 'true' ? 'selected' : ''}` +
        `>Включить</option><option value="false" ` +
        `${ui.paintValue === 'false' ? 'selected' : ''}` +
        `>Выключить</option></select>`;
    else if (field === 'trade_status')
      valueControl =
        `<select id="admin-paint-value">` +
        `${TRADE_STATUS_VALUES.map(
          v =>
            `<option value="` + `${v}` + `" ` + `${ui.paintValue === v ? 'selected' : ''}` + `>` + `${v}` + `</option>`,
        ).join('')}` +
        `</select>`;
    else if (field === 'control')
      valueControl =
        `<input id="admin-paint-value" type="number" min="0" max="100" step="1" value="` +
        `${escape(ui.paintValue || '100')}` +
        `" placeholder="0–100%">`;
    else if (['population', 'development'].includes(field))
      valueControl =
        `<input id="admin-paint-value" type="number" min="0" step="1" value="` +
        `${escape(ui.paintValue)}` +
        `" placeholder="Целое число">`;
    else
      valueControl =
        `<input id="admin-paint-value" value="` +
        `${escape(ui.paintValue)}` +
        `" maxlength="120" placeholder="` +
        `${field === 'state' ? 'Название государства' : ''}` +
        `">`;
    host.innerHTML =
      markerCreateMarkup() +
      (`<section class="panel-group" data-page-title="Ручное редактирование"><span ` +
        `class="badge">ADMIN</span><h3>Провинции</h3><button id="toggle-admin-edit" aria-` +
        `pressed="` +
        `${ui.adminEditing}` +
        `">` +
        `${ui.adminEditing ? 'Завершить редактирование' : 'Режим редактирования'}` +
        `</button><p class="hint">` +
        `${
          ui.adminEditing
            ? 'Выберите параметр и значение, затем включите нанесение и нажимайте на сухопутные провинции.'
            : 'В режиме редактирования доступны карточка провинции и массовое нанесение значений.'
        }` +
        `</p>` +
        `${
          ui.adminEditing
            ? `<label class="field"><span>Параметр</span><select id="admin-paint-field">` +
              `${fields
                .map(
                  ([key, label]) =>
                    `<option value="` +
                    `${key}` +
                    `" ` +
                    `${field === key ? 'selected' : ''}` +
                    `>` +
                    `${label}` +
                    `</option>`,
                )
                .join('')}` +
              `</select></label><label class="field"><span>Значение</span>` +
              `${valueControl}` +
              `</label><button id="toggle-admin-paint" aria-pressed="` +
              `${ui.paintActive}` +
              `">` +
              `${ui.paintActive ? 'Завершить нанесение' : 'Наносить по кликам'}` +
              `</button><p class="hint">` +
              `${ui.paintActive ? 'Нажимайте на провинции суши. Морские провинции не изменяются.' : ''}` +
              `</p>`
            : ''
        }` +
        `</section>` +
        `${group(
          'Массовое редактирование',
          `<p class="hint">Задайте одно или несколько правил «условие → значение». Сначала ` +
            `проверьте количество провинций, затем примените изменения.</p>` +
            `${bulkRulesMarkup()}`,
        )}`);
  }
  if (ui.current === 'admin') {
    const title = ADMIN_TOOLS[ui.adminTool];
    const content = ['colors', 'army'].includes(ui.adminTool)
      ? null
      : [...host.children].find(section => section.dataset.pageTitle === title);
    if (ui.adminTool === 'colors') host.innerHTML = categoryColorsMarkup();
    else if (ui.adminTool === 'army') host.innerHTML = armyBudgetMarkup();
    else host.replaceChildren(content);
    const wrapper = document.createElement('div');
    wrapper.className = 'admin-tool-content';
    wrapper.append(...host.childNodes);
    host.innerHTML =
      `<label class="field"><span>Инструмент администратора</span><select id="admin-tool">` +
      `${Object.entries(ADMIN_TOOLS)
        .map(([key, label]) => `<option value="${key}" ${ui.adminTool === key ? 'selected' : ''}>${label}</option>`)
        .join('')}` +
      `</select></label>`;
    host.append(wrapper);
    $('admin-tool').onchange = e => {
      ui.adminTool = e.target.value;
      ui.paintActive = false;
      ui.adminEditing = false;
      ui.pendingMarkerDraft = null;
      emit('map:admin-paint', null);
      emit('admin:editing', {enabled: false});
      emit('map:place-marker', null);
      renderDrawer();
    };
    if (ui.adminTool === 'army') {
      const loadArmyBudget = async stateId => {
        if (!stateId) return;
        ui.armyBudget.state_id = stateId;
        ui.armyBudgetLoading = true;
        renderDrawer();
        try {
          ui.armyBudget = await api(`admin/states/${stateId}/army`);
          ui.armyBudgetDirty = false;
        } catch (error) {
          showStatus(error.message, 5000);
        } finally {
          ui.armyBudgetLoading = false;
          renderDrawer();
        }
      };
      if ($('army-state')) $('army-state').onchange = e => loadArmyBudget(Number(e.target.value));
      if ($('army-report-load'))
        $('army-report-load').onclick = async () => {
          try {
            ui.armyReport = await api('admin/turn/latest-report');
            renderDrawer();
          } catch (error) {
            showStatus(error.message, 5000);
          }
        };
      if (!ui.armyBudget.state_id && ui.categories.some(c => c.layer === 'states'))
        loadArmyBudget(ui.categories.find(c => c.layer === 'states').id);
      host.querySelectorAll('[data-army-name]').forEach(
        input =>
          (input.onchange = () => {
            ui.armyBudget.units[Number(input.dataset.armyName)].name = input.value;
            ui.armyBudgetDirty = true;
          }),
      );
      host.querySelectorAll('[data-army-quantity]').forEach(
        input =>
          (input.onchange = () => {
            ui.armyBudget.units[Number(input.dataset.armyQuantity)].quantity = Number(input.value);
            ui.armyBudgetDirty = true;
          }),
      );
      host.querySelectorAll('[data-army-upkeep]').forEach(
        input =>
          (input.onchange = () => {
            ui.armyBudget.units[Number(input.dataset.armyUpkeep)].upkeep_per_unit = Number(input.value);
            ui.armyBudgetDirty = true;
          }),
      );
      host.querySelectorAll('[data-army-remove]').forEach(
        button =>
          (button.onclick = () => {
            ui.armyBudget.units.splice(Number(button.dataset.armyRemove), 1);
            ui.armyBudgetDirty = true;
            renderDrawer();
          }),
      );
      if ($('army-add'))
        $('army-add').onclick = () => {
          ui.armyBudget.units.push({name: '', quantity: 0, upkeep_per_unit: 0});
          ui.armyBudgetDirty = true;
          renderDrawer();
          host.querySelector(`[data-army-name="${ui.armyBudget.units.length - 1}"]`)?.focus();
        };
      if ($('army-save'))
        $('army-save').onclick = async () => {
          if (
            ui.armyBudget.units.some(
              u =>
                !String(u.name || '').trim() ||
                !Number.isInteger(Number(u.quantity)) ||
                Number(u.quantity) < 0 ||
                !Number.isFinite(Number(u.upkeep_per_unit)) ||
                Number(u.upkeep_per_unit) < 0,
            )
          ) {
            showStatus('Заполните названия, целое количество и неотрицательную ставку для всех типов частей', 5000);
            return;
          }
          ui.armyBudgetLoading = true;
          renderDrawer();
          try {
            ui.armyBudget = await api(`admin/states/${ui.armyBudget.state_id}/army`, {
              method: 'PATCH',
              body: JSON.stringify({units: ui.armyBudget.units}),
            });
            ui.armyBudgetDirty = false;
            showStatus('Состав армии и ставки сохранены', 3500);
          } catch (error) {
            showStatus(error.message, 5000);
          } finally {
            ui.armyBudgetLoading = false;
            renderDrawer();
          }
        };
    }
    if ($('category-color-layer'))
      $('category-color-layer').onchange = e => {
        ui.colorLayer = e.target.value;
        ui.colorCategoryId = null;
        renderDrawer();
      };
    if ($('category-color-value'))
      $('category-color-value').onchange = e => {
        ui.colorCategoryId = Number(e.target.value);
        renderDrawer();
      };
    if ($('category-color'))
      $('category-color').oninput = e => {
        $('category-color-code').textContent = e.target.value;
      };
    if ($('category-color-form'))
      $('category-color-form').onsubmit = async e => {
        e.preventDefault();
        const button = e.target.querySelector('[type="submit"]');
        if (!button) return;
        const layer = ui.colorLayer,
          id = ui.colorCategoryId,
          color = $('category-color').value;
        button.disabled = true;
        try {
          await api(`admin/categories/${layer}/${id}`, {method: 'PATCH', body: JSON.stringify({color})});
          emit('map:refresh');
          showStatus('Цвет сохранён', 2500);
        } catch (error) {
          showStatus(error.message, 5000);
        } finally {
          if (button.isConnected) button.disabled = false;
        }
      };
  }
  if ($('marker-create-form')) {
    const form = $('marker-create-form');
    updateMarkerAdminList(form.closest('.panel-group'));
    form.onsubmit = event => {
      event.preventDefault();
      const name = form.elements.name.value.trim();
      if (!name) {
        showStatus('Укажите название маркера', 3000);
        return;
      }
      ui.pendingMarkerDraft = {type: form.elements.type.value, name};
      if (form.elements.state_id.value) ui.pendingMarkerDraft.state_id = Number(form.elements.state_id.value);
      form.querySelector('button[type="submit"]').textContent = 'Щёлкните по нужной точке карты…';
      form.querySelector('button[type="submit"]').disabled = true;
      $('cancel-marker-placement').hidden = false;
      emit('map:place-marker', ui.pendingMarkerDraft);
    };
    $('cancel-marker-placement').onclick = () => {
      ui.pendingMarkerDraft = null;
      form.querySelector('button[type="submit"]').textContent = 'Указать точку на карте';
      form.querySelector('button[type="submit"]').disabled = false;
      $('cancel-marker-placement').hidden = true;
      $('marker-province').textContent = 'Заполните поля, затем укажите точку на карте.';
      emit('map:place-marker', null);
    };
  }
  host.querySelectorAll('[data-layer]').forEach(
    b =>
      (b.onclick = () => {
        settings.layer = b.dataset.layer;
        save();
        renderDrawer();
        renderLegend();
      }),
  );
  if ($('toggle-admin-edit'))
    $('toggle-admin-edit').onclick = () => {
      ui.adminEditing = !ui.adminEditing;
      if (!ui.adminEditing) {
        ui.paintActive = false;
        emit('map:admin-paint', null);
      }
      emit('admin:editing', {enabled: ui.adminEditing});
      renderDrawer();
    };
  if ($('admin-paint-field'))
    $('admin-paint-field').onchange = e => {
      if (ui.paintActive) {
        ui.paintActive = false;
        emit('map:admin-paint', null);
      }
      ui.paintField = e.target.value;
      ui.paintValue = {capital: 'true', city: 'true', control: '100'}[ui.paintField] || '';
      renderDrawer();
    };
  if ($('admin-paint-value'))
    $('admin-paint-value').onchange = e => {
      if (ui.paintActive) {
        ui.paintActive = false;
        emit('map:admin-paint', null);
        const button = $('toggle-admin-paint');
        button.textContent = 'Наносить по кликам';
        button.setAttribute('aria-pressed', 'false');
      }
      ui.paintValue = e.target.value;
    };
  if ($('toggle-admin-paint'))
    $('toggle-admin-paint').onclick = () => {
      const input = $('admin-paint-value');
      ui.paintValue = input.value;
      if (['name', 'state'].includes(ui.paintField) && !ui.paintValue.trim()) {
        showStatus('Введите значение параметра', 3000);
        return;
      }
      if (
        ui.paintField === 'control' &&
        (!Number.isInteger(Number(ui.paintValue)) || Number(ui.paintValue) < 0 || Number(ui.paintValue) > 100)
      ) {
        showStatus('Контроль должен быть целым числом от 0 до 100', 3000);
        return;
      }
      ui.paintActive = !ui.paintActive;
      emit(
        'map:admin-paint',
        ui.paintActive
          ? {
              field: ui.paintField,
              value: ['population', 'development', 'control'].includes(ui.paintField)
                ? Number(ui.paintValue)
                : ['capital', 'city'].includes(ui.paintField)
                  ? ui.paintValue === 'true'
                  : ['terrain_type', 'occupation', ...TERRAIN_FIELD_LAYERS].includes(ui.paintField)
                    ? ui.paintValue || null
                    : ui.paintValue,
            }
          : null,
      );
      renderDrawer();
    };
  host.querySelectorAll('[data-bulk-field]').forEach(
    select =>
      (select.onchange = () => {
        const index = Number(select.dataset.index),
          side = select.dataset.bulkField,
          field = select.value;
        ui.bulkRules[index][`${side}_field`] = field;
        ui.bulkRules[index][`${side}_value`] =
          field === 'trade_status'
            ? 'Отсутствует'
            : ['capital', 'city'].includes(field)
              ? true
              : ['population', 'development'].includes(field)
                ? 0
                : null;
        ui.bulkPreview = null;
        renderDrawer();
      }),
  );
  host.querySelectorAll('[data-bulk-value]').forEach(
    input =>
      (input.onchange = () => {
        const index = Number(input.dataset.index),
          side = input.dataset.bulkValue,
          field = ui.bulkRules[index][`${side}_field`];
        let value = input.value;
        if (['population', 'development', 'control'].includes(field)) value = Number(value);
        else if (['capital', 'city'].includes(field)) value = value === 'true';
        else if (value === '') value = null;
        ui.bulkRules[index][`${side}_value`] = value;
        ui.bulkPreview = null;
        renderDrawer();
      }),
  );
  host.querySelectorAll('[data-bulk-remove]').forEach(
    button =>
      (button.onclick = () => {
        if (ui.bulkRules.length === 1) {
          showStatus('Добавьте другое правило перед удалением этого', 3000);
          return;
        }
        ui.bulkRules.splice(Number(button.dataset.bulkRemove), 1);
        ui.bulkPreview = null;
        renderDrawer();
      }),
  );
  if ($('bulk-add'))
    $('bulk-add').onclick = () => {
      ui.bulkRules.push({
        condition_field: 'climate',
        condition_value: null,
        target_field: 'population',
        target_value: 0,
      });
      ui.bulkPreview = null;
      renderDrawer();
    };
  if ($('bulk-preview'))
    $('bulk-preview').onclick = async () => {
      ui.bulkBusy = true;
      renderDrawer();
      try {
        ui.bulkPreview = await api('admin/provinces/bulk-preview', {
          method: 'POST',
          body: JSON.stringify({rules: ui.bulkRules}),
        });
      } catch (error) {
        showStatus(error.message, 5000);
      } finally {
        ui.bulkBusy = false;
        renderDrawer();
      }
    };
  if ($('bulk-apply'))
    $('bulk-apply').onclick = async () => {
      if (!ui.bulkPreview || ui.bulkPreview.conflict_count || !ui.bulkPreview.total) return;
      if (!confirm(`Применить правила к ${ui.bulkPreview.total.toLocaleString('ru-RU')} провинциям?`)) return;
      ui.bulkBusy = true;
      renderDrawer();
      try {
        const result = await api('admin/provinces/bulk-edit', {
          method: 'POST',
          body: JSON.stringify({rules: ui.bulkRules}),
        });
        ui.bulkPreview = null;
        emit('map:refresh');
        showStatus(`Обновлено провинций: ${result.updated_count.toLocaleString('ru-RU')}`, 5000);
      } catch (error) {
        showStatus(error.message, 5000);
      } finally {
        ui.bulkBusy = false;
        renderDrawer();
      }
    };
  host.querySelectorAll('input[data-group]').forEach(
    input =>
      (input.onchange = () => {
        if (input.dataset.group === 'ids') settings.showIds = input.checked;
        else settings[input.dataset.group][input.dataset.key] = input.checked;
        save();
      }),
  );
  if ($('search-form'))
    $('search-form').onsubmit = e => {
      e.preventDefault();
      emit('map:search', Number($('province-id').value));
    };
  host.querySelectorAll('[data-tool]').forEach(
    b =>
      (b.onclick = () => {
        ui.toolMode = ui.toolMode === b.dataset.tool ? '' : b.dataset.tool;
        ui.panelPages.tools = ui.toolMode ? 1 : 0;
        emit('map:tool', ui.toolMode);
        renderDrawer();
      }),
  );
  if ($('finish-area')) {
    $('finish-area').onclick = () => emit('map:finish');
    $('clear-tool').onclick = () => emit('map:clear-tool');
    $('undo-point').onclick = () => emit('map:undo');
    $('copy-coordinates').onclick = () => emit('map:copy-coordinates');
    $('coordinate-form').onsubmit = e => {
      e.preventDefault();
      const data = new FormData(e.target);
      emit('map:coordinate', [Number(data.get('x')), Number(data.get('y'))]);
    };
  }
  queueLayout();
}

export function renderLegend() {
  if (!ui.legendOpen) return;
  const host = $('legend-content'),
    entries = ui.categories.filter(c => c.layer === settings.layer),
    fieldConfig = TERRAIN_FIELD_CONFIG[settings.layer];
  let html = `<h3>${LAYERS[settings.layer]}</h3>`;
  if (settings.layer === 'military')
    html +=
      '<div class="military-legend"><div><i class="military-token army"><img src="assets/' +
      'icons/military-army.svg?v=military-token-colors-20261027" alt=""></i><span>Армия</' +
      'span></div><div><i class="military-token fleet"><img src="assets/icons/military-' +
      'fleet.svg?v=military-token-colors-20261027" alt=""></i><span>Флотилия</span></div></' +
      'div><p class="hint">Фишки армий и флотов видны согласно правилу тумана войны. ' +
      'Гарнизоны и их состав указаны в окне провинции.</p>';
  else if (fieldConfig)
    html += fieldConfig.values
      .map(
        value =>
          `<div class="legend-row"><i class="legend-swatch" style="` +
          `${value.color ? `background:` + `${value.color}` : 'background:transparent;border:1px dashed #ffffff66'}` +
          `"></i><span>` +
          `${escape(value.label)}` +
          `</span></div>`,
      )
      .join('');
  else if (entries.length)
    html += entries
      .map(
        c =>
          `<div class="legend-row"><i class="legend-swatch" style="background:` +
          `${/^#[0-9a-f]{6}$/i.test(c.color) ? c.color : '#888'}` +
          `"></i><span>` +
          `${escape(c.name)}` +
          `</span></div>`,
      )
      .join('');
  else if (['population', 'development'].includes(settings.layer)) {
    const values = ui.allProvinces
      .map(p =>
        settings.layer === 'population'
          ? p.kind === 'land' && p.population != null
            ? Number(p.population)
            : null
          : p.development,
      )
      .filter(v => v != null);
    html += values.length
      ? `<p>` +
        `${settings.layer === 'population' ? 'Население провинций: ' : ''}` +
        `от ` +
        `${Math.min(...values).toLocaleString('ru-RU')}` +
        ` до ` +
        `${Math.max(...values).toLocaleString('ru-RU')}` +
        `${settings.layer === 'population' ? ' чел.' : ''}` +
        `</p><div class="gradient-key"></div>`
      : '<p class="hint">Показатели пока не заполнены.</p>';
  } else html += '<p class="hint">Для выбранного слоя данные пока не назначены.</p>';
  host.innerHTML =
    group('Слой', html) +
    group(
      'Местность',
      '<div class="legend-row"><i class="terrain-swatch forest"></i><span>Леса</span></div>' +
        '<div class="legend-row"><i class="terrain-swatch marsh"></i><span>Болота</span></' +
        'div><div class="legend-row"><i class="terrain-swatch ephemeral"></i><span>Эфемерная ' +
        'пустошь</span></div>',
    ) +
    group(
      'Территории',
      '<div class="legend-row"><i class="legend-swatch" style="background:#ffe7d6"></i>' +
        '<span>Нейтральные территории</span></div><div class="legend-row"><i class="legend-' +
        'swatch" style="background:#486370"></i><span>Море</span></div><div class="legend-' +
        'row"><i class="legend-swatch" style="background:#1f87ad"></i><span>Озеро</span></' +
        'div>',
    );
  queueLayout();
}

export function togglePanel(key) {
  if (key === 'admin' && ui.user?.role !== 'admin') return;
  if (key === 'legend') {
    ui.legendOpen = !ui.legendOpen;
    $('legend-drawer').hidden = !ui.legendOpen;
    if (ui.legendOpen) renderLegend();
    updateDockState();
    queueLayout();
    return;
  }
  if (ui.current === key) {
    closeDrawer();
    return;
  }
  ui.current = key;
  $('drawer-title').textContent = PANELS[key][0];
  $('drawer').className = `surface drawer ${PANELS[key][2]}`;
  $('drawer').hidden = false;
  updateDockState();
  renderDrawer();
}
