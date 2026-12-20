// Админский редактор карты: маркеры, массовые правила и цвета параметров.
import {
  LAYERS,
  TERRAIN_FIELD_LAYERS,
  escape,
  group,
  MARKERS,
  emit,
  showStatus,
  api,
  TERRAIN_FIELD_CONFIG,
  $,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';

export const TRADE_STATUS_VALUES = [
  'Отсутствует',
  'Устье реки',
  'Природный порт',
  'Центр торговли I',
  'Центр торговли II',
  'Центр торговли III',
];

export const BULK_FIELDS = [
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

export const ADMIN_TOOLS = {
  manual: 'Ручное редактирование',
  bulk: 'Массовое редактирование',
  markers: 'Создать маркер',
  colors: 'Цвета параметров',
};

export function categoryColorsMarkup() {
  const entries = ui.categories.filter(c => c.layer === ui.colorLayer);
  const selected = entries.find(c => c.id === Number(ui.colorCategoryId)) || entries[0];
  ui.colorCategoryId = selected?.id ?? null;
  return group(
    'Цвета параметров',
    `<form id="category-color-form" class="stack"><label class="field"><span>Параметр</` +
      `span><select id="category-color-layer">` +
      `${Object.entries(LAYERS)
        .filter(([key]) => !['population', 'development', ...TERRAIN_FIELD_LAYERS].includes(key))
        .map(([key, label]) => `<option value="${key}" ${key === ui.colorLayer ? 'selected' : ''}>${label}</option>`)
        .join('')}` +
      `</select></label><label class="field"><span>Значение</span><select id="category-` +
      `color-value" ` +
      `${selected ? '' : 'disabled'}` +
      `>` +
      `${entries
        .map(
          c =>
            `<option value="` +
            `${c.id}` +
            `" ` +
            `${c.id === ui.colorCategoryId ? 'selected' : ''}` +
            `>` +
            `${escape(c.name)}` +
            `</option>`,
        )
        .join('')}` +
      `</select></label>` +
      `${
        selected
          ? `<label class="field"><span>Цвет</span><input id="category-color" type="color" ` +
            `value="` +
            `${/^#[0-9a-f]{6}$/i.test(selected.color) ? selected.color : '#888888'}` +
            `"><output id="category-color-code">` +
            `${escape(selected.color)}` +
            `</output></label><button type="submit" class="primary">Сохранить цвет</button><p ` +
            `class="hint">Цвет изменится во всех провинциях с этим значением.</p>`
          : '<p class="hint">Значения этого параметра ещё не созданы.</p>'
      }` +
      `</form>`,
  );
}

export function markerCreateMarkup() {
  const stateOptions = ui.categories
    .filter(c => c.layer === 'states')
    .map(c => `<option value="${c.id}">${escape(c.name)}</option>`)
    .join('');
  const markerRows = ui.mapMarkers
    .map(
      m =>
        `<div class="marker-admin-row"><span>` +
        `${escape(MARKERS[m.type] || m.type)}` +
        ` · ` +
        `${escape(m.name)}` +
        ` · ID ` +
        `${m.province_id}` +
        `</span><button type="button" data-delete-marker="` +
        `${m.id}` +
        `" aria-label="Удалить маркер ` +
        `${escape(m.name)}` +
        `">×</button></div>`,
    )
    .join('');
  return (
    `<section class="panel-group" data-page-title="Создать маркер"><h3>Новый маркер</h3>` +
    `<p id="marker-province" class="hint">Заполните поля, затем укажите точку на карте.</` +
    `p><form id="marker-create-form" class="stack"><label class="field"><span>Тип</span>` +
    `<select name="type">` +
    `${Object.entries(MARKERS)
      .map(([key, label]) => `<option value="${key}">${label}</option>`)
      .join('')}` +
    `</select></label><label class="field"><span>Название</span><input name="name" ` +
    `maxlength="120" required></label><label class="field"><span>Государство ` +
    `(необязательно)</span><select name="state_id"><option value="">Автоматически по ` +
    `провинции</option>` +
    `${stateOptions}` +
    `</select></label><button class="primary" type="submit">Указать точку на карте</` +
    `button><button id="cancel-marker-placement" type="button" hidden>Отмена</button></` +
    `form>` +
    `${markerRows ? `<div class="marker-admin-list">` + `${markerRows}` + `</div>` : ''}` +
    `</section>`
  );
}

export function updateMarkerAdminList(section) {
  if (!section) return;
  section.querySelector('.marker-admin-list')?.remove();
  const rows = ui.mapMarkers;
  if (!rows.length) return;
  const list = document.createElement('div');
  list.className = 'marker-admin-list';
  list.innerHTML = rows
    .map(
      m =>
        `<div class="marker-admin-row"><span>` +
        `${escape(MARKERS[m.type] || m.type)}` +
        ` · ` +
        `${escape(m.name)}` +
        `</span><button type="button" data-delete-marker="` +
        `${m.id}` +
        `" aria-label="Удалить маркер ` +
        `${escape(m.name)}` +
        `">×</button></div>`,
    )
    .join('');
  section.append(list);
  list.querySelectorAll('[data-delete-marker]').forEach(
    button =>
      (button.onclick = async () => {
        button.disabled = true;
        try {
          await api(`admin/markers/${button.dataset.deleteMarker}`, {method: 'DELETE'});
          emit('map:marker-deleted', Number(button.dataset.deleteMarker));
          showStatus('Маркер удалён', 2000);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
  );
}

export const bulkCategoryLayer = {
  race: 'races',
  religion: 'religions',
  state: 'states',
  resource: 'resources',
  trade: 'trade',
  climate: 'climate',
};

export function bulkValueControl(field, value, side, index) {
  const id = `bulk-${side}-${index}`;
  if (field === 'terrain_type')
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `"><option value="" ` +
      `${value == null ? 'selected' : ''}` +
      `>Не задано</option>` +
      `${[
        ['forest', 'Лес'],
        ['marsh', 'Болото'],
        ['plains', 'Равнины'],
        ['hills', 'Холмы'],
        ['mountains', 'Горы'],
        ['high_mountains', 'Высокие горы'],
      ]
        .map(([code, label]) => `<option value="${code}" ${value === code ? 'selected' : ''}>${label}</option>`)
        .join('')}` +
      `</select>`
    );
  if (TERRAIN_FIELD_CONFIG[field])
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `"><option value="" ` +
      `${value == null ? 'selected' : ''}` +
      `>Не задано</option>` +
      `${TERRAIN_FIELD_CONFIG[field].values
        .map(
          ({code, label}) =>
            `<option value="` +
            `${code}` +
            `" ` +
            `${value === code ? 'selected' : ''}` +
            `>` +
            `${label}` +
            `</option>`,
        )
        .join('')}` +
      `</select>`
    );
  if (field === 'occupation')
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `"><option value="" ` +
      `${value == null ? 'selected' : ''}` +
      `>Не оккупирована</option>` +
      `${ui.categories
        .filter(c => c.layer === 'states')
        .map(c => `<option value="${escape(c.name)}" ${value === c.name ? 'selected' : ''}>${escape(c.name)}</option>`)
        .join('')}` +
      `</select>`
    );
  if (field === 'trade_status')
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `">` +
      `${TRADE_STATUS_VALUES.map(
        v => `<option value="` + `${v}` + `" ` + `${value === v ? 'selected' : ''}` + `>` + `${v}` + `</option>`,
      ).join('')}` +
      `</select>`
    );
  if (bulkCategoryLayer[field] && !(field === 'state' && side === 'target')) {
    const entries = ui.categories.filter(c => c.layer === bulkCategoryLayer[field]);
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `"><option value="" ` +
      `${value == null ? 'selected' : ''}` +
      `>Не задано</option>` +
      `${entries
        .map(
          c =>
            `<option value="` +
            `${escape(c.name)}` +
            `" ` +
            `${value === c.name ? 'selected' : ''}` +
            `>` +
            `${escape(c.name)}` +
            `</option>`,
        )
        .join('')}` +
      `</select>`
    );
  }
  if (['capital', 'city'].includes(field))
    return (
      `<select data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `"><option value="true" ` +
      `${value === true ? 'selected' : ''}` +
      `>Да</option><option value="false" ` +
      `${value === false ? 'selected' : ''}` +
      `>Нет</option></select>`
    );
  if (field === 'control')
    return (
      `<input data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `" type="number" min="0" max="100" step="1" value="` +
      `${escape(value ?? 100)}` +
      `" placeholder="0–100%">`
    );
  if (['population', 'development'].includes(field))
    return (
      `<input data-bulk-value="` +
      `${side}` +
      `" data-index="` +
      `${index}` +
      `" type="number" min="0" step="1" value="` +
      `${escape(value ?? '')}` +
      `" placeholder="Целое число">`
    );
  return (
    `<input data-bulk-value="` +
    `${side}` +
    `" data-index="` +
    `${index}` +
    `" value="` +
    `${escape(value ?? '')}` +
    `" maxlength="120" placeholder="Значение">`
  );
}

export function bulkRulesMarkup() {
  const options = BULK_FIELDS.map(([key, label]) => `<option value="${key}">${label}</option>`).join('');
  const rows = ui.bulkRules
    .map(
      (rule, index) =>
        `<div class="bulk-rule"><label><span>Если параметр</span><select data-bulk-` +
        `field="condition" data-index="` +
        `${index}` +
        `">` +
        `${options.replace(
          `value="` + `${rule.condition_field}` + `"`,
          `value="` + `${rule.condition_field}` + `" selected`,
        )}` +
        `</select></label><label><span>равен</span>` +
        `${bulkValueControl(rule.condition_field, rule.condition_value, 'condition', index)}` +
        `</label><label><span>Изменить параметр</span><select data-bulk-field="target" data-` +
        `index="` +
        `${index}` +
        `">` +
        `${options.replace(
          `value="` + `${rule.target_field}` + `"`,
          `value="` + `${rule.target_field}` + `" selected`,
        )}` +
        `</select></label><label><span>на значение</span>` +
        `${bulkValueControl(rule.target_field, rule.target_value, 'target', index)}` +
        `</label><button class="bulk-remove" data-bulk-remove="` +
        `${index}` +
        `" aria-label="Удалить правило">Удалить правило</button></div>`,
    )
    .join('');
  const preview = ui.bulkPreview
    ? `<div class="tool-result">` +
      `${ui.bulkPreview.rule_counts
        .map((n, i) => `Правило ` + `${i + 1}` + `: ` + `${n.toLocaleString('ru-RU')}`)
        .join(' · ')}` +
      `<br>Всего провинций: ` +
      `${ui.bulkPreview.total.toLocaleString('ru-RU')}` +
      `${ui.bulkPreview.conflict_count ? `<br>Конфликтов: ` + `${ui.bulkPreview.conflict_count}` : ''}` +
      `</div>`
    : '';
  return (
    `<div class="bulk-rules">` +
    `${rows}` +
    `</div><div class="bulk-actions"><button id="bulk-add">Добавить правило</button>` +
    `<button id="bulk-preview" ` +
    `${ui.bulkBusy ? 'disabled' : ''}` +
    `>Проверить охват</button><button id="bulk-apply" class="primary" ` +
    `${!ui.bulkPreview || !ui.bulkPreview.total || ui.bulkPreview.conflict_count || ui.bulkBusy ? 'disabled' : ''}` +
    `>Применить</button></div>` +
    `${preview}` +
    `<p class="hint">Применяются только сухопутные провинции в игровой области. ` +
    `Пересекающиеся правила с разными значениями будут остановлены.</p>`
  );
}

window.addEventListener('map:marker-location-selected', async e => {
  try {
    const marker = await api('admin/markers', {
      method: 'POST',
      body: JSON.stringify({...ui.pendingMarkerDraft, ...e.detail}),
    });
    emit('map:marker-created', marker);
    ui.pendingMarkerDraft = null;
    const form = $('marker-create-form');
    if (form) {
      form.reset();
      form.querySelector('button[type="submit"]').textContent = 'Указать точку на карте';
      form.querySelector('button[type="submit"]').disabled = false;
      $('cancel-marker-placement').hidden = true;
      $('marker-province').textContent = 'Заполните поля, затем укажите точку на карте.';
    }
    showStatus('Маркер создан в выбранной точке', 2500);
  } catch (error) {
    ui.pendingMarkerDraft = null;
    emit('map:place-marker', null);
    showStatus(error.message, 5000);
    const form = $('marker-create-form');
    if (form) {
      form.querySelector('button[type="submit"]').textContent = 'Указать точку на карте';
      form.querySelector('button[type="submit"]').disabled = false;
      $('cancel-marker-placement').hidden = true;
    }
  }
});

window.addEventListener('map:marker-created', e => {
  ui.mapMarkers.push(e.detail);
  if (ui.current === 'admin') updateMarkerAdminList($('marker-create-form')?.closest('.panel-group'));
});

window.addEventListener('map:marker-deleted', e => {
  ui.mapMarkers = ui.mapMarkers.filter(m => m.id !== e.detail);
  if (ui.current === 'admin') updateMarkerAdminList($('marker-create-form')?.closest('.panel-group'));
});
