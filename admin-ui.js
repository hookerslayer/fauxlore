// «Мастерская» администратора и судьи: анкеты, игроки, модификаторы,
// события, реестры и служебные редакторы.
import {
  renderAdminColonizationModifiers,
  renderAdminGlobalModifiers,
  renderAdminModifierEditor,
} from './admin-modifiers-ui.js?v=battle-icon-expiry-20261221';
import {
  renderAdminApplications,
  renderAdminUsers,
  renderJudgeAssignments,
  renderJudgeStatistics,
  renderRegistrationSettings,
  renderUnownedStates,
} from './admin-users-ui.js?v=battle-icon-expiry-20261221';
import {renderAdminRollback} from './admin-rollback-ui.js?v=battle-icon-expiry-20261221';
import {renderLocalEventAdmin} from './local-events.js?v=battle-icon-expiry-20261221';
import {togglePanel} from './map-ui.js?v=battle-icon-expiry-20261221';
import {renderMilitaryAdminQueue} from './military-ui.js?v=battle-icon-expiry-20261221';
import {renderNeutralForces} from './neutral-forces-ui.js?v=battle-icon-expiry-20261221';
import {
  adminMercenariesApi,
  adminModifiersApi,
  adminResourcesApi,
  judgeAssignmentsApi,
  militaryOrderApi,
  populationLossApi,
  armyLossApi,
} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {$, api, emit, escape, showStatus, ui, uiActions} from './ui-core.js?v=battle-icon-expiry-20261221';

export const MASTER_TABS_ADMIN = [
  ['applications', 'Анкеты'],
  ['players', 'Игроки'],
  ['modifiers', 'Модификаторы'],
  ['events', 'События'],
  ['military', 'Военное'],
  ['economy', 'Экономика'],
  ['losses', 'Потери'],
  ['traits', 'Трейты'],
  ['map', 'Карта'],
];

export const MASTER_TABS_JUDGE = [
  ['states', 'Мои государства'],
  ['losses', 'Потери'],
  ['modifiers', 'Модификаторы'],
  ['events', 'События'],
];

export async function ensureJudgeAccess() {
  if (!ui.user) return false;
  if (ui.user.role === 'admin') return true;
  if (ui.judgeAccessPromise) return ui.judgeAccessPromise;
  ui.judgeAccessPromise = (async () => {
    try {
      const snapshot = await adminModifiersApi('snapshot');
      ui.judgeStates = Array.isArray(snapshot?.states) ? snapshot.states : [];
    } catch {
      ui.judgeStates = [];
    }
    updateMasterEntry();
    return ui.judgeStates.length > 0;
  })();
  return ui.judgeAccessPromise;
}

export function updateMasterEntry() {
  const entry = $('header-master');
  if (entry) entry.hidden = !(ui.user && (ui.user.role === 'admin' || ui.judgeStates.length));
}

export function renderMasterTab(container, tab) {
  if (!container) return;
  if (tab === 'applications') {
    container.innerHTML =
      '<section class="application-panel" data-registration-settings></section><section ' +
      'data-master-applications></section>';
    void renderRegistrationSettings(container.querySelector('[data-registration-settings]'));
    void renderAdminApplications(container.querySelector('[data-master-applications]'));
    return;
  }
  if (tab === 'states') {
    container.innerHTML = '<section class="application-panel" data-master-states></section>';
    void renderJudgeStatistics(container.querySelector('[data-master-states]'));
    return;
  }
  if (tab === 'players') {
    container.innerHTML =
      '<section class="application-panel" data-master-users><h3>Пользователи и государства' +
      '</h3><p class="hint">Загружаю…</p></section><section class="application-panel" data-' +
      'master-unowned><h3>Государства без игрока</h3><p class="hint">Загружаю…</p></' +
      'section><section class="application-panel" data-master-judges><h3>Судьи</h3><p ' +
      'class="hint">Загружаю…</p></section>';
    const usersPanel = container.querySelector('[data-master-users]'),
      unownedPanel = container.querySelector('[data-master-unowned]'),
      judgesPanel = container.querySelector('[data-master-judges]');
    const snapshot = judgeAssignmentsApi('snapshot');
    const refreshStates = () => {
      void renderAdminUsers(usersPanel);
      void renderUnownedStates(unownedPanel);
    };
    void renderAdminUsers(usersPanel, snapshot, refreshStates);
    void renderUnownedStates(unownedPanel, refreshStates);
    void renderJudgeAssignments(judgesPanel, snapshot);
    return;
  }
  if (tab === 'modifiers') {
    if (ui.user?.role !== 'admin') {
      container.innerHTML = '<section class="application-panel" data-master-constructor></section>';
      void renderAdminModifierEditor(container.querySelector('[data-master-constructor]'));
      return;
    }
    container.innerHTML =
      '<section class="application-panel" data-master-constructor></section><section ' +
      'class="application-panel" data-master-global></section><section class="application-' +
      'panel" data-master-colonization></section>';
    void renderAdminModifierEditor(container.querySelector('[data-master-constructor]'));
    void renderAdminGlobalModifiers(container.querySelector('[data-master-global]'));
    void renderAdminColonizationModifiers(container.querySelector('[data-master-colonization]'));
    return;
  }
  if (tab === 'events') {
    container.innerHTML = '<section class="application-panel" data-master-events></section>';
    void renderLocalEventAdmin(container.querySelector('[data-master-events]'));
    return;
  }
  if (tab === 'military') {
    container.innerHTML =
      '<div data-master-decisions></div><section class="application-panel" data-master-' +
      'orders></section><section class="application-panel" data-master-mercenaries></' +
      'section><section class="application-panel" data-master-neutral></section><section ' +
      'class="application-panel" data-master-sieges></section>';
    void renderMilitaryAdminQueue(container.querySelector('[data-master-decisions]'), {
      notify: message => showStatus(message, 4000),
    });
    void renderAdminMilitaryOrders(container.querySelector('[data-master-orders]'));
    void renderAdminMercenaries(container.querySelector('[data-master-mercenaries]'));
    void renderNeutralForces(container.querySelector('[data-master-neutral]'));
    void renderAdminSieges(container.querySelector('[data-master-sieges]'));
    return;
  }
  if (tab === 'economy') {
    container.innerHTML =
      '<section class="application-panel" data-master-economy></section><section ' +
      'class="application-panel" data-master-development-limit></section>';
    void renderAdminResourceEditor(container.querySelector('[data-master-economy]'));
    void renderAdminDevelopmentLimit(container.querySelector('[data-master-development-limit]'));
    return;
  }
  if (tab === 'losses') {
    container.innerHTML = '<section class="application-panel" data-master-losses></section>';
    void renderAdminPopulationLosses(container.querySelector('[data-master-losses]'));
    return;
  }
  if (tab === 'traits') {
    container.innerHTML = '<section class="application-panel" data-master-traits></section>';
    void renderAdminTraits(container.querySelector('[data-master-traits]'));
    return;
  }
  if (tab === 'map') {
    container.innerHTML =
      '<section class="application-panel"><h3>Редактор карты</h3><p class="hint">Рисование ' +
      'провинций, маркеры и цвета остаются на карте, чтобы не терять контекст.</p><button ' +
      'type="button" id="master-open-map">Открыть карту и редактор</button></section>' +
      '<section class="application-panel" data-master-rollback></section>';
    container.querySelector('#master-open-map').onclick = () => {
      uiActions.showMap();
      setTimeout(() => {
        if (!$('panel-admin').hidden) togglePanel('admin');
      }, 60);
    };
    void renderAdminRollback(container.querySelector('[data-master-rollback]'));
  }
}

export async function renderAdminTraits(host) {
  if (!host) return;
  host.innerHTML = '<h3>Трейты</h3><p class="hint">Загружаю…</p>';
  let traits = [];
  try {
    traits = await api('admin/traits');
  } catch (error) {
    host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
    return;
  }
  const rows = traits
    .map(
      trait =>
        `<tr><td><strong>` +
        `${escape(trait.name)}` +
        `</strong><br><small>` +
        `${escape(trait.key)}` +
        `</small></td><td>` +
        `${trait.category === 'genetic' ? 'Генетический' : 'Личностный'}` +
        `${trait.is_dangerous ? ' · опасный' : ''}` +
        `${trait.is_harmful ? ' · вредный' : ''}` +
        `</td><td>` +
        `${(Number(trait.generation_chance) * 100).toFixed(1)}` +
        `%</td><td>` +
        `${(Number(trait.inherit_chance_one) * 100).toFixed(0)}` +
        `% / ` +
        `${(Number(trait.inherit_chance_both) * 100).toFixed(0)}` +
        `%</td><td>` +
        `${(trait.effects || []).map(e => `${escape(e.label || e.key)}` + `: ` + `${e.value}`).join('; ') || '—'}` +
        `</td><td>` +
        `${trait.active ? 'Да' : 'Нет'}` +
        `</td><td><button type="button" data-trait-edit="` +
        `${escape(trait.key)}` +
        `">Изменить</button> <button type="button" class="danger-button" data-trait-delete="` +
        `${escape(trait.key)}` +
        `">Удалить</button></td></tr>`,
    )
    .join('');
  host.innerHTML =
    `<h3>Трейты</h3><p class="hint">Каталог трейтов персонажей: генетические наследуются ` +
    `при рождении, личностные появляются каждые 10 лет.</p><div class="table-scroll">` +
    `<table class="state-data-table"><thead><tr><th>Название</th><th>Тип</th><th>` +
    `Появление</th><th>Наследование (1 родитель / оба)</th><th>Эффекты</th><th>Активен</` +
    `th><th></th></tr></thead><tbody>` +
    `${rows || '<tr><td colspan="7">Трейтов пока нет.</td></tr>'}` +
    `</tbody></table></div><button type="button" id="trait-new" class="primary">Новый ` +
    `трейт</button><section data-trait-editor></section>`;
  const editorHost = host.querySelector('[data-trait-editor]');
  const openEditor = trait => {
    const isNew = !trait;
    const data = trait || {
      key: '',
      name: '',
      description: '',
      category: 'genetic',
      is_dangerous: false,
      is_harmful: false,
      generation_chance: 0,
      inherit_chance_one: 0,
      inherit_chance_both: 0,
      effects: [],
      incompatible: [],
      active: true,
      sort_order: 100,
    };
    editorHost.innerHTML =
      `<form class="application-panel stack"><h4>` +
      `${isNew ? 'Новый трейт' : 'Трейт «' + escape(data.name) + '»'}` +
      `</h4><label class="field"><span>Ключ (латиница)</span><input name="key" ` +
      `maxlength="50" required value="` +
      `${escape(data.key)}` +
      `" ` +
      `${isNew ? '' : 'readonly'}` +
      `></label><label class="field"><span>Название</span><input name="name" ` +
      `maxlength="100" required value="` +
      `${escape(data.name)}` +
      `"></label><label class="field"><span>Описание</span><textarea name="description" ` +
      `rows="2" maxlength="500">` +
      `${escape(data.description || '')}` +
      `</textarea></label><label class="field"><span>Категория</span><select ` +
      `name="category"><option value="genetic" ` +
      `${data.category === 'genetic' ? 'selected' : ''}` +
      `>Генетический</option><option value="personality" ` +
      `${data.category === 'personality' ? 'selected' : ''}` +
      `>Личностный</option></select></label><div class="editor-grid"><label class="field">` +
      `<span>Шанс при рождении, %</span><input name="generation_chance" type="number" ` +
      `min="0" max="100" step="0.1" value="` +
      `${(Number(data.generation_chance) * 100).toFixed(1)}` +
      `"></label><label class="field"><span>Наследование от одного, %</span><input ` +
      `name="inherit_chance_one" type="number" min="0" max="100" step="1" value="` +
      `${(Number(data.inherit_chance_one) * 100).toFixed(0)}` +
      `"></label><label class="field"><span>Наследование от обоих, %</span><input ` +
      `name="inherit_chance_both" type="number" min="0" max="100" step="1" value="` +
      `${(Number(data.inherit_chance_both) * 100).toFixed(0)}` +
      `"></label><label class="field"><span>Порядок</span><input name="sort_order" ` +
      `type="number" step="1" value="` +
      `${Number(data.sort_order ?? 100)}` +
      `"></label></div><div class="check-grid"><label><input type="checkbox" ` +
      `name="is_dangerous" ` +
      `${data.is_dangerous ? 'checked' : ''}` +
      `> Опасный</label><label><input type="checkbox" name="is_harmful" ` +
      `${data.is_harmful ? 'checked' : ''}` +
      `> Вредный</label><label><input type="checkbox" name="active" ` +
      `${data.active ? 'checked' : ''}` +
      `> Активен</label></div><label class="field"><span>Несовместимые ключи (через ` +
      `запятую)</span><input name="incompatible" value="` +
      `${escape((data.incompatible || []).join(', '))}` +
      `"></label><label class="field"><span>Эффекты (JSON: key, value, label, unit)</span>` +
      `<textarea name="effects" rows="6">` +
      `${escape(JSON.stringify(data.effects || [], null, 2))}` +
      `</textarea></label><div class="inline-actions"><button type="submit" ` +
      `class="primary">Сохранить</button><button type="button" data-trait-cancel>Отмена</` +
      `button></div><p class="form-message" role="status"></p></form>`;
    const form = editorHost.querySelector('form');
    form.querySelector('[data-trait-cancel]').onclick = () => {
      editorHost.innerHTML = '';
    };
    form.onsubmit = async event => {
      event.preventDefault();
      const message = form.querySelector('[role="status"]'),
        button = form.querySelector('[type="submit"]');
      let effects;
      try {
        effects = JSON.parse(form.elements.effects.value || '[]');
      } catch {
        message.textContent = 'Эффекты должны быть корректным JSON-массивом';
        return;
      }
      const body = {
        key: form.elements.key.value.trim(),
        name: form.elements.name.value.trim(),
        description: form.elements.description.value.trim(),
        category: form.elements.category.value,
        is_dangerous: form.elements.is_dangerous.checked,
        is_harmful: form.elements.is_harmful.checked,
        generation_chance: Number(form.elements.generation_chance.value) / 100,
        inherit_chance_one: Number(form.elements.inherit_chance_one.value) / 100,
        inherit_chance_both: Number(form.elements.inherit_chance_both.value) / 100,
        sort_order: Number(form.elements.sort_order.value),
        incompatible: form.elements.incompatible.value
          .split(',')
          .map(v => v.trim())
          .filter(Boolean),
        effects,
        active: form.elements.active.checked,
      };
      button.disabled = true;
      message.textContent = '';
      try {
        await api('admin/traits', {method: 'POST', body: JSON.stringify(body)});
        showStatus('Трейт сохранён', 3000);
        await renderAdminTraits(host);
      } catch (error) {
        message.textContent = error.message;
        button.disabled = false;
      }
    };
  };
  host.querySelector('#trait-new').onclick = () => openEditor(null);
  host.querySelectorAll('[data-trait-edit]').forEach(
    button =>
      (button.onclick = () => {
        const trait = traits.find(item => item.key === button.dataset.traitEdit);
        if (trait) openEditor(trait);
      }),
  );
  host.querySelectorAll('[data-trait-delete]').forEach(
    button =>
      (button.onclick = async () => {
        const key = button.dataset.traitDelete;
        if (!confirm(`Удалить трейт «${key}»? Он исчезнет у всех персонажей.`)) return;
        button.disabled = true;
        try {
          await api(`admin/traits/${encodeURIComponent(key)}`, {method: 'DELETE'});
          showStatus('Трейт удалён', 3000);
          await renderAdminTraits(host);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
  );
}

export async function renderAdminSieges(host) {
  if (!host) return;
  try {
    const [list, lock] = await Promise.all([api('my/sieges'), api('my/sieges/lock').catch(() => ({locked: false}))]);
    const rows = (list || [])
      .map(
        siege =>
          `<tr><td>ID ` +
          `${Number(siege.id)}` +
          `</td><td>Провинция ` +
          `${Number(siege.province_id)}` +
          `</td><td>` +
          `${Number(siege.month_index)}` +
          `/12</td><td>` +
          `${Number(siege.attack_morale).toFixed(0)}` +
          `% / ` +
          `${Number(siege.defense_morale).toFixed(0)}` +
          `%</td><td>` +
          `${escape(siege.status)}` +
          `</td><td><button type="button" data-siege-approve="` +
          `${Number(siege.id)}` +
          `">Утвердить</button></td></tr>`,
      )
      .join('');
    host.innerHTML =
      `<h3>Осады</h3>` +
      `${
        rows
          ? `<div class="table-scroll"><table class="state-data-table"><thead><tr><th>Осада</th>` +
            `<th>Провинция</th><th>Месяц</th><th>БД</th><th>Статус</th><th></th></tr></thead>` +
            `<tbody>` +
            `${rows}` +
            `</tbody></table></div>`
          : '<p class="hint">Активных осад нет.</p>'
      }`;
    host.querySelectorAll('[data-siege-approve]').forEach(
      button =>
        (button.onclick = async () => {
          button.disabled = true;
          try {
            await api(`admin/sieges/${Number(button.dataset.siegeApprove)}/approve`, {method: 'POST', body: '{}'});
            showStatus('Месяц утверждён', 3000);
            await renderAdminSieges(host);
          } catch (error) {
            showStatus(error.message, 6000);
            button.disabled = false;
          }
        }),
    );
  } catch (error) {
    host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderMasterPage(host, requestedTab = ui.masterTab) {
  const admin = ui.user?.role === 'admin';
  const allowed = admin || (await ensureJudgeAccess());
  if (!allowed || !host.isConnected) {
    if (!host.isConnected) return;
    host.innerHTML =
      '<div class="empty-page"><span class="badge">ДОСТУП</span><h2>Мастерская</h2><p>' +
      'Раздел доступен администратору и судье.</p><button type="button" id="master-login">' +
      'Открыть профиль</button></div>';
    host.querySelector('#master-login').onclick = () =>
      ui.user ? uiActions.renderMenu('Профиль') : uiActions.renderAuth();
    return;
  }
  const tabs = admin ? MASTER_TABS_ADMIN : MASTER_TABS_JUDGE;
  const valid = tabs.some(([key]) => key === requestedTab) ? requestedTab : tabs[0][0];
  ui.masterTab = valid;
  host.innerHTML =
    `<div class="master-page stack"><nav class="master-tabs" aria-label="Разделы ` +
    `мастерской">` +
    `${tabs
      .map(
        ([key, label]) =>
          `<button type="button" data-master-tab="` +
          `${key}` +
          `" class="` +
          `${key === valid ? 'active' : ''}` +
          `" ` +
          `${key === valid ? 'aria-current="page"' : ''}` +
          `>` +
          `${label}` +
          `</button>`,
      )
      .join('')}` +
    `</nav><label class="master-tab-picker"><span>Раздел мастерской</span><select>` +
    `${tabs
      .map(
        ([key, label]) =>
          `<option value="` + `${key}` + `" ` + `${key === valid ? 'selected' : ''}` + `>` + `${label}` + `</option>`,
      )
      .join('')}` +
    `</select></label><div class="master-content stack" data-master-content></div></div>`;
  const content = host.querySelector('[data-master-content]');
  const tabsEl = host.querySelector('.master-tabs');
  const picker = host.querySelector('.master-tab-picker select');
  const setActive = tab => {
    tabsEl.querySelectorAll('[data-master-tab]').forEach(button => {
      const active = button.dataset.masterTab === tab;
      button.classList.toggle('active', active);
      if (active) button.setAttribute('aria-current', 'page');
      else button.removeAttribute('aria-current');
    });
    picker.value = tab;
  };
  const activate = (tab, writeHistory = true) => {
    if (!tabs.some(([key]) => key === tab)) return;
    ui.masterTab = tab;
    setActive(tab);
    if (writeHistory)
      history.replaceState({section: 'Мастерская', tab}, '', uiActions.routeHash('Мастерская', null, tab));
    content.replaceChildren();
    renderMasterTab(content, tab);
    uiActions.updateRetroShellChrome();
  };
  tabsEl.querySelectorAll('[data-master-tab]').forEach(
    button =>
      (button.onclick = () => {
        if (uiActions.confirmLeaveEdits()) activate(button.dataset.masterTab);
      }),
  );
  picker.onchange = () => {
    if (uiActions.confirmLeaveEdits()) activate(picker.value);
    else picker.value = ui.masterTab;
  };
  activate(valid);
}

export async function renderAdminMercenaries(panel) {
  if (!panel) return;
  try {
    const data = await adminMercenariesApi('snapshot');
    if (!panel.isConnected) return;
    const options = data.catalog.map(u => `<option value="${Number(u.id)}">${escape(u.name)}</option>`).join('');
    panel.innerHTML =
      `<h3>Наёмники</h3><div class="table-scroll"><table class="state-data-table"><thead>` +
      `<tr><th>Группа</th><th>Город</th><th>Лидер</th><th>Состав</th><th>Цена за ход</th>` +
      `<th>Наниматель</th><th></th></tr></thead><tbody>` +
      `${
        data.groups
          .map(
            g =>
              `<tr><td>` +
              `${escape(g.name)}` +
              `</td><td>` +
              `${escape(g.city_name)}` +
              `</td><td>` +
              `${escape(g.leader_name)}` +
              ` · ` +
              `${escape(g.leader_skills?.description || '—')}` +
              `</td><td>` +
              `${(g.composition || [])
                .map(
                  x =>
                    `${escape(data.catalog.find(u => Number(u.id) === Number(x.unit_id))?.name || x.unit_id)}` +
                    ` × ` +
                    `${Number(x.quantity).toLocaleString('ru-RU')}`,
                )
                .join(', ')}` +
              `</td><td>` +
              `${Number(g.price).toLocaleString('ru-RU')}` +
              ` G</td><td>` +
              `${escape(g.hired_by || 'Не нанята')}` +
              `</td><td><button type="button" class="danger-button" data-delete-mercenary="` +
              `${Number(g.id)}` +
              `" data-hired="` +
              `${g.hired_by ? 'yes' : 'no'}` +
              `">Удалить</button></td></tr>`,
          )
          .join('') || '<tr><td colspan="7">Групп пока нет.</td></tr>'
      }` +
      `</tbody></table></div><h4>Конструктор наёмников</h4><form class="stack" data-admin-` +
      `mercenary-form><label class="field"><span>Название группы</span><input name="name" ` +
      `required minlength="2" maxlength="100"></label><label class="field"><span>Лидер</` +
      `span><input name="leader_name" required minlength="2" maxlength="100"></label>` +
      `<label class="field"><span>Навыки лидера</span><input name="leader_skills" ` +
      `placeholder="Натиск 2, Огонь 1"></label><label class="field"><span>Город базирования` +
      `</span><select name="city_province_id" required>` +
      `${data.cities
        .map(city => `<option value="` + `${Number(city.id)}` + `">` + `${escape(city.name)}` + `</option>`)
        .join('')}` +
      `</select></label><div data-mercenary-units><div class="inline-actions" data-` +
      `mercenary-unit><select aria-label="Тип войск">` +
      `${options}` +
      `</select><input aria-label="Количество" type="number" min="1" value="100" required>` +
      `</div></div><button type="button" data-add-mercenary-unit>+ Ещё тип войск</button>` +
      `<label class="field"><span>Цена</span><input name="price" type="number" min="0" ` +
      `step="0.01" value="1000" required></label><button type="submit">Создать группу</` +
      `button><p class="form-message" role="status"></p></form>`;
    const form = panel.querySelector('form'),
      units = panel.querySelector('[data-mercenary-units]');
    panel.querySelector('[data-add-mercenary-unit]').onclick = () => {
      const row = document.createElement('div');
      row.className = 'inline-actions';
      row.dataset.mercenaryUnit = '';
      row.innerHTML =
        `<select aria-label="Тип войск">` +
        `${options}` +
        `</select><input aria-label="Количество" type="number" min="1" value="100" required>` +
        `<button type="button" aria-label="Удалить строку">×</button>`;
      row.querySelector('button').onclick = () => row.remove();
      units.append(row);
    };
    form.onsubmit = async event => {
      event.preventDefault();
      const body = new FormData(form),
        totals = new Map();
      for (const row of units.querySelectorAll('[data-mercenary-unit]')) {
        const id = Number(row.querySelector('select').value),
          quantity = Number(row.querySelector('input').value);
        totals.set(id, (totals.get(id) || 0) + quantity);
      }
      const button = form.querySelector('[type=submit]');
      button.disabled = true;
      try {
        await adminMercenariesApi('create', {
          name: body.get('name'),
          leader_name: body.get('leader_name'),
          leader_skills: {description: body.get('leader_skills')},
          city_province_id: Number(body.get('city_province_id')),
          composition: [...totals].map(([unit_id, quantity]) => ({unit_id, quantity})),
          price: Number(body.get('price')),
        });
        await renderAdminMercenaries(panel);
      } catch (error) {
        button.disabled = false;
        form.querySelector('[role=status]').textContent = error.message;
      }
    };
    panel.querySelectorAll('[data-delete-mercenary]').forEach(
      button =>
        (button.onclick = async () => {
          if (
            !confirm(
              button.dataset.hired === 'yes'
                ? 'Удалить группу и распустить нанятое формирование?'
                : 'Удалить группу наёмников?',
            )
          )
            return;
          button.disabled = true;
          try {
            await adminMercenariesApi('delete', {group_id: Number(button.dataset.deleteMercenary)});
            emit('map:refresh');
            await renderAdminMercenaries(panel);
          } catch (error) {
            button.disabled = false;
            showStatus(error.message, 5000);
          }
        }),
    );
  } catch (error) {
    if (panel.isConnected) panel.innerHTML = `<h3>Наёмники</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminResourceEditor(panel) {
  if (!panel) return;
  try {
    let states = await adminResourcesApi('snapshot');
    const resourceLabels = {treasury: 'Казна', prestige: 'Престиж', recruits: 'Рекруты'};
    panel.innerHTML =
      `<h3>Ресурсы государств</h3><p class="hint">Корректировка Казны руководящего центра, ` +
      `Престижа и Рекрутов.</p><form class="admin-resource-form"><div class="table-scroll">` +
      `<table class="state-data-table"><thead><tr><th>Государство</th><th>Параметр</th><th>` +
      `Знак</th><th>Изменение</th><th>Текущее значение</th><th></th></tr></thead><tbody>` +
      `<tr><td><select name="state_id" required>` +
      `${states.map(s => `<option value="` + `${Number(s.id)}` + `">` + `${escape(s.name)}` + `</option>`).join('')}` +
      `</select></td><td><select name="resource"><option value="treasury">Казна</option>` +
      `<option value="prestige">Престиж</option><option value="recruits">Рекруты</option></` +
      `select></td><td><select name="sign" aria-label="Знак изменения"><option value="1">+` +
      `</option><option value="-1">−</option></select></td><td><input name="amount" ` +
      `type="number" min="1" max="1000000000" step="1" value="1" required aria-` +
      `label="Величина изменения"></td><td><strong data-current-resource></strong></td><td>` +
      `<button type="submit" class="primary">Применить</button></td></tr></tbody></table></` +
      `div><p class="form-message" data-resource-message role="status"></p></form>`;
    const form = panel.querySelector('form'),
      current = panel.querySelector('[data-current-resource]'),
      message = panel.querySelector('[data-resource-message]');
    const getSelected = () => states.find(s => Number(s.id) === Number(form.elements.state_id.value));
    const updateCurrent = () => {
      const state = getSelected(),
        key = form.elements.resource.value,
        value = Number(state?.[key] || 0);
      current.textContent =
        `${value.toLocaleString('ru-RU')}` + `${key === 'treasury' ? ' G' : key === 'prestige' ? ' ОП' : ' чел.'}`;
    };
    form.elements.state_id.addEventListener('change', updateCurrent);
    form.elements.resource.addEventListener('change', updateCurrent);
    updateCurrent();
    form.addEventListener('submit', async event => {
      event.preventDefault();
      const submit = form.querySelector('[type="submit"]');
      submit.disabled = true;
      message.textContent = '';
      try {
        const delta = Number(form.elements.sign.value) * Number(form.elements.amount.value);
        const updated = await adminResourcesApi(
          'adjust',
          Number(form.elements.state_id.value),
          form.elements.resource.value,
          delta,
        );
        states = states.map(state => (Number(state.id) === Number(updated.id) ? updated : state));
        updateCurrent();
        message.textContent =
          `${updated.name}` +
          `: ` +
          `${resourceLabels[form.elements.resource.value]}` +
          ` ` +
          `${delta > 0 ? 'увеличен' : 'уменьшен'}` +
          ` на ` +
          `${Math.abs(delta).toLocaleString('ru-RU')}` +
          `.`;
        window.dispatchEvent(new Event('state:resources-changed'));
        window.dispatchEvent(new Event('map:refresh'));
      } catch (error) {
        message.textContent = error.message;
      } finally {
        submit.disabled = false;
      }
    });
  } catch (error) {
    panel.innerHTML = `<h3>Ресурсы государств</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminPopulationLosses(panel) {
  if (!panel) return;
  try {
    let states = await populationLossApi('snapshot');
    if (!panel.isConnected) return;
    if (!Array.isArray(states) || !states.length) {
      panel.innerHTML = '<h3>Потери</h3><p class="hint">Нет государств, доступных для изменения.</p>';
      return;
    }
    panel.innerHTML =
      `<h3>Потери</h3><p class="hint">Списание людских потерь. Без выбранной армии ` +
      `списывается только население государства. Если выбрана сухопутная армия, потери ` +
      `вычитаются из её пехоты и кавалерии, а затем тем же способом — из населения.</p>` +
      `<form class="admin-population-loss-form"><div class="inline-actions"><label>Государство ` +
      `<select name="state_id" required>` +
      `${states.map(s => `<option value="${Number(s.id)}">${escape(s.name)}</option>`).join('')}` +
      `</select></label><label>Армия <select name="formation_id" aria-label="Армия государства">` +
      `<option value="">Без привязки к армии — общие потери населения</option></select></label>` +
      `<label>Размер потерь, чел. <input name="amount" type="number" min="1" ` +
      `step="1" required aria-label="Размер потерь"></label><button type="submit" class="primary">` +
      `Применить</button></div><p class="hint">Текущее население: <strong ` +
      `data-current-population></strong></p><p class="hint" data-army-note></p>` +
      `<p class="form-message" role="status"></p></form>`;
    const form = panel.querySelector('form'),
      select = form.elements.state_id,
      armySelect = form.elements.formation_id,
      amount = form.elements.amount,
      current = panel.querySelector('[data-current-population]'),
      armyNote = panel.querySelector('[data-army-note]'),
      message = form.querySelector('[role="status"]'),
      submit = form.querySelector('[type="submit"]');
    let armies = [],
      armyRequest = 0,
      armiesLoading = false;
    const getSelected = () => states.find(s => Number(s.id) === Number(select.value));
    const getSelectedArmy = () => armies.find(a => Number(a.id) === Number(armySelect.value));
    const updateCurrent = () => {
      const population = Number(getSelected()?.population || 0);
      const army = getSelectedArmy();
      current.textContent = population.toLocaleString('ru-RU');
      const limit = army ? Number(army.eligible_count || 0) : population;
      amount.max = String(Math.max(0, limit));
      amount.disabled = armiesLoading || limit <= 0;
      submit.disabled = armiesLoading || limit <= 0;
      if (armiesLoading) armyNote.textContent = 'Загружаю армии государства…';
      else if (army)
        armyNote.textContent =
          `Выбрана армия: ${army.name}. Доступно к потерям: ${limit.toLocaleString('ru-RU')} ` +
          `чел. (пехота и кавалерия).`;
      else armyNote.textContent = 'Армия не выбрана — будет списано только население государства.';
    };
    const rebuildArmies = () => {
      const previous = Number(armySelect.value) || 0;
      armySelect.innerHTML =
        '<option value="">Без привязки к армии — общие потери населения</option>' +
        armies
          .map(army => {
            const eligible = Number(army.eligible_count || 0),
              blocked = eligible <= 0 || Boolean(army.in_pending_battle),
              suffix = army.in_pending_battle
                ? ' — в бою, дождитесь расчёта'
                : eligible <= 0
                  ? ' — нет пехоты и кавалерии'
                  : ` — ${eligible.toLocaleString('ru-RU')} чел.`;
            return (
              `<option value="${Number(army.id)}"` +
              `${blocked ? ' disabled' : ''}>${escape(army.name)}${escape(suffix)}</option>`
            );
          })
          .join('');
      const canKeep = armies.some(
        army =>
          Number(army.id) === previous && !army.in_pending_battle && Number(army.eligible_count || 0) > 0,
      );
      armySelect.value = canKeep ? String(previous) : '';
      updateCurrent();
    };
    const loadArmies = async () => {
      const stateId = Number(select.value),
        token = ++armyRequest;
      armies = [];
      armiesLoading = true;
      rebuildArmies();
      try {
        const data = await armyLossApi('armies', stateId);
        if (token !== armyRequest || !panel.isConnected) return;
        armies = Array.isArray(data?.armies) ? data.armies : [];
      } catch (error) {
        if (token !== armyRequest || !panel.isConnected) return;
        armies = [];
        message.textContent = error.message;
      } finally {
        if (token === armyRequest) {
          armiesLoading = false;
          rebuildArmies();
        }
      }
    };
    select.addEventListener('change', () => {
      message.textContent = '';
      void loadArmies();
    });
    armySelect.addEventListener('change', updateCurrent);
    void loadArmies();
    form.addEventListener('submit', async event => {
      event.preventDefault();
      submit.disabled = true;
      message.textContent = '';
      const stateId = Number(select.value),
        formationId = Number(armySelect.value) || null,
        loss = Number(amount.value);
      try {
        if (formationId) {
          const updated = await armyLossApi('loss', stateId, formationId, loss);
          states = states.map(state =>
            Number(state.id) === Number(updated.state_id)
              ? {...state, population: Number(updated.population_after)}
              : state,
          );
          const armyIndex = armies.findIndex(army => Number(army.id) === Number(updated.formation_id));
          if (armyIndex >= 0) {
            if (updated.army_active)
              armies[armyIndex] = {
                ...armies[armyIndex],
                eligible_count: Number(updated.eligible_after),
                total_units: Math.max(0, Number(armies[armyIndex].total_units || 0) - loss),
              };
            else armies.splice(armyIndex, 1);
          }
          amount.value = '';
          rebuildArmies();
          message.textContent =
            `${updated.formation_name}: потери ${Number(updated.loss).toLocaleString('ru-RU')} чел. ` +
            `${updated.state_name}: население ` +
            `${Number(updated.population_before).toLocaleString('ru-RU')} → ` +
            `${Number(updated.population_after).toLocaleString('ru-RU')}. Затронуто провинций: ` +
            `${Number(updated.provinces_affected).toLocaleString('ru-RU')}.`;
        } else {
          const updated = await populationLossApi('loss', stateId, loss);
          states = states.map(state =>
            Number(state.id) === Number(updated.id)
              ? {...state, population: Number(updated.population_after)}
              : state,
          );
          amount.value = '';
          updateCurrent();
          message.textContent =
            `${updated.name}: потери ${Number(updated.loss).toLocaleString('ru-RU')} чел., население ` +
            `${Number(updated.population_before).toLocaleString('ru-RU')} → ` +
            `${Number(updated.population_after).toLocaleString('ru-RU')}. Затронуто провинций: ` +
            `${Number(updated.provinces_affected).toLocaleString('ru-RU')}.`;
        }
        window.dispatchEvent(new Event('state:resources-changed'));
        window.dispatchEvent(new Event('map:refresh'));
      } catch (error) {
        message.textContent = error.message;
      } finally {
        updateCurrent();
      }
    });
  } catch (error) {
    panel.innerHTML = `<h3>Потери</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

// Базовый лимит развития государства: перенесён из «Государство → Обзор».
// Итоговый лимит с модификаторами по-прежнему считает только сервер, клиент
// показывает полученное значение и не дублирует формулу.
export async function renderAdminDevelopmentLimit(panel) {
  if (!panel) return;
  try {
    const stateList = await api('admin/states');
    if (!panel.isConnected) return;
    if (!stateList.length) {
      panel.innerHTML = '<h3>Базовый лимит развития</h3><p class="hint">Государств пока нет.</p>';
      return;
    }
    panel.innerHTML =
      `<h3>Базовый лимит развития</h3><p class="hint">Базовая величина без модификаторов. ` +
      `Итоговый лимит развития с модификаторами рассчитывает сервер.</p><form class="admin-` +
      `development-limit-form"><div class="inline-actions"><label>Государство <select ` +
      `name="state_id" required>` +
      `${stateList
        .map(state => `<option value="` + `${Number(state.id)}` + `">` + `${escape(state.name)}` + `</option>`)
        .join('')}` +
      `</select></label><label>Базовый лимит развития <input name="development_limit" ` +
      `type="number" min="0" max="2147483647" step="1" required></label><button ` +
      `type="submit" class="primary">Сохранить</button></div><p class="hint" data-` +
      `development-limit-current>Загружаю показатели…</p><p class="form-message" ` +
      `role="status"></p></form>`;
    const form = panel.querySelector('form'),
      select = form.elements.state_id,
      input = form.elements.development_limit,
      current = panel.querySelector('[data-development-limit-current]'),
      message = form.querySelector('[role="status"]');
    const load = async () => {
      current.textContent = 'Загружаю показатели…';
      message.textContent = '';
      try {
        const data = await api(`admin/states/${Number(select.value)}/indicators`);
        if (!panel.isConnected) return;
        const base = Number(data.development_limit_base ?? data.development_limit ?? 0),
          total = Number(data.development_limit ?? 0),
          changed = Number(data.development_limit_modifier || 0);
        input.value = base;
        current.textContent =
          `Сейчас: базовый ` +
          `${base.toLocaleString('ru-RU')}` +
          ` · с модификаторами ` +
          `${total.toLocaleString('ru-RU')}` +
          ` ур.` +
          `${
            changed
              ? ` (` + `${changed > 0 ? '+' : '−'}` + `${Number(Math.abs(changed)).toLocaleString('ru-RU')}` + `)`
              : ''
          }`;
      } catch (error) {
        if (panel.isConnected) current.textContent = error.message;
      }
    };
    select.onchange = () => void load();
    await load();
    form.onsubmit = async event => {
      event.preventDefault();
      const button = form.querySelector('[type="submit"]');
      button.disabled = true;
      try {
        await api(`admin/states/${Number(select.value)}/indicators`, {
          method: 'PATCH',
          body: JSON.stringify({development_limit: Number(input.value)}),
        });
        await load();
        message.textContent = 'Сохранено';
      } catch (error) {
        message.textContent = error.message;
      } finally {
        button.disabled = false;
      }
    };
  } catch (error) {
    if (panel.isConnected)
      panel.innerHTML = `<h3>Базовый лимит развития</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminMilitaryOrders(panel) {
  if (!panel) return;
  try {
    const data = await militaryOrderApi('snapshot');
    if (!panel.isConnected) return;
    panel.innerHTML =
      `<h3>Приказы о передвижении</h3>` +
      `${
        (data.orders || [])
          .map(
            order =>
              `<div class="marker-admin-row"><span>` +
              `${escape(order.formation_name)}` +
              ` · ` +
              `${order.route.map(Number).join(' → ')}` +
              ` · ` +
              `${Number(order.travel_cost)}` +
              ` пров.</span><button type="button" data-order-approve="` +
              `${Number(order.id)}` +
              `">Подтвердить</button><button type="button" data-order-reject="` +
              `${Number(order.id)}` +
              `">Отклонить</button></div>`,
          )
          .join('') || '<p class="hint">Ожидающих приказов нет.</p>'
      }`;
    for (const button of panel.querySelectorAll('[data-order-approve],[data-order-reject]'))
      button.onclick = async () => {
        button.disabled = true;
        try {
          await militaryOrderApi(button.dataset.orderApprove ? 'approve' : 'reject', null, {
            order_id: Number(button.dataset.orderApprove || button.dataset.orderReject),
          });
          emit('map:refresh');
          await renderAdminMilitaryOrders(panel);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      };
  } catch (error) {
    panel.textContent = `Не удалось загрузить приказы: ${error.message}`;
  }
}

export {
  renderAdminColonizationModifiers,
  renderAdminGlobalModifiers,
  renderAdminModifierEditor,
} from './admin-modifiers-ui.js?v=battle-icon-expiry-20261221';

export {
  deleteStateFromMaster,
  masterDeleteStateButton,
  renderAdminApplications,
  renderAdminUsers,
  renderJudgeAssignments,
  renderJudgeStatistics,
  renderRegistrationSettings,
  renderUnownedStates,
} from './admin-users-ui.js?v=battle-icon-expiry-20261221';
