// Мастерская: глобальные, колонизационные и предметные редакторы модификаторов.
import {
  instantModifiers,
  isInstantModifier,
  isResourceModifier,
  modifierTypes,
  resourceModifierPayload,
  resourceModifiers,
} from './modifier-catalog.js?v=registration-settings-20261210';
import {
  adminColonizationModifiersApi,
  adminGlobalModifiersApi,
  adminModifiersApi,
  instantModifierApi,
} from './supabase-api.js?v=population-losses-modular-20261220';
import {emit, escape, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export async function renderAdminGlobalModifiers(panel) {
  if (!panel) return;
  try {
    let [catalog, global] = await Promise.all([adminModifiersApi('snapshot'), adminGlobalModifiersApi('snapshot')]);
    const render = () => {
      const definitions = catalog.definitions || [],
        states = catalog.states || [],
        zones = global.zones || [];
      panel.innerHTML =
        `<h3>Глобальные модификаторы</h3><form class="admin-modifier-form"><div ` +
        `class="inline-actions"><label>Область действия <select name="target_kind"><option ` +
        `value="state_group">Группа государств</option><option value="trade_zone">Торговая ` +
        `зона</option></select></label><label data-group-field>Государства <select ` +
        `name="state_ids" multiple size="6">` +
        `${states
          .map(s => `<option value="` + `${Number(s.id)}` + `">` + `${escape(s.name)}` + `</option>`)
          .join('')}` +
        `</select></label><label data-zone-field hidden>Торговая зона <select ` +
        `name="trade_zone_id">` +
        `${zones.map(z => `<option value="` + `${Number(z.id)}` + `">` + `${escape(z.name)}` + `</option>`).join('')}` +
        `</select></label><label>Эффект <select name="definition_index">` +
        `${definitions
          .map(
            (d, i) =>
              `<option value="` + `${i}` + `">` + `${escape(d.effect)}` + ` · ` + `${escape(d.source)}` + `</option>`,
          )
          .join('')}` +
        `</select></label><label>Значение <input name="value" type="number" step="any" ` +
        `required></label><label>Источник <input name="source" maxlength="120" ` +
        `placeholder="Решение судьи"></label><label>Срок, ходов <input name="duration_turns" ` +
        `type="number" min="1" max="10000" step="1" placeholder="Постоянно"></label><button ` +
        `type="submit" class="primary">Назначить</button></div><p class="form-message" ` +
        `role="status"></p></form><h4>Назначения</h4><div class="table-scroll"><table ` +
        `class="state-data-table"><thead><tr><th>Область</th><th>Эффект</th><th>Значение</th>` +
        `<th>Источник</th><th>Срок</th><th></th></tr></thead><tbody>` +
        `${
          (global.assigned || [])
            .map(
              item =>
                `<tr><td>` +
                `${escape(item.target_name || '—')}` +
                `</td><td>` +
                `${escape(item.effect)}` +
                `</td><td>` +
                `${Number(item.value).toLocaleString('ru-RU')}` +
                ` ` +
                `${escape(item.unit)}` +
                `</td><td>` +
                `${escape(item.source)}` +
                `</td><td>` +
                `${item.remaining_turns === null ? 'Постоянный' : `${Number(item.remaining_turns)}` + ` ход.`}` +
                `</td><td><button type="button" data-remove-global="` +
                `${Number(item.id)}` +
                `">Удалить</button></td></tr>`,
            )
            .join('') || '<tr><td colspan="6">Назначений пока нет.</td></tr>'
        }` +
        `</tbody></table></div>`;
      const form = panel.querySelector('form'),
        kind = form.elements.target_kind,
        definition = form.elements.definition_index;
      const syncKind = () => {
        form.querySelector('[data-group-field]').hidden = kind.value !== 'state_group';
        form.querySelector('[data-zone-field]').hidden = kind.value !== 'trade_zone';
      };
      const syncValue = () => {
        const d = definitions[Number(definition.value)];
        form.elements.value.value = d ? (['%', 'п.п.'].includes(d.unit) ? Number(d.value) * 100 : d.value) : 0;
      };
      kind.onchange = syncKind;
      definition.onchange = syncValue;
      syncKind();
      syncValue();
      form.onsubmit = async event => {
        event.preventDefault();
        const button = form.querySelector('[type="submit"]'),
          status = form.querySelector('[role="status"]'),
          d = definitions[Number(definition.value)];
        button.disabled = true;
        try {
          const entered = Number(form.elements.value.value);
          await adminGlobalModifiersApi('assign', {
            target_kind: kind.value,
            state_ids: [...form.elements.state_ids.selectedOptions].map(option => Number(option.value)),
            trade_zone_id: kind.value === 'trade_zone' ? Number(form.elements.trade_zone_id.value) : null,
            definition_index: Number(definition.value),
            value: ['%', 'п.п.'].includes(d.unit) ? entered / 100 : entered,
            source: form.elements.source.value.trim(),
            duration_turns: form.elements.duration_turns.value ? Number(form.elements.duration_turns.value) : null,
          });
          global = await adminGlobalModifiersApi('snapshot');
          render();
          panel.querySelector('[role="status"]').textContent = 'Модификатор назначен.';
        } catch (error) {
          status.textContent = error.message;
          button.disabled = false;
        }
      };
      panel.querySelectorAll('[data-remove-global]').forEach(
        button =>
          (button.onclick = async () => {
            button.disabled = true;
            try {
              await adminGlobalModifiersApi('delete', {modifier_id: Number(button.dataset.removeGlobal)});
              global = await adminGlobalModifiersApi('snapshot');
              render();
            } catch (error) {
              showStatus(error.message, 5000);
              button.disabled = false;
            }
          }),
      );
    };
    render();
  } catch (error) {
    panel.innerHTML = `<h3>Глобальные модификаторы</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminColonizationModifiers(panel) {
  if (!panel) return;
  try {
    const snapshot = await adminColonizationModifiersApi('snapshot');
    panel.innerHTML =
      `<h3>Модификаторы колонизации</h3><p class="hint">Постоянный модификатор для ` +
      `выбранного государства при колонизации выбранной провинции.</p><form class="admin-` +
      `modifier-form"><div class="inline-actions"><label>Государство <select ` +
      `name="state_id" required>` +
      `${(snapshot.states || [])
        .map(s => `<option value="` + `${Number(s.id)}` + `">` + `${escape(s.name)}` + `</option>`)
        .join('')}` +
      `</select></label><label>Провинция <select name="province_id" required>` +
      `${(snapshot.provinces || [])
        .map(
          p =>
            `<option value="` +
            `${Number(p.id)}` +
            `">` +
            `${escape(p.name)}` +
            ` · ` +
            `${Number(p.id)}` +
            `</option>`,
        )
        .join('')}` +
      `</select></label><label>Модификатор куба <input name="value" type="number" min="-` +
      `1000" max="1000" step="1" required></label><label>Источник <input name="source" ` +
      `maxlength="120" required></label><button type="submit" class="primary">Назначить</` +
      `button></div><p class="form-message" role="status"></p></form><h4>Назначения</h4>` +
      `<div class="table-scroll"><table class="state-data-table"><thead><tr><th>Государство` +
      `</th><th>Провинция</th><th>Значение</th><th>Источник</th><th></th></tr></thead>` +
      `<tbody>` +
      `${
        (snapshot.assigned || [])
          .map(
            a =>
              `<tr><td>` +
              `${escape(a.state)}` +
              `</td><td>` +
              `${escape(a.province)}` +
              `</td><td>` +
              `${Number(a.value) > 0 ? '+' : ''}` +
              `${Number(a.value)}` +
              `</td><td>` +
              `${escape(a.source)}` +
              `</td><td><button type="button" data-colony-modifier-delete="` +
              `${Number(a.id)}` +
              `">Удалить</button></td></tr>`,
          )
          .join('') || '<tr><td colspan="5">Назначений пока нет.</td></tr>'
      }` +
      `</tbody></table></div>`;
    const form = panel.querySelector('form');
    form.onsubmit = async event => {
      event.preventDefault();
      const button = form.querySelector('[type=submit]'),
        message = form.querySelector('[role=status]');
      button.disabled = true;
      try {
        await adminColonizationModifiersApi('assign', {
          state_id: Number(form.elements.state_id.value),
          province_id: Number(form.elements.province_id.value),
          value: Number(form.elements.value.value),
          source: form.elements.source.value.trim(),
        });
        await renderAdminColonizationModifiers(panel);
      } catch (error) {
        message.textContent = error.message;
        button.disabled = false;
      }
    };
    panel.querySelectorAll('[data-colony-modifier-delete]').forEach(
      button =>
        (button.onclick = async () => {
          button.disabled = true;
          try {
            await adminColonizationModifiersApi('delete', {id: Number(button.dataset.colonyModifierDelete)});
            await renderAdminColonizationModifiers(panel);
          } catch (error) {
            showStatus(error.message, 5000);
            button.disabled = false;
          }
        }),
    );
  } catch (error) {
    panel.innerHTML = `<h3>Модификаторы колонизации</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminModifierEditor(panel) {
  if (!panel) return;
  const esc = escape;
  const shownValue = (value, unit) => (['%', 'п.п.'].includes(unit) ? Number(value) * 100 : Number(value));
  try {
    let snapshot = await adminModifiersApi('snapshot');
    const render = () => {
      const states = snapshot.states || [],
        provinces = snapshot.provinces || [],
        definitions = snapshot.definitions || [],
        assigned = snapshot.assigned || [];
      const availableModifiers = modifierTypes(definitions);
      panel.innerHTML =
        `<h3>Конструктор модификаторов</h3><p class="hint">Создавайте модификаторы для ` +
        `государства или отдельной провинции на заданное число ходов. Пустой срок означает ` +
        `постоянное действие. Положительное значение увеличивает показатель, отрицательное ` +
        `уменьшает.</p><form class="admin-modifier-form"><div class="inline-actions"><label>` +
        `Объект <select name="target_kind"><option value="state">Государство</option><option ` +
        `value="province">Провинция</option></select></label><label data-target-state-label>` +
        `Государство <select name="state_id">` +
        `${states.map(s => `<option value="` + `${Number(s.id)}` + `">` + `${esc(s.name)}` + `</option>`).join('')}` +
        `</select></label><label data-target-province-label hidden>Провинция <select ` +
        `name="province_id">` +
        `${provinces
          .map(
            p =>
              `<option value="` +
              `${Number(p.id)}` +
              `" data-state-id="` +
              `${Number(p.state_id)}` +
              `">` +
              `${esc(p.name)}` +
              ` · ` +
              `${esc(p.state_name)}` +
              `</option>`,
          )
          .join('')}` +
        `</select></label><label data-modifier-scope hidden>Область <select name="scope">` +
        `<option value="state">Общая</option><option value="capital">Столичная провинция</` +
        `option><option value="cities">Все города</option><option value="regions">Все регионы` +
        `</option><option value="race">Конкретная раса</option><option value="religion">` +
        `Конкретная религия</option><option value="marker">Конкретный порт</option></select>` +
        `</label><label data-modifier-group hidden>Объект <select name="group_id"></select></` +
        `label><label>Модификатор <select name="definition">` +
        `${availableModifiers
          .map(
            d => `<option value="` + `${d.index}` + `">` + `${esc(d.effect)}` + ` (` + `${esc(d.unit)}` + `)</option>`,
          )
          .join('')}` +
        `${resourceModifiers
          .map(d => `<option value="` + `${d.id}` + `">` + `${esc(d.label)}` + `</option>`)
          .join('')}` +
        `${instantModifiers
          .map(d => `<option value="` + `${d.id}` + `">` + `${esc(d.label)}` + `</option>`)
          .join('')}` +
        `</select></label><label data-modifier-estate hidden>Казна <select name="estate">` +
        `<option>Корона</option><option>Знать</option><option>Духовенство</option><option>` +
        `Горожане</option><option>Крестьяне</option></select></label><label>Значение <input ` +
        `name="value" type="number" step="any" required></label><label>Источник / реформа ` +
        `<input name="source" maxlength="120" placeholder="Например: Реформа армии"></label>` +
        `<label data-modifier-duration>Срок, ходов <input name="duration" type="number" ` +
        `min="1" max="10000" step="1" placeholder="Постоянно"></label><button type="submit" ` +
        `class="primary">Назначить</button></div><p class="form-message" data-modifier-` +
        `message role="status"></p></form><h4>Назначенные модификаторы</h4><div class="table-` +
        `scroll"><table class="state-data-table"><thead><tr><th>Объект</th><th>Модификатор</` +
        `th><th>Значение</th><th>Источник</th><th>Срок</th><th></th></tr></thead><tbody>` +
        `${
          assigned.length
            ? assigned
                .map(
                  item =>
                    `<tr><td>` +
                    `${esc(item.target_name)}` +
                    `</td><td>` +
                    `${esc(item.effect)}` +
                    `</td><td>` +
                    `${esc(shownValue(item.value, item.unit))}` +
                    ` ` +
                    `${esc(item.unit)}` +
                    `</td><td>` +
                    `${esc(item.source || 'Назначение администратора')}` +
                    `</td><td>` +
                    `${item.remaining_turns === null ? 'Постоянный' : `${Number(item.remaining_turns)}` + ` ход.`}` +
                    `</td><td><button type="button" data-delete-modifier="` +
                    `${Number(item.id)}` +
                    `">Удалить</button></td></tr>`,
                )
                .join('')
            : '<tr><td colspan="6" class="hint">Назначенных модификаторов нет.</td></tr>'
        }` +
        `</tbody></table></div>`;
      const form = panel.querySelector('form'),
        kind = form.elements.target_kind,
        stateSelect = form.elements.state_id,
        provinceSelect = form.elements.province_id,
        defSelect = form.elements.definition,
        valueInput = form.elements.value;
      const filterProvinces = () => {
        const stateId = stateSelect.value;
        [...provinceSelect.options].forEach(option => (option.hidden = option.dataset.stateId !== stateId));
        if (provinceSelect.selectedOptions[0]?.hidden)
          provinceSelect.value = [...provinceSelect.options].find(option => !option.hidden)?.value || '';
      };
      const sync = () => {
        const resource = isResourceModifier(defSelect.value),
          once = defSelect.value.startsWith('once_') || isInstantModifier(defSelect.value),
          def = definitions[Number(defSelect.value)],
          port = def?.key === 'port_upkeep',
          supportsScope =
            port ||
            isInstantModifier(defSelect.value) ||
            [
              'tax_efficiency',
              'population_growth',
              'population_growth_pp',
              'race_assimilation_turns',
              'religion_assimilation_turns',
              'control_modifier_pp',
              'development',
              'production',
              'recruit_growth',
              'recruit_limit',
              'trade_influence',
              'garrison_hire_cost',
              'garrison_upkeep',
              'garrison_limit',
              'garrison_limit_flat',
              'militia_coefficient',
            ].includes(def?.key);
        if (resource || port || (!supportsScope && def?.key !== 'fortification_upkeep')) kind.value = 'state';
        [...form.elements.scope.options].forEach(
          o => (o.hidden = port ? !['state', 'marker'].includes(o.value) : o.value === 'marker'),
        );
        if (form.elements.scope.selectedOptions[0]?.hidden) form.elements.scope.value = 'state';
        panel.querySelector('[data-modifier-scope]').hidden = resource || kind.value === 'province' || !supportsScope;
        if (resource || kind.value === 'province' || !supportsScope) form.elements.scope.value = 'state';
        const groupLayer =
          form.elements.scope.value === 'race'
            ? 'races'
            : form.elements.scope.value === 'religion'
              ? 'religions'
              : form.elements.scope.value === 'marker'
                ? 'marker'
                : null;
        panel.querySelector('[data-modifier-group]').hidden = !groupLayer;
        if (groupLayer) {
          const previous = form.elements.group_id.value,
            groupOptions =
              groupLayer === 'marker'
                ? (snapshot.ports || []).filter(c => Number(c.state_id) === Number(stateSelect.value))
                : ui.categories.filter(c => c.layer === groupLayer);
          form.elements.group_id.innerHTML = groupOptions
            .map(c => `<option value="${Number(c.id)}">${esc(c.name)}</option>`)
            .join('');
          if ([...form.elements.group_id.options].some(o => o.value === previous))
            form.elements.group_id.value = previous;
        }
        if (resource) kind.value = 'state';
        kind.disabled = resource || port || (!supportsScope && def?.key !== 'fortification_upkeep');
        panel.querySelector('[data-target-state-label]').hidden = false;
        panel.querySelector('[data-target-province-label]').hidden = kind.value !== 'province';
        panel.querySelector('[data-modifier-estate]').hidden = !defSelect.value.includes('_treasury_');
        panel.querySelector('[data-modifier-duration]').hidden = once;
        form.elements.duration.disabled = once;
        valueInput.step = resource || isInstantModifier(defSelect.value) ? '1' : 'any';
        filterProvinces();
      };
      kind.onchange = sync;
      stateSelect.onchange = sync;
      defSelect.onchange = sync;
      form.elements.scope.onchange = sync;
      sync();
      form.onsubmit = async event => {
        event.preventDefault();
        const message = form.querySelector('[data-modifier-message]'),
          button = form.querySelector('[type="submit"]'),
          def = definitions[Number(defSelect.value)],
          entered = Number(valueInput.value),
          storedValue = ['%', 'п.п.'].includes(def?.unit) ? entered / 100 : entered;
        button.disabled = true;
        try {
          if (isInstantModifier(defSelect.value)) {
            await instantModifierApi({
              state_id: Number(stateSelect.value),
              effect: defSelect.value.slice(8),
              scope: kind.value === 'province' ? 'province' : form.elements.scope.value,
              province_id: kind.value === 'province' ? Number(provinceSelect.value) : null,
              group_id: ['race', 'religion'].includes(form.elements.scope.value)
                ? Number(form.elements.group_id.value)
                : null,
              value: entered,
              source: form.elements.source.value.trim(),
            });
          } else
            await adminModifiersApi(
              isResourceModifier(defSelect.value) ? 'resource_assign' : 'assign',
              isResourceModifier(defSelect.value)
                ? {
                    state_id: Number(stateSelect.value),
                    ...resourceModifierPayload(defSelect.value, entered),
                    estate: form.elements.estate.value,
                    source: form.elements.source.value.trim(),
                    duration_turns:
                      form.elements.duration.disabled || !form.elements.duration.value
                        ? null
                        : Number(form.elements.duration.value),
                  }
                : {
                    target_kind: kind.value,
                    state_id: Number(stateSelect.value),
                    province_id: kind.value === 'province' ? Number(provinceSelect.value) : null,
                    scope: kind.value === 'province' ? 'province' : form.elements.scope.value,
                    group_id: ['race', 'religion'].includes(form.elements.scope.value)
                      ? Number(form.elements.group_id.value)
                      : null,
                    marker_id: form.elements.scope.value === 'marker' ? Number(form.elements.group_id.value) : null,
                    definition_index: Number(defSelect.value),
                    definition_key: def.key,
                    value: storedValue,
                    source: form.elements.source.value.trim(),
                    duration_turns: form.elements.duration.value ? Number(form.elements.duration.value) : null,
                  },
            );
          window.dispatchEvent(new Event('state:resources-changed'));
          emit('map:refresh');
          snapshot = await adminModifiersApi('snapshot');
          render();
          panel.querySelector('[data-modifier-message]').textContent = defSelect.value.startsWith('once_')
            ? 'Изменение применено.'
            : 'Модификатор назначен.';
        } catch (error) {
          message.textContent = error.message;
        } finally {
          if (button.isConnected) button.disabled = false;
        }
      };
      panel.querySelectorAll('[data-delete-modifier]').forEach(
        button =>
          (button.onclick = async () => {
            button.disabled = true;
            try {
              await adminModifiersApi('delete', {modifier_id: Number(button.dataset.deleteModifier)});
              snapshot = await adminModifiersApi('snapshot');
              render();
            } catch (error) {
              showStatus(error.message, 5000);
              button.disabled = false;
            }
          }),
      );
    };
    render();
  } catch (error) {
    panel.innerHTML = `<h3>Конструктор модификаторов</h3><p class="form-message">${esc(error.message)}</p>`;
  }
}
