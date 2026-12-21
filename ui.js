// Точка входа интерфейса: оболочка, маршрутизация, профиль, уведомления,
// инициализация и публичный API для viewer.js. Доменные разделы — в *-ui.js.
import {
  acceptUser,
  refreshHeaderResources,
  renderAuth,
  renderNotifications,
  renderProfile,
} from './account-ui.js?v=battle-icon-expiry-20261221';
import {MASTER_TABS_ADMIN, renderMasterPage} from './admin-ui.js?v=battle-icon-expiry-20261221';
import {renderEconomyConstants} from './economy-ui.js?v=battle-icon-expiry-20261221';
import {
  closeAllDrawers,
  closeDrawer,
  closeLegend,
  queueLayout,
  renderLegend,
  togglePanel,
  updateDockState,
} from './map-ui.js?v=battle-icon-expiry-20261221';
import {renderRules} from './rules.js?v=mobile-selection-20261214';
import './army-marker-ui.js?v=battle-icon-expiry-20261221';
import './army-battles-ui.js?v=battle-icon-expiry-20261221';
import './map-actions-ui.js?v=battle-icon-expiry-20261221';
import {
  renderPlayerStateSection,
  renderStatesContent,
  renderStatesMenu,
} from './state-list-ui.js?v=battle-icon-expiry-20261221';
import {
  $,
  PANELS,
  STATE_SECTIONS,
  api,
  emit,
  escape,
  pluralRu,
  setShowStatus,
  settings,
  showStatus,
  ui,
  uiActions,
} from './ui-core.js?v=battle-icon-expiry-20261221';
import {renderWall} from './wall.js?v=battle-icon-expiry-20261221';

// В ретро-режиме шапка сжимается по высоте под содержимое, поэтому её реальная
// высота сообщается раскладке через --app-header-height: от неё зависят
// док-панели карты, статус и верх страниц. Источник один — измерение шапки.
function syncHeaderHeight() {
  const header = document.querySelector('.app-header'),
    root = document.documentElement,
    body = document.body;
  if (!header || !root || !body) return;
  // На телефоне шапка высотой по содержимому (два-три ряда), поэтому её реальная
  // высота нужна в обеих темах: от неё считаются отступ страницы и ретро-каркаса.
  // Значение ставим и на body — иначе медиазапрос с :not(.has-state-resources)
  // перекрывает переменную для потомков каркаса.
  const height = Math.ceil(header.getBoundingClientRect().height),
    value = height > 0 ? `${height}px` : '';
  for (const node of [root, body]) {
    if (!value) {
      node.style.removeProperty('--app-header-height');
      continue;
    }
    if (node.style.getPropertyValue('--app-header-height') !== value)
      node.style.setProperty('--app-header-height', value);
  }
}

// Интерфейс один — ретро; класс retro-ui стоит в разметке страницы, переключателя нет.
syncHeaderHeight();

async function openChangelog() {
  openModal('История изменений');
  const content = $('modal-content');
  content.innerHTML = '<p class="hint">Загружаю…</p>';
  try {
    const entries = await api('changelog');
    const list = (entries || [])
      .map(
        entry =>
          `<article class="changelog-entry"><header><strong>` +
          `${escape(entry.title)}` +
          `</strong><time>` +
          `${escape(entry.published || '')}` +
          `</time></header><p>` +
          `${escape(entry.body || '')}` +
          `</p></article>`,
      )
      .join('');
    content.innerHTML =
      `<p class="hint">Что изменилось в механиках, правилах и балансе.</p><div ` +
      `class="changelog-list">` +
      `${list || '<p class="hint">Пока изменений нет.</p>'}` +
      `</div>`;
  } catch (error) {
    content.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

function openModal(title, auth = false) {
  closeDrawer();
  $('modal-title').textContent = title;
  $('modal').classList.toggle('auth-dialog', auth);
  if (!$('modal').open) $('modal').showModal();
}

const sectionView = section =>
  section === 'Стена'
    ? 'wall'
    : section === 'Правила и механики'
      ? 'rules'
      : STATE_SECTIONS.includes(section) || section === 'Государства'
        ? 'state'
        : 'utility';

function hasUnsavedStateEdits(host) {
  return [...host.querySelectorAll('[data-province-name],[data-tax-estate],[data-group-status]')].some(
    input =>
      !input.disabled &&
      input.dataset.originalValue !== undefined &&
      input.value.trim() !== input.dataset.originalValue,
  );
}

function confirmLeaveEdits() {
  const host = $('menu-section');
  if (!host || $('app-page').hidden) return true;
  return (
    !hasUnsavedStateEdits(host) ||
    window.confirm('Есть несохранённые изменения. Перейти в другой раздел без сохранения?')
  );
}

const routeHash = (section, stateId = null, tab = 'Статистика', topic = null) => {
  if (section === 'Государства' && stateId)
    return `#view=${encodeURIComponent(section)}&state=${Number(stateId)}&tab=${encodeURIComponent(tab)}`;
  if (section === 'Мастерская')
    return `#view=${encodeURIComponent(section)}&tab=${encodeURIComponent(tab || 'applications')}`;
  if (section === 'Стена')
    return `#view=${encodeURIComponent(section)}${topic ? `&topic=${encodeURIComponent(topic)}` : ''}`;
  return `#view=${encodeURIComponent(section)}`;
};

function sectionFromLocation() {
  const params = new URLSearchParams(location.hash.slice(1)),
    section = params.get('view') || 'map';
  ui.pendingBattleId = Number(params.get('battle')) || null;
  ui.pendingBattleStateId = ui.pendingBattleId ? Number(params.get('state')) || null : null;
  if (section === 'Города') {
    history.replaceState({section: 'Статистика'}, '', routeHash('Статистика'));
    return 'Статистика';
  }
  if (section === 'Мастерская') {
    ui.masterTab = params.get('tab') || 'applications';
  }
  if (section === 'Стена') {
    ui.wallRouteTopic = params.get('topic') || null;
  }
  if (section === 'Государства') {
    const stateId = Number(params.get('state')) || null,
      tab = params.get('tab') || 'Статистика';
    ui.lastAdminStateId = stateId;
    ui.lastAdminStateTab = STATE_SECTIONS.includes(tab) ? tab : 'Статистика';
    ui.pendingStateNavigation = stateId ? {stateId, tab: ui.lastAdminStateTab} : null;
  }
  return section;
}

function updateTopNavigation(view) {
  document.querySelectorAll('[data-top-view]').forEach(button => {
    const active = button.dataset.topView === view;
    button.classList.toggle('active', active);
    if (active) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  });
}

function closeUtilityPopover() {
  const popover = $('utility-popover');
  if (!popover) return;
  popover.hidden = true;
  popover.dataset.kind = '';
  for (const id of ['header-notifications', 'header-profile']) $(id)?.setAttribute('aria-expanded', 'false');
}

function showUtilityPopover(kind) {
  const popover = $('utility-popover');
  if (!popover.hidden && popover.dataset.kind === kind) {
    closeUtilityPopover();
    return;
  }
  popover.hidden = false;
  popover.dataset.kind = kind;
  $('calendar-popover').hidden = true;
  $('calendar-toggle').setAttribute('aria-expanded', 'false');
  $('header-notifications').setAttribute('aria-expanded', String(kind === 'notifications'));
  $('header-profile').setAttribute('aria-expanded', String(kind === 'profile'));
  if (kind === 'profile') {
    popover.innerHTML =
      `<div class="utility-menu"><strong>` +
      `${escape(ui.user?.nickname || 'Профиль')}` +
      `</strong><span class="hint">` +
      `${ui.user?.role === 'admin' ? 'Администратор' : ui.judgeStates.length ? 'Судья' : ui.user ? 'Игрок' : 'Гость'}` +
      `</span><button type="button" data-open-profile>` +
      `${ui.user ? 'Открыть профиль' : 'Войти'}` +
      `</button></div>`;
    popover.querySelector('[data-open-profile]').onclick = () => {
      if (!confirmLeaveEdits()) return;
      closeUtilityPopover();
      if (ui.user) renderMenu('Профиль');
      else renderAuth();
    };
  } else if (ui.user) {
    void renderNotifications(popover, {compact: true});
  } else {
    popover.innerHTML =
      '<p class="hint">Войдите, чтобы увидеть уведомления.</p><button type="button" data-' +
      'notification-login>Войти</button>';
    popover.querySelector('[data-notification-login]').onclick = () => {
      closeUtilityPopover();
      renderAuth();
    };
  }
}

function showMap(fromHistory = false) {
  $('app-page').hidden = true;
  document.body.dataset.view = 'map';
  closeDrawer();
  closeUtilityPopover();
  updateTopNavigation('map');
  syncRetroShell();
  $('calendar-popover').hidden = true;
  $('calendar-toggle').setAttribute('aria-expanded', 'false');
  if (!fromHistory && location.hash !== '#view=map') history.pushState({section: 'map'}, '', routeHash('map'));
  document.title = 'Карта — Sixième Terre';
  queueLayout();
}

// Небольшие мосты для панелей, которым нужен выбор на карте без прямого
// импорта этого модуля (конструктор событий).
window.addEventListener('ui:show-map', () => showMap());

window.addEventListener('ui:open-profile', () => renderMenu('Профиль'));

function renderMenu(section = 'Статистика', fromHistory = false) {
  if (section === 'Города') section = 'Статистика';
  if (section === 'Карта') {
    showMap(fromHistory);
    return;
  }
  if (ui.user?.role === 'admin' && STATE_SECTIONS.includes(section)) {
    ui.pendingStateNavigation = {stateId: ui.lastAdminStateId, tab: section};
    section = 'Государства';
  }
  const view = sectionView(section);
  if (view === 'state' && ui.user?.role !== 'admin' && section === 'Государства') section = ui.lastStateSection;
  if (view === 'state' && section !== 'Государства') ui.lastStateSection = section;
  ui.activeMenuSection = section;
  closeDrawer();
  closeUtilityPopover();
  window.dispatchEvent(new Event('map:close-local-event'));
  $('app-page').hidden = false;
  document.body.dataset.view = view;
  updateTopNavigation(view);
  syncRetroShell();
  $('calendar-popover').hidden = true;
  $('calendar-toggle').setAttribute('aria-expanded', 'false');
  const tabs = $('page-tabs'),
    picker = $('page-tab-picker'),
    tabSelect = $('page-tab-select'),
    heading = $('page-heading'),
    content = $('menu-section');
  const isState = view === 'state';
  const isMaster = section === 'Мастерская';
  heading.innerHTML =
    `<div><span class="page-eyebrow">` +
    `${isState ? 'УПРАВЛЕНИЕ ГОСУДАРСТВОМ' : isMaster ? 'РАБОЧЕЕ ПРОСТРАНСТВО' : 'FAUXLORE'}` +
    `</span><h1>` +
    `${escape(isState ? 'Государство' : section)}` +
    `</h1></div>`;
  tabs.hidden = !isState || ui.user?.role === 'admin';
  picker.hidden = tabs.hidden;
  if (!tabs.hidden) {
    tabs.innerHTML = STATE_SECTIONS.map(
      name =>
        `<button type="button" data-state-section="` +
        `${escape(name)}` +
        `" class="` +
        `${name === section ? 'active' : ''}` +
        `" ` +
        `${name === section ? 'aria-current="page"' : ''}` +
        `>` +
        `${name === 'Статистика' ? 'Обзор' : escape(name)}` +
        `</button>`,
    ).join('');
    tabs.querySelectorAll('[data-state-section]').forEach(
      button =>
        (button.onclick = () => {
          if (confirmLeaveEdits()) renderMenu(button.dataset.stateSection);
        }),
    );
    tabSelect.innerHTML = STATE_SECTIONS.map(
      name =>
        `<option value="` +
        `${escape(name)}` +
        `" ` +
        `${name === section ? 'selected' : ''}` +
        `>` +
        `${name === 'Статистика' ? 'Обзор' : escape(name)}` +
        `</option>`,
    ).join('');
    tabSelect.onchange = () => {
      if (confirmLeaveEdits()) renderMenu(tabSelect.value);
      else tabSelect.value = section;
    };
  } else {
    tabs.replaceChildren();
    tabSelect.replaceChildren();
  }
  content.replaceChildren();
  // В ретро-каркасе страница прокручивается не #app-page, а .retro-main.
  $('app-page').scrollTop = 0;
  document.querySelector('#retro-main')?.scrollTo({top: 0, left: 0});
  const nextHash =
    section === 'Мастерская'
      ? routeHash('Мастерская', null, ui.masterTab)
      : routeHash(
          section,
          section === 'Государства' ? ui.pendingStateNavigation?.stateId || ui.lastAdminStateId : null,
          ui.pendingStateNavigation?.tab || ui.lastAdminStateTab,
        );
  if (!fromHistory && location.hash !== nextHash) history.pushState({section}, '', nextHash);
  document.title = `${isState ? (section === 'Статистика' ? 'Обзор' : section) : section} — Sixième Terre`;
  if (section === 'Профиль') renderProfile(content);
  else if (section === 'Мастерская') void renderMasterPage(content, ui.masterTab);
  else if (section === 'Стена')
    void renderWall(content, ui.user, () => window.dispatchEvent(new Event('state:resources-changed')), {
      topic: ui.wallRouteTopic,
      onTopic: key => {
        ui.wallRouteTopic = key;
        history.replaceState({section: 'Стена'}, '', routeHash('Стена', null, undefined, key));
      },
    });
  else if (section === 'Государства' && ui.user?.role === 'admin') renderStatesMenu(content);
  else if (section === 'Уведомления' && ui.user) renderNotifications(content);
  else if (section === 'Константы' && ui.user?.role === 'admin') renderEconomyConstants(content);
  else if (STATE_SECTIONS.includes(section) && ui.user) renderPlayerStateSection(content, section);
  else if (isState && !ui.user) {
    content.innerHTML =
      '<div class="empty-page"><h2>Государство</h2><p>Войдите, чтобы открыть игровые ' +
      'данные.</p><button type="button" id="state-login">Войти</button></div>';
    content.querySelector('#state-login').onclick = renderAuth;
  } else if (section === 'Правила и механики') void renderRules(content);
  else
    content.innerHTML =
      `<div class="empty-page"><span class="badge">В РАЗРАБОТКЕ</span><h2>` +
      `${escape(section)}` +
      `</h2><p>Содержание раздела пока не опубликовано.</p></div>`;
}

function retroShellEnabled() {
  return true;
}

function ensureRetroShell() {
  if ($('retro-shell')) return;
  const shell = document.createElement('div');
  shell.id = 'retro-shell';
  shell.hidden = true;
  shell.innerHTML =
    '<div class="retro-body"><aside class="retro-sidebar" id="retro-sidebar"></aside>' +
    '<main class="retro-main" id="retro-main"></main></div>';
  document.body.append(shell);
}

function retroNav(action) {
  if (action === 'reload') {
    location.reload();
    return;
  }
  if (action === 'map') {
    showMap();
    return;
  }
  if (action === 'state') {
    renderMenu(ui.user?.role === 'admin' ? 'Статистика' : ui.lastStateSection);
    return;
  }
  if (action === 'wall') {
    renderMenu('Стена');
    return;
  }
  if (action === 'rules') {
    renderMenu('Правила и механики');
    return;
  }
  if (action === 'master') {
    renderMenu('Мастерская');
    return;
  }
  if (action === 'history') {
    openChangelog();
    return;
  }
  if (STATE_SECTIONS.includes(action)) {
    renderMenu(action);
    return;
  }
}

async function loadRetroShellStates() {
  if (!ui.user || ui.user.role !== 'admin') return;
  if (!ui.retroShellStateRows) {
    try {
      ui.retroShellStateRows = await api('admin/states');
    } catch {
      ui.retroShellStateRows = [];
    }
  }
  const select = $('retro-state-select');
  if (!select) return;
  select.innerHTML =
    (ui.retroShellStateRows || [])
      .map(row => `<option value="${Number(row.id)}">${escape(row.name)}</option>`)
      .join('') || '<option value="">Нет государств</option>';
  const selected = Number(ui.lastAdminStateId) || Number(ui.retroShellStateRows?.[0]?.id) || 0;
  if (selected) select.value = String(selected);
  select.onchange = () => {
    ui.lastAdminStateId = Number(select.value) || null;
    renderMenu(STATE_SECTIONS.includes(ui.lastAdminStateTab) ? ui.lastAdminStateTab : 'Статистика');
  };
}

// Боковое меню ретро-каркаса зависит от раздела: у государства — его подразделы,
// в Мастерской — её вкладки, а на Стене и в Правилах навигация не нужна вовсе
// (эти разделы уже есть в верхней строке).
function retroSidebarMode() {
  if (ui.activeMenuSection === 'Мастерская') return 'master';
  if (
    ui.activeMenuSection === 'Стена' ||
    ui.activeMenuSection === 'Правила и механики' ||
    ui.activeMenuSection === 'Профиль'
  )
    return 'none';
  return 'state';
}

function buildRetroSidebar() {
  const host = $('retro-sidebar');
  if (!host) return;
  const shell = $('retro-shell'),
    mode = retroSidebarMode();
  shell?.classList.toggle('retro-no-sidebar', mode === 'none');
  if (mode === 'none') {
    host.innerHTML = '';
    return;
  }
  if (mode === 'master') {
    const tabs = MASTER_TABS_ADMIN;
    host.innerHTML =
      `<div class="retro-side-title">Мастерская</div><select class="retro-section-select" ` +
      `aria-label="Раздел Мастерской">` +
      `${tabs
        .map(
          ([key, label]) =>
            `<option value="` +
            `${key}` +
            `" ` +
            `${ui.masterTab === key ? 'selected' : ''}` +
            `>` +
            `${escape(label)}` +
            `</option>`,
        )
        .join('')}` +
      `</select><nav class="retro-nav retro-nav-master">` +
      `${tabs
        .map(
          ([key, label]) =>
            `<button type="button" data-retro-master="` +
            `${key}` +
            `" class="` +
            `${ui.masterTab === key ? 'active' : ''}` +
            `" ` +
            `${ui.masterTab === key ? 'aria-current="page"' : ''}` +
            `><i class="retro-dot"></i>` +
            `${escape(label)}` +
            `</button>`,
        )
        .join('')}` +
      `</nav>`;
    // На телефоне вкладки Мастерской выбираются из выпадающего списка.
    host.querySelector('.retro-section-select')?.addEventListener('change', event => {
      document.querySelector(`.master-tabs [data-master-tab="${event.target.value}"]`)?.click();
    });
    host.querySelectorAll('[data-retro-master]').forEach(button => {
      // Переключаем ту же вкладку, что и кнопка в странице: подтверждение
      // несохранённых правок и запись в адрес остаются одними и теми же.
      button.onclick = () => {
        document.querySelector(`.master-tabs [data-master-tab="${button.dataset.retroMaster}"]`)?.click();
      };
    });
    return;
  }
  const sectionState =
    ui.activeMenuSection === 'Государства'
      ? ui.pendingStateNavigation?.tab || ui.lastAdminStateTab || 'Статистика'
      : ui.activeMenuSection;
  const sectionButtons = STATE_SECTIONS.map(
    name =>
      `<button type="button" data-retro-nav="` +
      `${escape(name)}` +
      `" class="` +
      `${sectionState === name ? 'active' : ''}` +
      `"><i class="retro-dot"></i>` +
      `${escape(name)}` +
      `</button>`,
  ).join('');
  const sectionOptions = STATE_SECTIONS.map(
    name =>
      `<option value="` +
      `${escape(name)}` +
      `" ` +
      `${sectionState === name ? 'selected' : ''}` +
      `>` +
      `${escape(name === 'Статистика' ? 'Обзор' : name)}` +
      `</option>`,
  ).join('');
  const extra = [
    ['map', 'Карта'],
    ['wall', 'Стена'],
    ['rules', 'Правила'],
  ];
  if (ui.user?.role === 'admin') extra.push(['master', 'Мастерская']);
  host.innerHTML =
    `${
      ui.user?.role === 'admin'
        ? '<div class="retro-side-title">Государство</div><select id="retro-state-select" aria-' +
          'label="Государство"></select>'
        : ''
    }` +
    `<div class="retro-side-title">Разделы государства</div><select class="retro-section-` +
    `select" aria-label="Раздел государства">` +
    `${sectionOptions}` +
    `</select><nav class="retro-nav retro-nav-sections">` +
    `${sectionButtons}` +
    `</nav><div class="retro-side-title">Сайт</div><nav class="retro-nav retro-nav-site">` +
    `${extra
      .map(
        ([action, label]) =>
          `<button type="button" data-retro-nav="` +
          `${action}` +
          `"><i class="retro-dot"></i>` +
          `${escape(label)}` +
          `</button>`,
      )
      .join('')}` +
    `</nav>`;
  host
    .querySelectorAll('[data-retro-nav]')
    .forEach(button => (button.onclick = () => retroNav(button.dataset.retroNav)));
  host.querySelector('.retro-section-select')?.addEventListener('change', event => renderMenu(event.target.value));
  // Активный раздел в горизонтальной полосе на телефоне прокручиваем к центру.
  host.querySelector('.retro-nav button.active')?.scrollIntoView({block: 'nearest', inline: 'center'});
  void loadRetroShellStates();
}

function updateRetroShellChrome() {
  document.querySelectorAll('#retro-sidebar [data-retro-nav]').forEach(button => {
    button.classList.toggle('active', button.dataset.retroNav === ui.activeMenuSection);
  });
  document.querySelectorAll('#retro-sidebar [data-retro-master]').forEach(button => {
    const active = button.dataset.retroMaster === ui.masterTab;
    button.classList.toggle('active', active);
    if (active) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  });
}

function syncRetroShell() {
  ensureRetroShell();
  const shell = $('retro-shell'),
    main = $('retro-main'),
    page = $('app-page');
  if (!shell || !main || !page) return;
  const on = retroShellEnabled() && document.body.dataset.view !== 'map';
  if (!on) {
    if (page.parentElement === main) document.body.append(page);
    shell.hidden = true;
    document.body.classList.remove('retro-shell-on');
    return;
  }
  if (page.parentElement !== main) main.append(page);
  shell.hidden = false;
  document.body.classList.add('retro-shell-on');
  buildRetroSidebar();
  updateRetroShellChrome();
}

function initTelegramWidget() {
  const widget = $('telegram-widget');
  if (!widget) return;
  const panel = widget.querySelector('.telegram-widget-panel'),
    toggle = widget.querySelector('.telegram-widget-toggle');
  if (!panel || !toggle) return;
  const key = 'fauxlore-telegram-chat-open',
    phone = window.matchMedia('(max-width:760px)');
  let stored = null;
  try {
    stored = localStorage.getItem(key);
  } catch {}
  let explicit = stored === '1' || stored === '0';
  let open = explicit ? stored === '1' : !phone.matches;
  const render = () => {
    widget.dataset.open = open ? 'true' : 'false';
    panel.hidden = !open;
    toggle.hidden = open;
  };
  const setOpen = value => {
    open = value;
    explicit = true;
    try {
      localStorage.setItem(key, value ? '1' : '0');
    } catch {}
    render();
  };
  widget.querySelector('[data-telegram-close]')?.addEventListener('click', () => setOpen(false));
  toggle.addEventListener('click', () => setOpen(true));
  phone.addEventListener?.('change', () => {
    if (!explicit) {
      open = !phone.matches;
      render();
    }
  });
  render();
}

export function initUI(notify) {
  setShowStatus(notify);
  initTelegramWidget();
  updateTopNavigation('map');
  $('app-brand').onclick = () => {
    if (confirmLeaveEdits()) showMap();
  };
  document.querySelectorAll('[data-top-view]').forEach(
    button =>
      (button.onclick = () => {
        const view = button.dataset.topView;
        if (!confirmLeaveEdits()) return;
        if (view === 'map') showMap();
        else if (view === 'state') renderMenu(ui.user?.role === 'admin' ? 'Статистика' : ui.lastStateSection);
        else {
          ui.wallRouteTopic = null;
          renderMenu(view === 'wall' ? 'Стена' : 'Правила и механики');
        }
      }),
  );
  $('header-profile').onclick = () => showUtilityPopover('profile');
  $('header-master')?.addEventListener('click', () => {
    if (confirmLeaveEdits()) renderMenu('Мастерская');
  });
  $('header-notifications').onclick = () => showUtilityPopover('notifications');
  $('header-changelog')?.addEventListener('click', () => void openChangelog());
  $('calendar-toggle').onclick = () => {
    closeUtilityPopover();
    const popover = $('calendar-popover');
    popover.hidden = !popover.hidden;
    $('calendar-toggle').setAttribute('aria-expanded', String(!popover.hidden));
  };
  document.addEventListener('click', event => {
    if (!event.target.closest('.turn-badge')) {
      $('calendar-popover').hidden = true;
      $('calendar-toggle').setAttribute('aria-expanded', 'false');
    }
    if (!event.target.closest('.app-utilities,.utility-popover')) closeUtilityPopover();
  });
  window.addEventListener('popstate', () => {
    const section = sectionFromLocation();
    if (section === 'map') showMap(true);
    else renderMenu(section, true);
  });
  for (const [key, [name, icon, side]] of Object.entries(PANELS)) {
    const button = document.createElement('button');
    button.className = 'dock-button';
    button.id = `panel-${key}`;
    button.dataset.panel = key;
    button.title = name;
    button.setAttribute('aria-label', name);
    button.setAttribute('aria-expanded', 'false');
    button.innerHTML = `<img src="assets/icons/${icon}.svg" alt="">`;
    if (key === 'admin') button.hidden = true;
    button.onclick = () => togglePanel(key);
    $(`${side}-dock`).append(button);
  }
  if (matchMedia('(min-width:768px)').matches) {
    ui.legendOpen = true;
    $('legend-drawer').hidden = false;
    updateDockState();
    queueLayout();
  }
  $('advance-turn').onclick = async () => {
    const button = $('advance-turn');
    if (ui.user?.role !== 'admin' || button.disabled) return;
    if (!confirm('Рассчитать налоги, зачислить их в казны государств и перейти на следующий год и ход?')) return;
    button.disabled = true;
    button.textContent = 'Расчёт…';
    try {
      renderCalendar(
        await api('admin/turn/advance', {
          method: 'POST',
          body: JSON.stringify({expected_year: ui.gameCalendar.year, expected_turn: ui.gameCalendar.turn}),
        }),
      );
      window.dispatchEvent(new Event('state:resources-changed'));
      emit('map:refresh');
      showStatus('Налоги начислены, содержание армии оплачено, долг обновлён; год и ход увеличены на 1', 5000);
    } catch (error) {
      showStatus(error.message, 6000);
    } finally {
      button.disabled = false;
      button.textContent = 'Сменить ход';
    }
  };
  $('close-drawer').onclick = closeDrawer;
  $('close-legend').onclick = closeLegend;
  $('close-modal').onclick = () => $('modal').close();
  $('modal').addEventListener('click', e => {
    if (e.target === $('modal')) $('modal').close();
  });
  const observer = new ResizeObserver(queueLayout);
  observer.observe($('selection'));
  observer.observe($('map-scale'));
  // Высота шапки в ретро-режиме зависит от содержимого, поэтому следим за ней.
  const headerEl = document.querySelector('.app-header');
  if (headerEl)
    new ResizeObserver(() => {
      syncHeaderHeight();
      queueLayout();
    }).observe(headerEl);
  window.addEventListener('resize', queueLayout);
  window.addEventListener('keydown', e => {
    if (e.key === 'Escape') {
      closeAllDrawers();
      emit('map:tool', '');
      ui.toolMode = '';
    }
  });
  window.addEventListener('tools:result', e => {
    ui.lastToolResult = e.detail;
    if ($('tool-result')) $('tool-result').textContent = e.detail;
    queueLayout();
  });
}

function renderCalendar(calendar) {
  ui.gameCalendar = {year: Number(calendar.year), turn: Number(calendar.turn)};
  const season = ui.gameCalendar.turn % 2 ? 'Тёплый' : 'Холодный';
  const label =
    `${ui.gameCalendar.year.toLocaleString('ru-RU')}` +
    ` год · Ход ` +
    `${ui.gameCalendar.turn.toLocaleString('ru-RU')}` +
    ` · ` +
    `${season}`;
  $('calendar-label').textContent = label;
  $('calendar-detail').textContent = `${label} сезон`;
}

export function hydrateUI(data) {
  ui.mapDataRevision = String(data.data_revision || 0);
  ui.mapLiveRevision = String(data.live_revision || 0);
  ui.categories = data.categories;
  ui.allProvinces = data.provinces;
  if (data.resource_slots) ui.allProvinces.forEach(p => (p.slots = data.resource_slots[p.id] || null));
  if (data.state_cities)
    ui.allProvinces.forEach(p => {
      const info = p.layers?.states?.id != null ? data.state_cities[String(p.layers.states.id)] : null;
      p.city_count = info?.count ?? null;
      p.city_limit = info?.limit ?? null;
    });
  ui.provinceAdjacency = data.adjacency || {};
  ui.mapMarkers = data.markers || [];
  ui.activeColonies = data.colonies || [];
  if (ui.legendOpen) renderLegend();
  emit('map:settings', settings);
  api('game/calendar')
    .then(renderCalendar)
    .catch(e => showStatus(e.message, 4000));
  api('auth/me')
    .then(async result => {
      await acceptUser(result.user);
      const section = sectionFromLocation();
      if (section !== 'map') renderMenu(section, true);
    })
    .catch(e => showStatus(e.message, 4000));
}

window.addEventListener('ui:open-province', e => {
  const id = Number(e.detail?.id),
    stateId = Number(e.detail?.stateId);
  if (!id || !stateId) return;
  if (ui.user?.role === 'admin') {
    ui.lastAdminStateId = stateId;
    ui.pendingStateNavigation = {stateId, tab: 'Провинции'};
    ui.pendingProvinceId = id;
    renderMenu('Государства');
  } else if (ui.user?.state_ids?.includes(stateId)) {
    ui.pendingProvinceId = id;
    renderMenu('Провинции');
  }
});

window.addEventListener('application:province-picked', e => {
  if (!ui.applicationDraft || !ui.applicationPickMode) return;
  const province = e.detail;
  if (ui.applicationPickMode === 'capital') {
    ui.applicationDraft.capital_province_id = Number(province.id);
    ui.applicationDraft.capital_x = Number(province.x);
    ui.applicationDraft.capital_y = Number(province.y);
    ui.applicationPickMode = null;
    emit('application:pick', null);
    showStatus('Точка столицы сохранена в анкете.', 2500);
    renderMenu('Профиль');
    return;
  }
  const id = Number(province.id),
    ids = ui.applicationDraft.province_ids,
    limit = Number(ui.applicationSettings.province_limit) || 15;
  if (ids.includes(id)) ui.applicationDraft.province_ids = ids.filter(value => Number(value) !== id);
  else if (ids.length >= limit) {
    showStatus('Можно выбрать не более ' + limit + ' провинций', 3000);
    return;
  } else ui.applicationDraft.province_ids = [...ids, id];
  if (!ui.applicationDraft.province_ids.includes(Number(ui.applicationDraft.capital_province_id))) {
    ui.applicationDraft.capital_province_id = null;
    ui.applicationDraft.capital_x = null;
    ui.applicationDraft.capital_y = null;
  }
  emit('application:selection-updated', {ids: ui.applicationDraft.province_ids});
  if (ui.applicationDraft.province_ids.length >= limit) {
    ui.applicationPickMode = null;
    emit('application:pick', null);
    showStatus(
      'Выбрано ' +
        limit +
        ' ' +
        pluralRu(limit, 'провинция', 'провинции', 'провинций') +
        '. Проверьте связность и выберите столицу.',
      3500,
    );
    renderMenu('Профиль');
  }
});

window.addEventListener('state:resources-changed', () => {
  void refreshHeaderResources();
});

// Мосты для доменных модулей: они вызывают навигацию и оболочку через uiActions.
Object.assign(uiActions, {
  closeUtilityPopover,
  confirmLeaveEdits,
  hasUnsavedStateEdits,
  loadRetroShellStates,
  openModal,
  renderAuth,
  renderMenu,
  renderStatesContent,
  routeHash,
  showMap,
  syncRetroShell,
  updateRetroShellChrome,
});

export {
  LAYERS,
  TERRAIN_FIELD_CONFIG,
  TERRAIN_FIELD_LAYERS,
  terrainFieldLabel,
  settings,
  isAdminEditing,
  isAdmin,
  isAdminPainting,
  canRenameProvince,
  canRenameMarker,
  getCategories,
  api,
  loadInitialMap,
  consistentProvinceProjectionApi,
} from './ui-core.js?v=battle-icon-expiry-20261221';
