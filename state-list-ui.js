// Список государств и оболочка страниц государства; открывает renderStateDetails.
import {renderStateDetails} from './state-ui.js?v=battle-icon-expiry-20261221';
import {PRINCIPLES} from './state-principles.js';
import {governmentFormPreviewApi} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {
  $,
  STATE_SECTIONS,
  api,
  emit,
  escape,
  showStatus,
  ui,
  uiActions,
} from './ui-core.js?v=battle-icon-expiry-20261221';

export function renderPlayerStateSection(host, tab, quiet = false) {
  if (!ui.user) {
    host.innerHTML = '<h3>Государство</h3><p class="hint">Войдите, чтобы открыть государственные данные.</p>';
    return;
  }
  if (!quiet) host.innerHTML = '<p class="hint">Загружаю государство…</p>';
  api('my/states')
    .then(async states => {
      if (!host.isConnected || ui.activeMenuSection !== tab) return;
      if (!states.length) {
        host.innerHTML =
          '<h3>Государство</h3><p class="hint">За вашим аккаунтом пока не закреплено ' +
          'государство. Администратор должен назначить его игроку.</p>';
        return;
      }
      const chosen =
        states.find(state => Number(ui.pendingStateNavigation?.stateId) === Number(state.id)) ||
        states.find(state => ui.user.state_ids?.includes(Number(state.id))) ||
        states[0];
      const indicators = tab === 'Экономика' ? null : await api(`my/states/${Number(chosen.id)}/indicators`);
      if (!host.isConnected || ui.activeMenuSection !== tab) return;
      const stateCategory = ui.categories.find(
        category => category.layer === 'states' && category.id === Number(chosen.id),
      );
      const crime = Number(indicators?.crime ?? chosen.crime ?? stateCategory?.crime ?? 0.2);
      const category = (layer, name) =>
        name ? {name, id: ui.categories.find(c => c.layer === layer && c.name === name)?.id} : null;
      const provinces = (chosen.provinces || []).map(p => ({
        ...ui.allProvinces.find(item => item.id === p.id),
        ...p,
        layers: {
          states: {...(indicators || {}), id: Number(chosen.id), name: chosen.name, crime},
          races: category('races', p.race),
          religions: category('religions', p.religion),
          resources: category('resources', p.resource),
        },
      }));
      provinces.push(
        ...ui.allProvinces.filter(
          p => p.kind === 'land' && p.occupation === chosen.name && !provinces.some(owned => owned.id === p.id),
        ),
      );
      if (ui.activeMenuSection === tab)
        renderStateDetails(
          host,
          {
            ...chosen,
            crime,
            corruption: indicators?.corruption ?? chosen.corruption ?? stateCategory?.corruption ?? 0.2,
          },
          tab,
          provinces,
          false,
          indicators,
        );
    })
    .catch(error => {
      if (host.isConnected && ui.activeMenuSection === tab)
        host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
    });
}

export async function renderStatesMenu(host) {
  host.innerHTML = '<p class="hint">Загружаю государства…</p>';
  try {
    ui.stateRows = await api('admin/states');
    if (!host.isConnected || ui.activeMenuSection !== 'Государства') return;
    ui.retroShellStateRows = ui.stateRows;
    const pending = ui.pendingStateNavigation;
    ui.pendingStateNavigation = null;
    const selected = pending || {stateId: ui.lastAdminStateId, tab: ui.lastAdminStateTab};
    let stateId = Number(selected.stateId);
    if (!stateId || !ui.stateRows.some(row => Number(row.id) === stateId))
      stateId = Number(ui.stateRows[0]?.id) || null;
    const tab = STATE_SECTIONS.includes(selected.tab) ? selected.tab : 'Статистика';
    renderStatesContent(host, stateId, tab);
    void uiActions.loadRetroShellStates();
  } catch (error) {
    if (host.isConnected && ui.activeMenuSection === 'Государства')
      host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

export function renderStatesContent(host, selectedId = null, tab = 'Статистика', create = false) {
  if (!host.isConnected) return;
  if (!create && !ui.stateRows.some(row => Number(row.id) === Number(selectedId)) && ui.stateRows.length)
    selectedId = ui.stateRows[0].id;
  const state = ui.stateRows.find(row => row.id === Number(selectedId));
  host.dataset.adminStateId = state ? String(state.id) : '';
  host.dataset.adminStateTab = tab;
  ui.lastAdminStateId = state?.id || null;
  ui.lastAdminStateTab = tab;
  let nextHash = uiActions.routeHash('Государства', ui.lastAdminStateId, tab);
  if (ui.pendingBattleId && tab === 'Военное дело')
    nextHash += `&battle=${Number(ui.pendingBattleId)}`;
  if (location.hash !== nextHash) history.pushState({section: 'Государства'}, '', nextHash);
  if (state && !create) {
    const local = ui.allProvinces.filter(
      p => p.kind === 'land' && (Number(p.layers?.states?.id) === state.id || p.occupation === state.name),
    );
    // Смена вкладки/государства всегда открывает страницу с начала.
    document.querySelector('#retro-main')?.scrollTo({top: 0, left: 0});
    $('app-page').scrollTop = 0;
    renderStateDetails(host, state, tab, local, true);
    return;
  }
  const pageTitle = $('page-heading')?.querySelector('h1');
  if (pageTitle) pageTitle.textContent = 'Государство';
  document.title = 'Государство — Sixième Terre';
  const principleFields = Object.entries({
    authority: 'Источник власти',
    structure: 'Структура владения',
    economy: 'Экономический уклад',
    military: 'Военная доктрина',
  })
    .map(
      ([key, label]) =>
        `<label class="field"><span>` +
        `${label}` +
        `</span><select name="` +
        `${key}` +
        `" required>` +
        `${PRINCIPLES[key]
          .map(value => `<option value="` + `${escape(value)}` + `">` + `${escape(value)}` + `</option>`)
          .join('')}` +
        `</select></label>`,
    )
    .join('');
  const stateCreateForm =
    `<form id="state-create-form" class="stack"><label class="field"><span>Название</` +
    `span><input name="name" maxlength="100" required></label><label class="field"><span>` +
    `Цвет</span><input name="color" type="color" value="#ac805d" required></label>` +
    `${principleFields}` +
    `<label class="field"><span>Официальная раса</span><select name="race_id" required>` +
    `${ui.categories
      .filter(c => c.layer === 'races')
      .map(c => `<option value="${c.id}">${escape(c.name)}</option>`)
      .join('')}` +
    `</select></label><label class="field"><span>Официальная религия</span><select ` +
    `name="religion_id" required>` +
    `${ui.categories
      .filter(c => c.layer === 'religions')
      .map(c => `<option value="${c.id}">${escape(c.name)}</option>`)
      .join('')}` +
    `</select></label><h4>Начальный правитель</h4><label class="field"><span>Имя</span>` +
    `<input name="ruler_name" maxlength="100" required></label><label class="field">` +
    `<span>Фамилия</span><input name="ruler_surname" maxlength="120" required></label>` +
    `<label class="field"><span>Пол</span><select name="ruler_gender"><option>Мужской</` +
    `option><option>Женский</option><option>Иной</option></select></label><label ` +
    `class="field"><span>Титул</span><input name="ruler_title" maxlength="100" required>` +
    `</label><label class="field"><span>Возраст (16–250)</span><input name="ruler_age" ` +
    `type="number" min="16" max="250" value="30" required></label><p id="state-form-` +
    `preview" class="hint"></p><p id="state-form-message" class="form-message" ` +
    `role="status"></p><button class="primary" type="submit">Создать государство</button>` +
    `</form>`;
  host.innerHTML =
    `<div class="state-menu stack"><div class="state-menu-heading"><h3>` +
    `${ui.stateRows.length ? 'Создать NPC государство' : 'Государства'}` +
    `</h3>` +
    `${state ? `<button id="state-create-cancel" type="button">← Назад к государству</button>` : ''}` +
    `</div>` +
    `${stateCreateForm}` +
    `</div>`;
  const form = host.querySelector('#state-create-form');
  if (!form) return;
  const cancel = host.querySelector('#state-create-cancel');
  if (cancel)
    cancel.onclick = () => {
      if (uiActions.confirmLeaveEdits()) renderStatesContent(host, state?.id || null, tab, false);
    };
  form.setAttribute('role', 'dialog');
  form.setAttribute('aria-label', 'Создать NPC государство');
  let previewRequest = 0;
  const updatePreview = async () => {
    const request = ++previewRequest,
      selection = Object.fromEntries(new FormData(form)),
      preview = host.querySelector('#state-form-preview'),
      submit = form.querySelector('[type=submit]');
    submit.disabled = true;
    preview.textContent = 'Определяю форму правления…';
    preview.classList.remove('invalid');
    try {
      const result = await governmentFormPreviewApi(selection);
      if (request !== previewRequest || !preview.isConnected) return;
      preview.textContent = result.valid ? `Форма правления: ${result.government_name}` : result.error;
      preview.classList.toggle('invalid', !result.valid);
      submit.disabled = !result.valid;
    } catch (error) {
      if (request !== previewRequest || !preview.isConnected) return;
      preview.textContent = error.message;
      preview.classList.add('invalid');
      submit.disabled = true;
    }
  };
  form.querySelectorAll('select').forEach(select => (select.onchange = updatePreview));
  updatePreview();
  form.onsubmit = async event => {
    event.preventDefault();
    const button = form.querySelector('[type=submit]');
    button.disabled = true;
    const payload = Object.fromEntries(new FormData(form));
    payload.race_id = Number(payload.race_id);
    payload.religion_id = Number(payload.religion_id);
    payload.ruler_age = Number(payload.ruler_age);
    try {
      const created = await api('admin/states', {method: 'POST', body: JSON.stringify(payload)});
      ui.stateRows.push(created);
      ui.categories.push({layer: 'states', id: created.id, name: created.name, color: created.color});
      ui.retroShellStateRows = ui.stateRows;
      renderStatesContent(host, created.id, 'Статистика', false);
      void uiActions.loadRetroShellStates();
      emit('map:refresh');
      showStatus('NPC государство создано', 3000);
    } catch (error) {
      host.querySelector('#state-form-message').textContent = error.message;
      button.disabled = false;
    }
  };
}
