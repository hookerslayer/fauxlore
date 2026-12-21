// Учётная запись: вход, профиль, анкета государства и уведомления.
import {ensureJudgeAccess, updateMasterEntry} from './admin-ui.js?v=battle-icon-expiry-20261221';
import {loadColonizationMilitary} from './army-ui.js?v=battle-icon-expiry-20261221';
import {closeDrawer} from './map-ui.js?v=battle-icon-expiry-20261221';
import {PRINCIPLES} from './state-principles.js';
import {
  governmentFormPreviewApi,
  militaryApi,
  playerContactsApi,
  supabaseLogin,
} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {
  $,
  LAYERS,
  api,
  emit,
  escape,
  pluralRu,
  readImageData,
  save,
  settings,
  showStatus,
  ui,
} from './ui-core.js?v=battle-icon-expiry-20261221';
import {uiActions} from './ui-core.js?v=battle-icon-expiry-20261221';

export async function refreshHeaderResources() {
  const token = ++ui.headerResourceToken,
    stateId = Number(ui.user?.state_ids?.[0]);
  const bar = $('header-resources');
  bar.hidden = !stateId;
  document.body.classList.toggle('has-state-resources', !!stateId);
  if (!stateId) return;
  for (const id of ['header-treasury', 'header-prestige', 'header-recruits']) $(id).textContent = '—';
  try {
    const [data, military] = await Promise.all([
      api(`${ui.user?.role === 'admin' ? 'admin' : 'my'}/states/${stateId}/tax-rates`),
      militaryApi('snapshot', stateId),
    ]);
    if (token !== ui.headerResourceToken || Number(ui.user?.state_ids?.[0]) !== stateId) return;
    $('header-treasury').textContent = Math.floor(Number(data.buckets?.Корона) || 0).toLocaleString('ru-RU');
    $('header-prestige').textContent = Math.floor(Number(data.prestige) || 0).toLocaleString('ru-RU');
    $('header-recruits').textContent = Number(military.recruits || 0).toLocaleString('ru-RU');
  } catch {
    /* The header keeps placeholders while state data is unavailable. */
  }
}

export async function acceptUser(next) {
  ui.user = next;
  ui.colonizationMilitaryCache.clear();
  uiActions.syncRetroShell();
  if (ui.user?.state_ids?.[0]) void loadColonizationMilitary(Number(ui.user.state_ids[0])).catch(() => {});
  ui.notificationFetchToken++;
  ui.unreadNotificationCount = 0;
  updateNotificationBadge();
  $('advance-turn').hidden = ui.user?.role !== 'admin';
  $('header-profile-name').textContent = ui.user?.nickname || 'Профиль';
  $('header-profile').setAttribute('aria-label', ui.user ? `Профиль: ${ui.user.nickname}` : 'Профиль');
  if (ui.user?.role !== 'admin') {
    ui.adminEditing = false;
    ui.paintActive = false;
    emit('map:admin-paint', null);
  }
  $('panel-admin').hidden = ui.user?.role !== 'admin';
  ui.judgeStates = [];
  ui.judgeAccessPromise = null;
  updateMasterEntry();
  if (ui.user && ui.user.role !== 'admin') void ensureJudgeAccess();
  emit('auth:user-changed', ui.user);
  void refreshHeaderResources();
  if (!ui.user && ui.current === 'admin') closeDrawer();
  if (ui.user) {
    void refreshUnreadNotificationCount();
    try {
      const stored = await api('preferences');
      Object.assign(settings, {
        ...settings,
        ...stored,
        markers: {...settings.markers, ...stored.markers},
        information: {...settings.information, ...stored.information},
      });
      if (!LAYERS[settings.layer]) settings.layer = 'states';
      save();
    } catch (e) {
      showStatus(e.message, 4000);
    }
  }
  if (!$('app-page').hidden) uiActions.renderMenu(ui.activeMenuSection, true);
}

export function renderAuth() {
  uiActions.openModal('Авторизация', true);
  const host = $('modal-content');
  if (ui.user) {
    host.innerHTML =
      `<div class="stack"><h3>` +
      `${escape(ui.user.nickname)}` +
      `</h3><p>` +
      `${escape(ui.user.email)}` +
      `</p><p class="hint">Роль: ` +
      `${escape(ui.user.role)}` +
      `</p><button id="logout">Выйти</button></div>`;
    $('logout').onclick = async () => {
      try {
        await api('auth/logout', {method: 'POST', body: '{}'});
        await acceptUser(null);
        renderAuth();
      } catch (e) {
        showStatus(e.message, 4000);
      }
    };
    return;
  }
  host.innerHTML =
    '<div class="stack"><button id="google-login" class="primary">Войти через Google</' +
    'button><p class="hint">При первом входе игровой аккаунт создаётся автоматически.</p>' +
    '<p id="auth-message" class="hint" role="status"></p></div>';
  $('google-login').onclick = async () => {
    const button = $('google-login');
    button.disabled = true;
    try {
      const result = await supabaseLogin();
      await acceptUser(result.user);
      $('modal').close();
      showStatus(`Вы вошли как ${result.user.nickname}`, 3000);
    } catch (error) {
      $('auth-message').textContent = error.message;
    } finally {
      button.disabled = false;
    }
  };
}

export async function renderProfile(host, showApplicationForm = false) {
  if (!ui.user) {
    host.innerHTML =
      '<h3>Профиль</h3><p class="hint">Войдите или зарегистрируйтесь, чтобы управлять ' +
      'профилем.</p><button id="profile-login">Войти</button>';
    host.querySelector('#profile-login').onclick = () => renderAuth();
    return;
  }
  if (showApplicationForm || ui.applicationDraft) {
    renderApplicationForm(host);
    return;
  }
  host.innerHTML = '<p class="hint">Загружаю профиль…</p>';
  try {
    const [profile, applications] = await Promise.all([api('profile'), api('my/applications')]);
    if (!host.isConnected) return;
    await ensureJudgeAccess();
    if (!host.isConnected) return;
    const pending = applications.find(item => item.status === 'На рассмотрении');
    const masterAccess = profile.role === 'admin' || ui.judgeStates.length > 0;
    const avatar = profile.avatar_url
      ? `<img class="profile-avatar" src="` +
        `${escape(profile.avatar_url)}` +
        `${profile.avatar_url.startsWith('data:') ? '' : `?v=` + `${Date.now()}`}` +
        `" alt="Аватар">`
      : `<span class="profile-avatar profile-avatar-fallback">` +
        `${escape(profile.nickname.slice(0, 1).toUpperCase())}` +
        `</span>`;
    host.innerHTML =
      `<div class="profile-header-layout"><div class="profile-identity"><div ` +
      `class="profile-card">` +
      `${avatar}` +
      `<div><h3>` +
      `${escape(profile.nickname)}` +
      `</h3><p class="hint">` +
      `${escape(profile.email || '')}` +
      ` · ` +
      `${profile.role === 'admin' ? 'Администратор' : ui.judgeStates.length ? 'Судья' : 'Игрок'}` +
      `</p><p>Репутация: <strong>` +
      `${profile.reputation}` +
      `</strong></p></div></div><div class="profile-avatar-actions"><label class="profile-` +
      `avatar-upload">` +
      `${profile.avatar_url ? 'Сменить аватар' : 'Загрузить аватар'}` +
      `<input id="profile-avatar-file" type="file" accept="image/png,image/jpeg,image/gif,` +
      `image/webp" hidden></label>` +
      `${profile.avatar_url ? '<button id="profile-avatar-delete">Удалить аватар</button>' : ''}` +
      `<span class="hint">PNG, JPEG, GIF или WebP · до 2 МБ</span></div></div><section ` +
      `class="application-panel profile-contacts" data-profile-contacts><h3>Контакты</h3>` +
      `<p class="hint" role="status">Загружаю контакты…</p></section></div>` +
      `${
        masterAccess
          ? '<section class="application-panel"><h3>Мастерская</h3><p class="hint">Анкеты, ' +
            'игроки, модификаторы, события и военные инструменты.</p><button id="open-master">' +
            'Открыть мастерскую</button></section>'
          : ''
      }` +
      `${
        profile.role !== 'admin' && !profile.state_ids?.length
          ? `<section class="application-panel"><h3>Государство</h3>` +
            `${
              pending
                ? `<p>Анкета «` +
                  `${escape(pending.state_name)}` +
                  `» — <strong>На рассмотрении</strong></p><button data-open-application="` +
                  `${pending.id}` +
                  `">Открыть анкету</button>`
                : `<button id="create-application" class="primary">Создать государство</button>`
            }` +
            `${applications
              .filter(item => item.status !== 'На рассмотрении')
              .map(
                item =>
                  `<button class="application-history" type="button" data-open-application="` +
                  `${item.id}` +
                  `">` +
                  `${escape(item.state_name)}` +
                  ` — ` +
                  `${escape(item.status)}` +
                  `</button>`,
              )
              .join('')}` +
            `</section>`
          : ''
      }` +
      `${
        applications.some(item => item.status === 'Принято')
          ? `<p>Ваше государство: <strong>` +
            `${escape(applications.find(item => item.status === 'Принято').state_name)}` +
            `</strong></p>`
          : ''
      }`;
    const contactsSection = host.querySelector('[data-profile-contacts]');
    void playerContactsApi('own')
      .then(contacts => {
        if (!contactsSection.isConnected) return;
        contactsSection.innerHTML =
          `<h3>Контакты</h3><form class="profile-contacts-form"><label class="field"><span>` +
          `Telegram</span><input name="telegram_url" type="url" maxlength="200" ` +
          `placeholder="https://t.me/имя" value="` +
          `${escape(contacts.telegram_url || '')}` +
          `"></label><label class="field"><span>ВКонтакте</span><input name="vk_url" ` +
          `type="url" maxlength="200" placeholder="https://vk.com/имя" value="` +
          `${escape(contacts.vk_url || '')}` +
          `"></label><button type="submit">Сохранить</button><p class="form-message" ` +
          `role="status"></p></form>`;
        const form = contactsSection.querySelector('form');
        form.onsubmit = async event => {
          event.preventDefault();
          const button = form.querySelector('button'),
            message = form.querySelector('[role="status"]');
          button.disabled = true;
          try {
            await playerContactsApi('save', null, {
              telegram_url: form.elements.telegram_url.value.trim(),
              vk_url: form.elements.vk_url.value.trim(),
            });
            message.textContent = 'Контакты сохранены';
          } catch (error) {
            message.textContent = error.message;
          } finally {
            button.disabled = false;
          }
        };
      })
      .catch(error => {
        if (contactsSection.isConnected) contactsSection.querySelector('[role="status"]').textContent = error.message;
      });
    host.insertAdjacentHTML(
      'beforeend',
      '<div class="profile-session-actions"><button type="button" id="profile-logout">Выйти из аккаунта</button></div>',
    );
    host.querySelector('#profile-logout').onclick = async event => {
      const button = event.currentTarget;
      button.disabled = true;
      try {
        await api('auth/logout', {method: 'POST', body: '{}'});
        await acceptUser(null);
        emit('map:refresh');
        uiActions.renderMenu('Профиль');
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    };
    const avatarImage = host.querySelector('.profile-avatar');
    if (avatarImage)
      avatarImage.onerror = () => {
        const fallback = document.createElement('span');
        fallback.className = 'profile-avatar profile-avatar-fallback';
        fallback.textContent = profile.nickname.slice(0, 1).toUpperCase();
        avatarImage.replaceWith(fallback);
      };
    host.querySelector('#profile-avatar-file').onchange = async event => {
      const file = event.target.files?.[0];
      if (!file) return;
      if (file.size > 2 * 1024 * 1024) {
        showStatus('Аватар должен быть не больше 2 МБ', 4000);
        return;
      }
      try {
        const image_data = await readImageData(file);
        await api('profile/avatar', {method: 'POST', body: JSON.stringify({image_data})});
        showStatus('Аватар обновлён', 2500);
        renderProfile(host);
      } catch (error) {
        showStatus(error.message, 5000);
      }
    };
    host.querySelector('#profile-avatar-delete')?.addEventListener('click', async () => {
      try {
        await api('profile/avatar', {method: 'POST', body: JSON.stringify({image_data: null})});
        showStatus('Аватар удалён', 2500);
        renderProfile(host);
      } catch (error) {
        showStatus(error.message, 5000);
      }
    });
    host.querySelector('#create-application')?.addEventListener('click', () => {
      ui.applicationDraft = {
        province_ids: [],
        principles: Object.fromEntries(Object.entries(PRINCIPLES).map(([key, values]) => [key, values[0]])),
        state_color: '#657e91',
      };
      renderProfile(host, true);
    });
    host.querySelector('#open-master')?.addEventListener('click', () => uiActions.renderMenu('Мастерская'));
    host.querySelectorAll('[data-open-application]').forEach(
      button =>
        (button.onclick = () =>
          showApplication(
            host,
            applications.find(item => String(item.id) === button.dataset.openApplication),
          )),
    );
  } catch (error) {
    host.innerHTML =
      `<p class="form-message">` +
      `${escape(error.message)}` +
      `</p><button type="button" id="profile-logout">Выйти из аккаунта</button>`;
    host.querySelector('#profile-logout').onclick = async () => {
      try {
        await api('auth/logout', {method: 'POST', body: '{}'});
        await acceptUser(null);
        emit('map:refresh');
        uiActions.renderMenu('Профиль');
      } catch (failure) {
        showStatus(failure.message, 5000);
      }
    };
  }
}

export async function loadApplicationSettings() {
  if (ui.applicationSettingsLoaded) return ui.applicationSettings;
  try {
    const settings = await api('registration/settings');
    if (settings) ui.applicationSettings = {...ui.applicationSettings, ...settings};
  } catch (error) {}
  ui.applicationSettingsLoaded = true;
  return ui.applicationSettings;
}

export async function renderApplicationForm(host) {
  await loadApplicationSettings();
  const d = ui.applicationDraft;
  const principles = Object.entries(PRINCIPLES)
    .map(
      ([key, values]) =>
        `<label class="field"><span>` +
        `${
          {
            authority: 'Источник власти',
            structure: 'Структура владения',
            economy: 'Экономический уклад',
            military: 'Военная доктрина',
          }[key]
        }` +
        `</span><select name="` +
        `${key}` +
        `">` +
        `${values
          .map(
            value =>
              `<option ` + `${d.principles[key] === value ? 'selected' : ''}` + `>` + `${escape(value)}` + `</option>`,
          )
          .join('')}` +
        `</select></label>`,
    )
    .join('');
  const provinceLabels = d.province_ids
    .map(id => ui.allProvinces.find(p => p.id === Number(id))?.name || `ID ${id}`)
    .join(', ');
  host.innerHTML =
    `<form id="player-application-form" class="application-form stack"><h3>Анкета ` +
    `государства</h3><label class="field"><span>Название государства</span><input ` +
    `name="state_name" maxlength="100" required value="` +
    `${escape(d.state_name || '')}` +
    `"></label><label class="field"><span>Цвет на карте</span><input name="state_color" ` +
    `type="color" value="` +
    `${escape(d.state_color || '#657e91')}` +
    `"></label>` +
    `${principles}` +
    `<label class="field"><span>Имя правителя</span><input name="ruler_name" ` +
    `maxlength="100" required value="` +
    `${escape(d.ruler_name || '')}` +
    `"></label><label class="field"><span>Фамилия правителя</span><input ` +
    `name="ruler_surname" maxlength="120" required value="` +
    `${escape(d.ruler_surname || '')}` +
    `"></label><label class="field"><span>Пол правителя</span><select ` +
    `name="ruler_gender"><option>Мужской</option><option ` +
    `${d.ruler_gender === 'Женский' ? 'selected' : ''}` +
    `>Женский</option></select></label><label class="field"><span>Титул правителя</span>` +
    `<input name="ruler_title" maxlength="100" required value="` +
    `${escape(d.ruler_title || '')}` +
    `"></label><label class="field"><span>Возраст правителя (от 30)</span><input ` +
    `name="ruler_age" type="number" min="30" required value="` +
    `${escape(d.ruler_age || 30)}` +
    `"></label><label class="field"><span>Официальная раса</span><select name="race_id">` +
    `${ui.categories
      .filter(c => c.layer === 'races')
      .map(c => `<option value="${c.id}" ${Number(d.race_id) === c.id ? 'selected' : ''}>${escape(c.name)}</option>`)
      .join('')}` +
    `</select></label><label class="field"><span>Официальная религия</span><select ` +
    `name="religion_id">` +
    `${ui.categories
      .filter(c => c.layer === 'religions')
      .map(
        c => `<option value="${c.id}" ${Number(d.religion_id) === c.id ? 'selected' : ''}>${escape(c.name)}</option>`,
      )
      .join('')}` +
    `</select></label><label class="field"><span>История и описание (<output id="history-` +
    `count">` +
    `${(d.history || '').length}` +
    `</output>/1500–4000)</span><textarea name="history" minlength="1500" ` +
    `maxlength="4000" rows="8" required>` +
    `${escape(d.history || '')}` +
    `</textarea></label><section class="application-panel"><h3>Территория и столица</h3>` +
    `<p>` +
    `${d.province_ids.length}` +
    `/` +
    `${ui.applicationSettings.province_limit}` +
    ` выбрано` +
    `${provinceLabels ? `: ` + `${escape(provinceLabels)}` : ''}` +
    `</p><button id="pick-application-provinces" type="button">Выбрать провинции на карте` +
    `</button><button id="pick-application-capital" type="button" ` +
    `${d.province_ids.length !== ui.applicationSettings.province_limit ? 'disabled' : ''}` +
    `>` +
    `${d.capital_province_id ? 'Изменить провинцию столицы' : 'Выбрать столицу на карте'}` +
    `</button><p>Столица: ` +
    `${escape(ui.allProvinces.find(p => p.id === Number(d.capital_province_id))?.name || 'не выбрана')}` +
    `</p><label class="field"><span>Название столицы</span><input name="capital_name" ` +
    `maxlength="120" required value="` +
    `${escape(d.capital_name || '')}` +
    `"></label></section><label class="field"><span>Флаг / символика (JPG, JPEG, PNG или ` +
    `WebP, до 2 МБ)</span><input id="application-emblem" type="file" accept="image/jpeg,` +
    `image/png,image/webp" ` +
    `${d.emblem_data ? '' : 'required'}` +
    `></label>` +
    `${
      d.emblem_data
        ? `<img class="application-emblem-preview" src="` + `${d.emblem_data}` + `" alt="Предпросмотр символики">`
        : ''
    }` +
    `<label class="check-row"><span>Я изучил Правила и Механики проекта</span><input ` +
    `name="rules_acknowledged" type="checkbox" required ` +
    `${d.rules_acknowledged ? 'checked' : ''}` +
    `></label><p id="application-form-message" class="form-message" role="status"></p>` +
    `<button class="primary" type="submit">Отправить анкету</button><button id="cancel-` +
    `application" type="button">Отмена</button></form>`;
  const capitalButton = host.querySelector('#pick-application-capital');
  capitalButton.textContent = d.capital_province_id ? 'Изменить точку столицы' : 'Указать точку столицы на карте';
  capitalButton.nextElementSibling.textContent =
    `Столица: ` +
    `${ui.allProvinces.find(p => p.id === Number(d.capital_province_id))?.name || 'не выбрана'}` +
    `${
      Number.isFinite(Number(d.capital_x)) &&
      Number.isFinite(Number(d.capital_y)) &&
      d.capital_x != null &&
      d.capital_y != null
        ? ` · X ` + `${Number(d.capital_x).toFixed(1)}` + `, Y ` + `${Number(d.capital_y).toFixed(1)}`
        : ''
    }`;
  const form = host.querySelector('#player-application-form');
  const emblemInput = form.querySelector('#application-emblem');
  if (d.emblem_data) {
    emblemInput.hidden = true;
    const label = emblemInput.closest('label');
    const status = document.createElement('p');
    status.className = 'hint';
    status.textContent = `Загружено: ${d.emblem_file_name || 'изображение символики'}`;
    const replace = document.createElement('button');
    replace.type = 'button';
    replace.textContent = 'Заменить изображение';
    replace.onclick = () => emblemInput.click();
    label.append(status, replace);
  }
  const governmentPreview = document.createElement('section');
  governmentPreview.className = 'application-panel';
  governmentPreview.innerHTML = '<h3>Форма правления</h3><p class="government-preview" role="status"></p>';
  form.elements.military.closest('.field').after(governmentPreview);
  let governmentPreviewRequest = 0;
  const updateGovernmentPreview = async () => {
    const request = ++governmentPreviewRequest,
      selection = Object.fromEntries(Object.keys(PRINCIPLES).map(key => [key, form.elements[key].value]));
    const preview = governmentPreview.querySelector('.government-preview');
    preview.textContent = 'Определяю форму правления…';
    preview.classList.remove('invalid');
    try {
      const result = await governmentFormPreviewApi(selection);
      if (request !== governmentPreviewRequest || !preview.isConnected) return;
      preview.textContent = result.government_name || result.error || 'Не удалось определить форму правления';
      preview.classList.toggle('invalid', !result.valid);
    } catch (error) {
      if (request !== governmentPreviewRequest || !preview.isConnected) return;
      preview.textContent = error.message;
      preview.classList.add('invalid');
    }
  };
  Object.keys(PRINCIPLES).forEach(key => form.elements[key].addEventListener('change', updateGovernmentPreview));
  updateGovernmentPreview();
  form.querySelector('[name=history]').oninput = e => {
    d.history = e.target.value;
    host.querySelector('#history-count').value = e.target.value.length;
  };
  form.querySelectorAll('input,select').forEach(el =>
    el.addEventListener('change', () => {
      if (el.name) d[el.name] = el.type === 'checkbox' ? el.checked : el.value;
      if (el.name in PRINCIPLES) d.principles[el.name] = el.value;
      if (el.name === 'state_color') d.state_color = el.value;
    }),
  );
  emblemInput.onchange = async e => {
    const file = e.target.files?.[0];
    if (!file) return;
    if (file.size > 2097152 || !['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) {
      host.querySelector('#application-form-message').textContent = 'Нужен JPG, PNG или WebP до 2 МБ.';
      e.target.value = '';
      return;
    }
    d.emblem_data = await readImageData(file);
    d.emblem_file_name = file.name;
    renderApplicationForm(host);
  };
  form.querySelector('#pick-application-provinces').onclick = () => {
    ui.applicationPickMode = 'provinces';
    const pickMessage =
      'Выберите ' +
      ui.applicationSettings.province_limit +
      ' ' +
      pluralRu(ui.applicationSettings.province_limit, 'провинцию', 'провинции', 'провинций') +
      ' свободных сухопутных провинций. Повторный щелчок снимает выбор.';
    emit('application:pick', {mode: 'provinces', ids: d.province_ids, message: pickMessage});
    uiActions.showMap();
    showStatus(pickMessage, 0);
  };
  form.querySelector('#pick-application-capital').onclick = () => {
    ui.applicationPickMode = 'capital';
    emit('application:pick', {mode: 'capital', ids: d.province_ids});
    uiActions.showMap();
    showStatus('Укажите точку столицы внутри одной из выбранных провинций.', 0);
  };
  form.querySelector('#cancel-application').onclick = () => {
    ui.applicationDraft = null;
    ui.applicationPickMode = null;
    emit('application:pick', null);
    emit('application:clear-selection');
    renderProfile(host);
  };
  form.onsubmit = async e => {
    e.preventDefault();
    const data = Object.fromEntries(new FormData(form));
    Object.assign(d, data, {principles: Object.fromEntries(Object.keys(PRINCIPLES).map(key => [key, data[key]]))});
    const submit = form.querySelector('[type=submit]');
    submit.disabled = true;
    const payload = {
      state_name: data.state_name,
      state_color: data.state_color,
      principles: d.principles,
      ruler_name: data.ruler_name,
      ruler_surname: data.ruler_surname,
      ruler_gender: data.ruler_gender,
      ruler_title: data.ruler_title,
      ruler_age: Number(data.ruler_age),
      race_id: Number(data.race_id),
      religion_id: Number(data.religion_id),
      history: data.history,
      province_ids: d.province_ids.map(Number),
      capital_province_id: Number(d.capital_province_id),
      capital_x: Number(d.capital_x),
      capital_y: Number(d.capital_y),
      capital_name: data.capital_name,
      emblem_data: d.emblem_data,
      rules_acknowledged: !!data.rules_acknowledged,
    };
    try {
      await api('my/applications', {method: 'POST', body: JSON.stringify(payload)});
      ui.applicationDraft = null;
      emit('application:clear-selection');
      showStatus('Анкета отправлена на рассмотрение', 3500);
      emit('map:refresh');
      renderProfile(host);
    } catch (error) {
      host.querySelector('#application-form-message').textContent = error.message;
      submit.disabled = false;
    }
  };
}

export async function showApplication(host, summary) {
  if (!summary) return;
  host.innerHTML = '<p class="hint">Загружаю анкету…</p>';
  try {
    const item = await api(`my/applications/${summary.id}`);
    if (!host.isConnected) return;
    const labels = {
      authority: 'Источник власти',
      structure: 'Структура владения',
      economy: 'Экономический уклад',
      military: 'Военная доктрина',
    };
    const principles = Object.entries(item.principles)
      .map(([key, value]) => `<p><strong>${labels[key] || escape(key)}:</strong> ${escape(value)}</p>`)
      .join('');
    const provinces = item.province_ids
      .map(id => escape(ui.allProvinces.find(p => p.id === Number(id))?.name || `ID ${id}`))
      .join(', ');
    const race = ui.categories.find(c => c.layer === 'races' && c.id === Number(item.race_id))?.name || '—',
      religion = ui.categories.find(c => c.layer === 'religions' && c.id === Number(item.religion_id))?.name || '—';
    host.innerHTML =
      `<article class="application-panel"><h3>` +
      `${escape(item.state_name)}` +
      ` — ` +
      `${escape(item.status)}` +
      `</h3><div class="state-color" style="background:` +
      `${escape(item.state_color)}` +
      `" aria-label="Цвет государства"></div><h4>Принципы государства</h4>` +
      `${principles}` +
      `<h4>Правитель</h4><p>` +
      `${escape(item.ruler_name)}` +
      ` · ` +
      `${escape(item.ruler_gender)}` +
      ` · ` +
      `${escape(item.ruler_title)}` +
      ` · ` +
      `${item.ruler_age}` +
      ` лет</p><h4>Официальные ценности</h4><p>Раса: ` +
      `${escape(race)}` +
      ` · религия: ` +
      `${escape(religion)}` +
      `</p><h4>Территория и столица</h4><p>` +
      `${provinces}` +
      `</p><p>` +
      `${escape(item.capital_name)}` +
      ` · ID провинции ` +
      `${item.capital_province_id}` +
      `</p><h4>Символика</h4><img class="application-emblem-preview" src="data:` +
      `${item.emblem_type}` +
      `;base64,` +
      `${item.emblem_base64}` +
      `" alt="Символика государства"><h4>История и описание (` +
      `${item.history.length}` +
      ` знаков)</h4><p class="application-history-text">` +
      `${escape(item.history)}` +
      `</p>` +
      `${
        item.status === 'Отклонено'
          ? `<div class="form-message">Причина отклонения: ` +
            `${escape(item.rejection_reason || 'не указана')}` +
            `</div>`
          : ''
      }` +
      `<button id="application-back">Назад в профиль</button></article>`;
    host.querySelector('#application-back').onclick = () => renderProfile(host);
  } catch (error) {
    host.innerHTML =
      `<p class="form-message">` +
      `${escape(error.message)}` +
      `</p><button id="application-back">Назад в профиль</button>`;
    host.querySelector('#application-back').onclick = () => renderProfile(host);
  }
}

export function goToNotification(item) {
  if (item?.target_battle_id) {
    if (!uiActions.confirmLeaveEdits()) return;
    uiActions.closeUtilityPopover();
    window.dispatchEvent(
      new CustomEvent('ui:open-battle', {detail: {battleId: Number(item.target_battle_id)}}),
    );
    return;
  }
  const provinces = (item?.target_provinces || []).map(Number).filter(Number.isFinite);
  if (!provinces.length) return;
  if (!uiActions.confirmLeaveEdits()) return;
  uiActions.closeUtilityPopover();
  const layer = item.target_layer || 'military';
  if (LAYERS[layer]) {
    settings.layer = layer;
    window.dispatchEvent(new CustomEvent('map:settings', {detail: settings}));
  }
  uiActions.showMap();
  const focus = () => window.dispatchEvent(new CustomEvent('map:focus', {detail: {provinces, layer}}));
  focus();
  setTimeout(focus, 400);
}

export async function renderNotifications(host, {compact = false} = {}) {
  host.innerHTML = '<p class="hint">Загружаю уведомления…</p>';
  try {
    const requestedUser = ui.user,
      rows = await api('notifications');
    if (!host.isConnected || ui.user !== requestedUser) return;
    setUnreadNotificationCount(rows);
    const unread = rows.filter(item => !item.read);
    const visible = compact ? unread.slice(0, 20) : rows;
    const actions =
      unread.length || compact
        ? `<div class="inline-actions notification-actions">` +
          `${unread.length ? `<button type="button" data-read-all>Прочитать всё</button>` : ''}` +
          `${compact ? `<button type="button" data-all-notifications>Все уведомления</button>` : ''}` +
          `</div>`
        : '';
    host.innerHTML =
      `<div class="notification-list stack"><h3>Уведомления</h3>` +
      `${actions}` +
      `${
        visible.length
          ? visible
              .map(
                x =>
                  `<article class="application-panel"><strong>` +
                  `${escape(x.title)}` +
                  `</strong><p>` +
                  `${escape(x.message)}` +
                  `</p><small>` +
                  `${new Date(x.created_at).toLocaleString('ru-RU')}` +
                  `</small>` +
                  `${
                    x.read ? '' : `<button data-read-notification="` + `${x.id}` + `">Отметить прочитанным</button>`
                  }` +
                  `${
                    (x.target_provinces || []).length || x.target_battle_id
                      ? `<button type="button" data-notification-go="` + `${x.id}` + `">Перейти</button>`
                      : ''
                  }` +
                  `</article>`,
              )
              .join('')
          : `<p class="hint">` + `${compact ? 'Нет новых уведомлений.' : 'Уведомлений пока нет.'}` + `</p>`
      }` +
      `</div>`;
    host.querySelector('[data-read-all]')?.addEventListener('click', async () => {
      try {
        await api('notifications/read-all', {method: 'PATCH', body: '{}'});
        await renderNotifications(host, {compact});
      } catch (error) {
        showStatus(error.message, 4000);
      }
    });
    host.querySelector('[data-all-notifications]')?.addEventListener('click', () => {
      if (!uiActions.confirmLeaveEdits()) return;
      uiActions.closeUtilityPopover();
      uiActions.renderMenu('Уведомления');
    });
    host.querySelectorAll('[data-read-notification]').forEach(
      button =>
        (button.onclick = async () => {
          try {
            await api(`notifications/${button.dataset.readNotification}/read`, {method: 'PATCH', body: '{}'});
            await renderNotifications(host, {compact});
          } catch (error) {
            showStatus(error.message, 4000);
          }
        }),
    );
    host.querySelectorAll('[data-notification-go]').forEach(
      button =>
        (button.onclick = () => {
          const item = rows.find(row => String(row.id) === button.dataset.notificationGo);
          if (item) goToNotification(item);
        }),
    );
  } catch (error) {
    if (host.isConnected) host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

export function updateNotificationBadge() {
  const badge = $('header-notification-count'),
    button = $('header-notifications');
  if (!badge || !button) return;
  badge.hidden = ui.unreadNotificationCount === 0;
  badge.textContent = ui.unreadNotificationCount > 99 ? '99+' : String(ui.unreadNotificationCount);
  button.setAttribute(
    'aria-label',
    ui.unreadNotificationCount ? `Уведомления: ${ui.unreadNotificationCount} непрочитанных` : 'Уведомления',
  );
}

export function setUnreadNotificationCount(rows) {
  ui.unreadNotificationCount = rows.filter(item => !item.read).length;
  updateNotificationBadge();
}

export async function refreshUnreadNotificationCount() {
  const token = ++ui.notificationFetchToken;
  if (!ui.user) {
    ui.unreadNotificationCount = 0;
    updateNotificationBadge();
    return;
  }
  try {
    const rows = await api('notifications');
    if (token === ui.notificationFetchToken && ui.user) setUnreadNotificationCount(rows);
  } catch {
    /* Keep the current badge state if a refresh temporarily fails. */
  }
}

window.addEventListener('focus', () => {
  if (ui.user) void refreshUnreadNotificationCount();
});

document.addEventListener('visibilitychange', () => {
  if (!document.hidden && ui.user) void refreshUnreadNotificationCount();
});
