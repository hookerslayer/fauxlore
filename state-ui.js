// Страницы государства: обзор, провинции, династия, модификаторы, журнал,
// рейтинг и производство. Вкладки экономики, торговли и дипломатии — в своих модулях.
import {renderStateModifierTab} from './state-modifiers-ui.js?v=population-losses-modular-20261220';
import {
  bindStateEmblem,
  renderColonizationMissions,
  renderStateJournal,
  renderStateRatings,
  renderTurnLimits,
} from './state-panels-ui.js?v=population-losses-modular-20261220';
import {renderDynasticDiplomacy} from './diplomacy-ui.js?v=population-losses-modular-20261220';
import {
  loadStateFinances,
  loadTaxEditor,
  productionTableHtml,
  renderStateEconomy,
} from './economy-ui.js?v=population-losses-modular-20261220';
import {renderMilitaryPanel} from './military-ui.js?v=population-losses-modular-20261220';
import {renderStateDynastyTab} from './state-dynasty-ui.js?v=population-losses-modular-20261220';
import {bindProvinceNameEditor} from './state-province-names-ui.js?v=population-losses-modular-20261220';
import {stateDevelopmentGrowthApi} from './supabase-api.js?v=population-losses-modular-20261220';
import {renderTradeDashboard} from './trade-ui.js?v=population-losses-modular-20261220';
import {
  $,
  STATE_SECTIONS,
  api,
  canRenameProvince,
  emit,
  escape,
  showProjectionRetry,
  showStatus,
  stateProvinceProjectionApi,
  ui,
  uiActions,
} from './ui-core.js?v=population-losses-modular-20261220';
import {refreshStateView} from './view-state.js?v=quiet-refresh-20261031';

export function renderStateDetails(host, state, tab, provinces, isAdmin, cachedIndicators = null) {
  const renderedRevision = {data: ui.mapDataRevision, live: ui.mapLiveRevision};
  let staleNoticeShown = false;
  const ensureCurrentStateSnapshot = anchor => {
    if (renderedRevision.data === ui.mapDataRevision && renderedRevision.live === ui.mapLiveRevision) return true;
    if (!staleNoticeShown && anchor?.isConnected) {
      staleNoticeShown = true;
      showProjectionRetry(anchor, 'Данные государства обновились; редактирование не будет прервано.', () => {
        if (
          uiActions.hasUnsavedStateEdits(host) ||
          (host.contains(document.activeElement) && document.activeElement.matches('input,select,textarea'))
        )
          return false;
        const latest = ui.allProvinces.filter(
          p => p.kind === 'land' && (Number(p.layers?.states?.id) === Number(state.id) || p.occupation === state.name),
        );
        refreshStateView(host, () => renderStateDetails(host, state, tab, latest, isAdmin));
      });
    }
    return false;
  };
  if (tab === 'Провинции')
    provinces = [...provinces].sort(
      (a, b) =>
        (['Столичная', 'Столица'].includes(a.province_type) ? 0 : 1) -
          (['Столичная', 'Столица'].includes(b.province_type) ? 0 : 1) || Number(a.id) - Number(b.id),
    );
  if (isAdmin) {
    const pageTitle = $('page-heading')?.querySelector('h1');
    if (pageTitle) pageTitle.textContent = state.name;
    document.title = `${state.name} — Sixième Terre`;
  }
  const ownedProvinces = provinces.filter(p => Number(p.layers?.states?.id) === Number(state.id));
  const population = ownedProvinces.reduce((sum, p) => sum + Number(p.population || 0), 0);
  const productionRows = [];
  const crime = Number(state.crime ?? provinces.find(p => p.layers?.states?.crime != null)?.layers.states.crime ?? 0.2);
  const groupStats = (layer, official) => {
    const groups = new Map();
    for (const province of ownedProvinces) {
      const name = province.layers?.[layer]?.name;
      if (!name) continue;
      if (!groups.has(name)) groups.set(name, {name, population: 0, provinceCount: 0});
      const item = groups.get(name);
      item.population += Number(province.population) || 0;
      item.provinceCount++;
    }
    const total = [...groups.values()].reduce((sum, item) => sum + item.population, 0);
    return [...groups.values()]
      .sort((a, b) => b.population - a.population || a.name.localeCompare(b.name, 'ru'))
      .map(item => ({
        ...item,
        status: item.name === official ? 'Официальная' : '—',
        share: total ? item.population / total : 0,
      }));
  };
  const principles = state.principles || {};
  const estateStatuses = {
    authority: {
      Династия: ['Ключевое', 'Значимое', 'Бесправное', 'Бесправное'],
      Магистрат: ['Значимое', 'Ключевое', 'Ключевое', 'Бесправное'],
      Клир: ['Бесправное', 'Ключевое', 'Бесправное', 'Бесправное'],
      Диктат: ['Бесправное', 'Значимое', 'Бесправное', 'Бесправное'],
      Вече: ['Бесправное', 'Значимое', 'Значимое', 'Ключевое'],
    },
    economy: {
      Крепостничество: ['Ключевое', '—', '—', 'Бесправное'],
      Гильдии: ['—', '—', 'Ключевое', '—'],
      Адмиралтейство: ['—', '—', 'Ключевое', '—'],
      Корсарство: ['—', '—', 'Значимое', '—'],
      Работорговля: ['—', '—', '—', 'Бесправное'],
    },
  };
  const estateOrder = ['Знать', 'Духовенство', 'Горожане', 'Крестьяне'];
  const estateStatus = name => {
    const index = estateOrder.indexOf(name);
    const economic = estateStatuses.economy[principles.economy]?.[index];
    return economic && economic !== '—' ? economic : estateStatuses.authority[principles.authority]?.[index] || '—';
  };
  const allEstateStats = (tab === 'Статистика' ? ['Знать', 'Духовенство', 'Горожане', 'Крестьяне'] : []).map(name => ({
    name,
  }));
  const estateStats = allEstateStats;
  const pct = value =>
    `${(value * 100).toLocaleString('ru-RU', {minimumFractionDigits: 1, maximumFractionDigits: 1})}%`;
  const stabilityHint = 'Вклад группы в стабильность государства; знак показывает повышение или снижение';
  const groupTable = (title, rows, groupType) =>
    `<h4>` +
    `${title}` +
    `</h4><div class="table-scroll"><table class="state-data-table group-status-table">` +
    `<thead><tr><th>Название</th><th>Статус</th><th>Население</th><th>Доля</th><th>` +
    `Лояльность</th><th title="` +
    `${stabilityHint}` +
    `">Стабилизация</th></tr></thead><tbody>` +
    `${
      rows.length
        ? rows
            .map(row => {
              const layer = groupType === 'race' ? 'races' : 'religions',
                key = ui.categories.find(c => c.layer === layer && c.name === row.name)?.id;
              return (
                `<tr><td>` +
                `${escape(row.name)}` +
                `</td><td><select class="group-status-inline" data-group-status="` +
                `${groupType}` +
                `:` +
                `${key}` +
                `" data-group-type="` +
                `${groupType}` +
                `" data-group-id="` +
                `${Number(key)}` +
                `" aria-label="Статус группы ` +
                `${escape(row.name)}` +
                `"><option disabled>Официальная</option><option>Признание</option><option>` +
                `Невмешательство</option><option>Ассимиляция</option><option>Истребление</option></` +
                `select></td><td>` +
                `${row.population.toLocaleString('ru-RU')}` +
                `</td><td>` +
                `${pct(row.share)}` +
                `</td><td data-politics-loyalty="` +
                `${groupType}` +
                `:` +
                `${key}` +
                `">…</td><td data-politics-stability="` +
                `${groupType}` +
                `:` +
                `${key}` +
                `" title="` +
                `${stabilityHint}` +
                `">—</td></tr>`
              );
            })
            .join('')
        : `<tr><td colspan="6" class="hint">Нет назначенных значений.</td></tr>`
    }` +
    `</tbody></table></div>`;
  const principleLabels = {
    authority: 'Источник власти',
    structure: 'Структура владения',
    economy: 'Экономический уклад',
    military: 'Военная доктрина',
  };
  let detail = '';
  if (tab === 'Статистика') {
    const estatesTable = estateStats.length
      ? `<div class="table-scroll"><table class="state-data-table"><thead><tr><th>Сословие</` +
        `th><th>Статус</th><th>Население</th><th>Влияние</th><th>Лояльность</th><th title="` +
        `${stabilityHint}` +
        `">Стабилизация</th><th>Ставка, G/житель</th></tr></thead><tbody>` +
        `${estateStats
          .map(
            item =>
              `<tr><td>` +
              `${escape(item.name)}` +
              `</td><td data-politics-status="estate:` +
              `${escape(item.name)}` +
              `">` +
              `${estateStatus(item.name)}` +
              `</td><td data-estate-population="` +
              `${escape(item.name)}` +
              `">…</td><td data-estate-influence="` +
              `${escape(item.name)}` +
              `">—</td><td data-politics-loyalty="estate:` +
              `${escape(item.name)}` +
              `">…</td><td data-politics-stability="estate:` +
              `${escape(item.name)}` +
              `" title="` +
              `${stabilityHint}` +
              `">—</td><td><input class="tax-rate-inline" type="number" min="0" max="10000" ` +
              `step="1" disabled data-tax-estate="` +
              `${escape(item.name)}` +
              `" aria-label="Ставка налога сословия ` +
              `${escape(item.name)}` +
              `"></td></tr>`,
          )
          .join('')}` +
        `</tbody></table></div>`
      : '<div class="table-scroll"><table class="state-data-table"><tbody><tr><td ' +
        'class="hint">У государства пока нет населения.</td></tr></tbody></table></div>';
    detail =
      `<div class="state-identity"><div class="state-emblem-frame"><div class="state-` +
      `emblem-placeholder" data-emblem-placeholder>Символика<br>не загружена</div><img ` +
      `class="state-emblem-image" data-state-emblem alt="Символика государства" hidden>` +
      `${
        isAdmin
          ? `<button type="button" class="state-emblem-edit" data-emblem-toggle aria-` +
            `label="Редактировать символику" title="Редактировать символику"><svg viewBox="0 0 ` +
            `24 24" aria-hidden="true"><path d="M3 17.25V21h3.75L17.81 9.94l-3.75-3.75L3 ` +
            `17.25zM20.71 7.04a1 1 0 0 0 0-1.41l-2.34-2.34a1 1 0 0 0-1.41 0l-1.83 1.83 3.75 3.75 ` +
            `1.83-1.83z"/></svg></button><div class="state-emblem-menu" data-emblem-menu hidden>` +
            `<button type="button" data-emblem-change>Загрузить / сменить</button><button ` +
            `type="button" class="danger-button" data-emblem-delete hidden>Удалить символику</` +
            `button></div><input type="file" data-emblem-file accept="image/jpeg,image/png,image/` +
            `webp" hidden>`
          : ''
      }` +
      `</div><div class="state-identity-facts"><div><small>Текущий правитель</small>` +
      `<strong data-current-ruler>Загружаю…</strong><small>Форма правления</small><strong>` +
      `${escape(state.form_name || 'Не задана')}` +
      `</strong></div><div><small>Официальная раса</small><strong>` +
      `${escape(state.official_race || '—')}` +
      `</strong><small>Официальная религия</small><strong>` +
      `${escape(state.official_religion || '—')}` +
      `</strong></div></div></div><div data-turn-limits class="state-turn-limits"><p ` +
      `class="hint">Загружаю лимиты хода…</p></div><div class="state-dashboard-top">` +
      `<section class="state-dashboard-card"><h4>Состояние государства</h4><div ` +
      `class="state-condition-list"><div><small>Лимит развития</small><strong data-` +
      `indicator="development_limit">…</strong></div><div><small title="Сумма развития ` +
      `всех провинций без весов. Перегруз для потолка контроля считается по нагрузке с ` +
      `весами типов провинций.">Совокупное развитие</small><strong data-` +
      `indicator="total_development">…</strong></div><div><small>Города</small><strong ` +
      `data-city-count>…</strong></div><div><small title="Взвешенная сумма развития: ` +
      `Поселение — 0,5, Городок — 0,75, Город — 1, Колония и Столица — 0. Превышение ` +
      `лимита снижает потолок контроля на периферии.">Нагрузка на управление</small>` +
      `<strong data-management-overload>…</strong></div><div><small>Стабильность ` +
      `государства</small><strong data-state-stability>—</strong></div><div><small>` +
      `Эффективность налогообложения</small><strong data-effective-tax-efficiency>—</` +
      `strong></div><div class="state-condition-percent"><small>Коррупция</small><strong ` +
      `data-indicator-percent="corruption">…</strong><small data-corruption-last-change></` +
      `small></div><div class="state-condition-percent"><small>Преступность</small><strong ` +
      `data-indicator-percent="crime">…</strong><small data-crime-last-change></small></` +
      `div></div><p class="hint" data-indicator-warning></p></section><section ` +
      `class="state-dashboard-card"><h4>Население</h4><div class="table-scroll"><table ` +
      `class="state-data-table state-population-table"><thead><tr><th>Показатель</th><th>` +
      `Численность</th></tr></thead><tbody><tr><td>Городское</td><td><span data-` +
      `indicator="urban_population">…</span></td></tr><tr><td>Сельское</td><td><span data-` +
      `indicator="rural_population">…</span></td></tr><tr><td>Общее</td><td data-` +
      `indicator="population">…</td></tr><tr><td>Урбанизация</td><td data-indicator-` +
      `percent="urbanization">…</td></tr><tr><td>Влияние на прирост (порог <span data-` +
      `urbanization-threshold>15</span>%)</td><td data-urbanization-effect>…</td></tr><tr>` +
      `<td>Влияние преступности на прирост</td><td data-crime-population-effect>…</td></tr>` +
      `<tr><td>Расчётный прирост</td><td data-indicator="population_growth">…</td></tr></` +
      `tbody></table></div></section></div><div class="state-dashboard-finances" data-` +
      `state-finances><section class="state-dashboard-card"><h4>Казна</h4><div ` +
      `class="hint">Загружаю…</div></section><section class="state-dashboard-card"><h4>` +
      `Престиж</h4><div class="hint">Загружаю…</div></section></div><h4>Сословия</h4>` +
      `${estatesTable}` +
      `${groupTable('Расы', groupStats('races', state.official_race), 'race')}` +
      `${groupTable('Религии', groupStats('religions', state.official_religion), 'religion')}` +
      `<p class="hint">Вес сословия учитывает его долю населения в каждой провинции; ` +
      `оккупант получает 50% веса. Влияние считается по четырём сословиям. Лояльность ` +
      `учитывает влияние, амбиции статуса и отклонение налоговой нагрузки от базовой. </p>` +
      `<p class="hint">Налоговая ставка сословия: 3 ОП за изменённую ставку. Статус расы ` +
      `или религии: 10 ОП за изменённую группу. Ставки и статусы меняются не чаще раза за ` +
      `ход; администратору бесплатно.</p><div class="inline-actions"><button type="button" ` +
      `class="primary" data-tax-save-all disabled>Сохранить</button><span class="hint" ` +
      `data-tax-cost></span></div><p class="form-message" data-tax-save-message ` +
      `role="status"></p>`;
  }
  if (tab === 'Экономика') detail = '<div data-state-economy><p class="hint">Загружаю финансовые показатели…</p></div>';
  else if (tab === 'Власть и династия')
    detail =
      `<div class="state-power-grid ` +
      `${isAdmin ? 'admin' : ''}` +
      `"><div class="state-power-overview"><div class="government-card"><small>Форма ` +
      `правления</small><strong>` +
      `${escape(state.form_name || 'Не задана')}` +
      `</strong></div><div class="state-principles-grid">` +
      `${
        Object.entries(principles)
          .sort(
            ([a], [b]) =>
              ['authority', 'structure', 'economy', 'military'].indexOf(a) -
              ['authority', 'structure', 'economy', 'military'].indexOf(b),
          )
          .map(
            ([key, value]) =>
              `<p><span>${escape(principleLabels[key] || key)}</span><strong>${escape(value)}</strong></p>`,
          )
          .join('') || '<p class="hint">Принципы государства не заданы.</p>'
      }` +
      `</div></div><div data-succession-panel><p class="hint">Загружаю сведения о передаче ` +
      `власти…</p></div></div><div class="state-power-content" data-family-table><p ` +
      `class="hint">Загружаю правителя, семью и браки…</p></div>`;
  else if (tab === 'Провинции')
    detail =
      `<p class="hint">Территорий государства: ` +
      `${Number(state.province_count ?? ownedProvinces.length).toLocaleString('ru-RU')}` +
      `; оккупировано у других государств: ` +
      `${provinces.filter(p => p.occupation === state.name && p.layers?.states?.name !== state.name).length}` +
      `. Рекрутский прирост — пополнение за ход, лимит — вместимость набора. Оккупант ` +
      `получает 50% экономических показателей провинции. Нажмите заголовок, чтобы ` +
      `отсортировать таблицу. В таблице указан действующий контроль — минимум из текущего ` +
      `контроля и потолка КМ. Потолок зависит от типа провинции и перегруза лимита: ` +
      `Столица и Город защищают себя и соседние земли, Городок — только себя.</p><div ` +
      `class="table-scroll provinces-table-scroll"><table class="state-data-table ` +
      `provinces-data-table"><thead><tr>` +
      `${[
        'Название провинции',
        'ID',
        'Раса',
        'Религия',
        'Тип пров.',
        'Торговый статус',
        'Ресурсы',
        'Население',
        'Рост населения',
        'Ценность',
        'Контроль, %',
        'Налоги',
        'Торг. влияние',
        'Производство, G',
        'Прирост рекр.',
        'Лимит рекр.',
        'Ассимиляция расы',
        'Ассимиляция религии',
        'Развитие, ур.',
        'Рост развития, ур./ход',
      ]
        .map(
          (label, index) =>
            `<th><button type="button" class="province-sort-button" data-sort-column="` +
            `${index}` +
            `" aria-label="Сортировать по столбцу ` +
            `${label}` +
            `">` +
            `${label}` +
            `<span aria-hidden="true"> ↕</span></button></th>`,
        )
        .join('')}` +
      `</tr></thead><tbody>` +
      `${
        provinces.length
          ? provinces
              .map(p => {
                const economy = {
                    populationGrowth: null,
                    taxes: null,
                    tradeInfluence: null,
                    production: null,
                    recruitGrowth: null,
                    recruitLimit: null,
                  },
                  value = null,
                  occupied = p.occupation === state.name && p.layers?.states?.name !== state.name;
                return (
                  `<tr class="` +
                  `${occupied ? 'occupied-province-row' : ''}` +
                  `"><td>` +
                  `${escape(p.name || '—')}` +
                  `${occupied ? ' · Оккупирована' : ''}` +
                  `</td><td>` +
                  `${p.id}` +
                  `</td><td>` +
                  `${escape(p.layers?.races?.name || '—')}` +
                  `</td><td>` +
                  `${escape(p.layers?.religions?.name || '—')}` +
                  `</td><td>` +
                  `${escape(p.province_class || p.province_type || '—')}` +
                  `</td><td>` +
                  `${escape(p.trade_status || 'Отсутствует')}` +
                  `</td><td>` +
                  `${
                    (p.slots || []).some(Boolean)
                      ? p.slots
                          .slice(0, 3)
                          .map((name, index) => (name ? `${index + 1}. ${escape(name)}` : null))
                          .filter(Boolean)
                          .join(' · ')
                      : '—'
                  }` +
                  `</td><td>` +
                  `${Number(p.population || 0).toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${economy.populationGrowth === null ? '—' : economy.populationGrowth.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${value === null ? '—' : value.toLocaleString('ru-RU')}` +
                  `</td><td>…</td><td>` +
                  `${economy.taxes === null ? '—' : economy.taxes.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${economy.tradeInfluence === null ? '—' : economy.tradeInfluence.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${economy.production === null ? '—' : economy.production.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${economy.recruitGrowth === null ? '—' : economy.recruitGrowth.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${economy.recruitLimit === null ? '—' : economy.recruitLimit.toLocaleString('ru-RU')}` +
                  `</td><td>` +
                  `${Number(p.race_assimilation_turns) > 0 ? `${Number(p.race_assimilation_turns)}` + ` ход.` : '—'}` +
                  `</td><td>` +
                  `${
                    Number(p.religion_assimilation_turns) > 0
                      ? `${Number(p.religion_assimilation_turns)}` + ` ход.`
                      : '—'
                  }` +
                  `</td><td>` +
                  `${p.development == null ? '—' : Number(p.development).toLocaleString('ru-RU')}` +
                  `</td><td data-development-growth>—</td></tr>`
                );
              })
              .join('')
          : '<tr><td colspan="20" class="hint">У государства пока нет провинций.</td></tr>'
      }` +
      `</tbody></table></div>`;
  else if (tab === 'Экономика')
    detail = `<div data-state-economy><p class="hint">Загружаю финансовые показатели…</p></div>`;
  else if (tab === 'Дипломатия')
    detail = `<div data-state-diplomacy><p class="hint">Загружаю дипломатические предложения…</p></div>`;
  else if (tab === 'Военное дело') detail = `<div data-state-military><p class="hint">Загружаю военное дело…</p></div>`;
  else if (tab === 'Торговля') detail = `<div data-state-trade><p class="hint">Загружаю торговые данные…</p></div>`;
  else if (tab === 'Модификаторы')
    detail = `<div data-state-modifiers><p class="hint">Загружаю действующие модификаторы…</p></div>`;
  else if (tab === 'Журнал') detail = `<div data-state-journal><p class="hint">Загружаю журнал…</p></div>`;
  else if (tab === 'Рейтинг') detail = '<div data-state-ratings><p class="hint">Загружаю рейтинг…</p></div>';
  else if (tab === 'Производство')
    detail = '<div data-state-production><p class="hint">Загружаю производство…</p></div>';
  if (!detail)
    detail =
      `<div class="empty-page"><span class="badge">В РАЗРАБОТКЕ</span><h2>` +
      `${escape(tab)}` +
      `</h2><p>Содержание раздела пока не опубликовано.</p></div>`;
  host.innerHTML =
    `<div class="state-menu stack">` +
    `${isAdmin ? '<button id="state-create-open" type="button">Создать NPC государство</button>' : ''}` +
    `${!isAdmin ? `<div class="state-heading"><h3>` + `${escape(state.name)}` + `</h3></div>` : ''}` +
    `${
      isAdmin
        ? `<nav class="state-subtabs state-section-tabs" aria-label="Разделы государства">` +
          `${STATE_SECTIONS.map(
            name =>
              `<button type="button" data-state-tab="` +
              `${escape(name)}` +
              `" class="` +
              `${name === tab ? 'active' : ''}` +
              `">` +
              `${name === 'Статистика' ? 'Обзор' : escape(name)}` +
              `</button>`,
          ).join('')}` +
          `</nav>`
        : ''
    }` +
    `<section class="state-detail"><h3>` +
    `${escape(tab === 'Статистика' ? 'Обзор' : tab)}` +
    `</h3>` +
    `${detail}` +
    `</section></div>`;
  if (tab === 'Модификаторы') void renderStateModifierTab(host, state, provinces, isAdmin);
  if (tab === 'Статистика') void renderTurnLimits(host.querySelector('[data-turn-limits]'), Number(state.id));
  if (tab === 'Статистика') {
    const cityProvince = provinces.find(p => p.city_limit != null);
    const cityTarget = host.querySelector('[data-city-count]');
    if (cityTarget)
      cityTarget.textContent = cityProvince
        ? `${Number(cityProvince.city_count || 0)} / ${Number(cityProvince.city_limit)}`
        : '—';
  }
  if (tab === 'Журнал') void renderStateJournal(host.querySelector('[data-state-journal]'), Number(state.id));
  if (tab === 'Рейтинг') void renderStateRatings(host.querySelector('[data-state-ratings]'));
  if (isAdmin) {
    const picker = document.createElement('label');
    picker.className = 'page-tab-picker';
    picker.innerHTML =
      `<span>Раздел государства</span><select aria-label="Раздел государства">` +
      `${STATE_SECTIONS.map(
        name =>
          `<option value="` +
          `${escape(name)}` +
          `" ` +
          `${name === tab ? 'selected' : ''}` +
          `>` +
          `${name === 'Статистика' ? 'Обзор' : escape(name)}` +
          `</option>`,
      ).join('')}` +
      `</select>`;
    host.querySelector('.state-subtabs').after(picker);
    picker.querySelector('select').onchange = event => {
      if (uiActions.confirmLeaveEdits()) uiActions.renderStatesContent(host, state.id, event.target.value);
      else event.target.value = tab;
    };
  }
  if (tab === 'Статистика') {
    const root = host.querySelector('.state-detail'),
      identity = root.querySelector('.state-identity'),
      finances = root.querySelector('[data-state-finances]');
    if (identity && finances) identity.append(finances);
    const urbanCell = root.querySelector('[data-indicator-percent="urbanization"]');
    if (urbanCell) {
      urbanCell.closest('tr').remove();
      const metric = document.createElement('div');
      metric.innerHTML = '<small>Урбанизация</small><strong data-indicator-percent="urbanization">…</strong>';
      root.querySelector('.state-condition-list')?.append(metric);
    }
    const estateHeading = [...root.children].find(
      node => node.tagName === 'H4' && node.textContent.trim() === 'Сословия',
    );
    if (estateHeading) {
      const more = document.createElement('details');
      more.className = 'overview-details';
      const summary = document.createElement('summary');
      summary.textContent = 'Сословия и налоговые ставки';
      more.append(summary);
      let node = estateHeading;
      while (node) {
        const next = node.nextSibling;
        more.append(node);
        node = next;
      }
      root.append(more);
    }
  }
  if (tab === 'Провинции') {
    void renderColonizationMissions(host.querySelector('.state-detail'), Number(state.id));
    const hint = host.querySelector('.state-detail > p.hint');
    hint?.remove();
  }
  if (tab === 'Провинции') bindProvinceNameEditor(host, state, provinces, isAdmin);
  if (tab === 'Статистика') {
    loadStateFinances(host, Number(state.id), isAdmin);
    loadTaxEditor(host, Number(state.id), isAdmin);
  }
  if (tab === 'Экономика')
    renderStateEconomy(
      host,
      Number(state.id),
      isAdmin,
      () => renderStateDetails(host, state, tab, provinces, isAdmin),
      cachedIndicators,
    );
  if (tab === 'Дипломатия')
    renderDynasticDiplomacy(host.querySelector('[data-state-diplomacy]'), {stateId: Number(state.id)});
  if (tab === 'Военное дело')
    void renderMilitaryPanel(host.querySelector('[data-state-military]'), {
      stateId: Number(state.id),
      notify: message => showStatus(message, 4000),
      onMapChange: () => emit('map:refresh'),
    });
  if (tab === 'Торговля')
    renderTradeDashboard(host.querySelector('[data-state-trade]'), Number(state.id), productionRows, state.name);
  if (tab === 'Производство') {
    const target = host.querySelector('[data-state-production]');
    api(`${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/resource-forecast`)
      .then(result => {
        if (!target?.isConnected) return;
        const rows = result.rows || [];
        target.innerHTML = productionTableHtml(rows, Number(state.crime ?? 0.2));
      })
      .catch(error => {
        if (target?.isConnected) target.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
      });
  }
  if (tab === 'Власть и династия')
    renderStateDynastyTab(host, state, isAdmin, provinces, tab, () =>
      renderStateDetails(host, state, tab, provinces, isAdmin),
    );
  if (tab === 'Статистика') {
    bindStateEmblem(host, state, isAdmin);
    const overviewRoot = host.querySelector('.state-detail');
    const indicatorPath = `${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/indicators`;
    const applyIndicators = data => {
      if (!overviewRoot?.isConnected || host.querySelector('.state-detail') !== overviewRoot) return;
      host.querySelectorAll('[data-indicator]').forEach(cell => {
        const value = data[cell.dataset.indicator];
        cell.textContent =
          value == null
            ? '—'
            : Number(value).toLocaleString('ru-RU', {
                maximumFractionDigits: cell.dataset.indicator.endsWith('multiplier') ? 3 : 0,
              });
      });
      host.querySelectorAll('[data-indicator-percent]').forEach(cell => {
        const value = data[cell.dataset.indicatorPercent];
        cell.textContent =
          value == null
            ? '—'
            : `${(Number(value) * 100).toLocaleString('ru-RU', {
                maximumFractionDigits: cell.dataset.indicatorPercent === 'corruption' ? 5 : 2,
              })}` + `%`;
      });
      host.querySelector('[data-state-stability]').textContent =
        `${(data.stability * 100).toLocaleString('ru-RU', {maximumFractionDigits: 2})}%`;
      const effectiveTax = host.querySelector('[data-effective-tax-efficiency]');
      if (effectiveTax) {
        const fmt = value => `${(Number(value) * 100).toLocaleString('ru-RU', {maximumFractionDigits: 1})}%`;
        effectiveTax.textContent =
          data.effective_tax_efficiency_min == null
            ? '—'
            : data.effective_tax_efficiency_min === data.effective_tax_efficiency_max
              ? fmt(data.effective_tax_efficiency_min)
              : `${fmt(data.effective_tax_efficiency_min)}–${fmt(data.effective_tax_efficiency_max)}`;
      }
      const urbanPenalty = (1 - data.urbanization_growth_multiplier) * 100;
      host.querySelector('[data-urbanization-effect]').textContent =
        `${urbanPenalty > 0 ? '−' : ''}${urbanPenalty.toLocaleString('ru-RU', {maximumFractionDigits: 2})}%`;
      host.querySelector('[data-urbanization-threshold]').textContent = (
        data.state_effect_coefficients.urbanizationThreshold * 100
      ).toLocaleString('ru-RU');
      const crimePenalty = (1 - data.crime_population_growth_multiplier) * 100;
      host.querySelector('[data-crime-population-effect]').textContent =
        `${crimePenalty > 0 ? '−' : ''}${crimePenalty.toLocaleString('ru-RU', {maximumFractionDigits: 2})}%`;
      const overload = Number(data.overload || 0),
        ratio = data.overload_ratio;
      host.querySelector('[data-management-overload]').textContent =
        data.development_load == null
          ? '—'
          : `${Number(data.development_load).toLocaleString('ru-RU')}` +
            `${
              overload > 0
                ? ` (перегруз ` +
                  `${overload.toLocaleString('ru-RU')}` +
                  `, ` +
                  `${(ratio * 100).toLocaleString('ru-RU', {maximumFractionDigits: 2})}` +
                  `% от лимита)`
                : ' (в пределах лимита)'
            }`;
      host.querySelector('[data-indicator-warning]').textContent = [
        data.population === 0 ? 'У государства нет населения; урбанизация 0%.' : '',
        data.missing_development_count
          ? `Не задано развитие провинций: ${data.missing_development_count}. Сумма неполная.`
          : '',
      ]
        .filter(Boolean)
        .join(' ');
      const last = data.last_turn;
      const bonus = host.querySelector('[data-corruption-loyalty-bonus]');
      if (bonus)
        bonus.textContent =
          `+` +
          `${(data.corruption_loyalty_bonus * 100).toLocaleString('ru-RU', {maximumFractionDigits: 3})}` +
          ` п.п.`;
      if (last?.corruption_change_pp != null)
        host.querySelector('[data-corruption-last-change]').textContent =
          `За последний ход: ` +
          `${last.corruption_change_pp > 0 ? '+' : ''}` +
          `${Number(last.corruption_change_pp).toLocaleString('ru-RU', {maximumFractionDigits: 5})}` +
          ` п.п.`;
      if (last?.crime_change_pp != null)
        host.querySelector('[data-crime-last-change]').textContent =
          `За последний ход: ` +
          `${last.crime_change_pp > 0 ? '+' : ''}` +
          `${Number(last.crime_change_pp).toLocaleString('ru-RU')}` +
          ` п.п.`;
    };
    const overviewProjection = stateProvinceProjectionApi(Number(state.id), 'politics');
    const overviewIndicators = overviewProjection
      .then(result => result.indicators)
      .catch(() => api(indicatorPath));
    (cachedIndicators ? Promise.resolve(cachedIndicators) : overviewIndicators).then(applyIndicators).catch(error => {
      if (overviewRoot?.isConnected && host.querySelector('.state-detail') === overviewRoot) {
        const warning = host.querySelector('[data-indicator-warning]');
        if (warning) warning.textContent = `Не удалось загрузить показатели: ${error.message}`;
      }
    });
    const rulerTarget = host.querySelector('[data-current-ruler]');
    api(`${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/characters`)
      .then(characters => {
        if (!rulerTarget?.isConnected) return;
        const ruler = characters.find(person => person.is_current_ruler && person.alive);
        rulerTarget.textContent = ruler
          ? `${ruler.title ? `${ruler.title} ` : ''}${ruler.name} ${ruler.surname || ''}`.trim()
          : 'Нет действующего правителя';
      })
      .catch(error => {
        if (rulerTarget?.isConnected) rulerTarget.textContent = 'Не удалось загрузить';
      });
    const loadOverviewPolitics = () =>
      stateProvinceProjectionApi(Number(state.id), 'politics')
        .then(({politics: rows, derived}) => {
          if (!overviewRoot?.isConnected || host.querySelector('.state-detail') !== overviewRoot) return;
          if (!ensureCurrentStateSnapshot(overviewRoot.querySelector('.overview-details'))) return;
          if (!Array.isArray(rows)) throw new Error('Сервер не вернул данные сословий и групп');
          const politics = new Map(rows.map(row => [`${row.group_type}:${row.group_key}`, row]));
          host.querySelectorAll('[data-group-status]').forEach(input => {
            const key = `${input.dataset.groupType}:${input.dataset.groupId}`,
              row = politics.get(key);
            if (row && (input.dataset.originalValue === undefined || input.value === input.dataset.originalValue)) {
              input.value = row.status;
              input.dataset.originalValue = row.status;
              input.disabled = row.status === 'Официальная' || (ui.user?.role !== 'admin' && row.changed_this_turn);
            }
          });
          host.querySelectorAll('[data-politics-loyalty]').forEach(cell => {
            const key = cell.dataset.politicsLoyalty,
              row = politics.get(key),
              loyalty = key.startsWith('estate:')
                ? derived.estateLoyalty[key.slice(7)]
                : key.startsWith('race:')
                  ? derived.raceLoyalty[key.slice(5)]
                  : key.startsWith('religion:')
                    ? derived.religionLoyalty[key.slice(9)]
                    : Number(row?.loyalty);
            if (Number.isFinite(loyalty))
              cell.textContent = `${(loyalty * 100).toLocaleString('ru-RU', {maximumFractionDigits: 1})}%`;
          });
          host.querySelectorAll('[data-estate-influence]').forEach(cell => {
            const value = derived.estateInfluence[cell.dataset.estateInfluence];
            if (Number.isFinite(value)) cell.textContent = pct(value);
          });
          host.querySelectorAll('[data-estate-population]').forEach(cell => {
            const value = Number(derived.estatePopulations?.[cell.dataset.estatePopulation]);
            cell.textContent = Number.isFinite(value) ? value.toLocaleString('ru-RU') : '—';
          });
          host.querySelectorAll('[data-politics-stability]').forEach(cell => {
            const key = cell.dataset.politicsStability,
              row = politics.get(key);
            if (!row) {
              cell.textContent = '—';
              return;
            }
            const value = key.startsWith('estate:')
              ? derived.estateStability[key.slice(7)]
              : key.startsWith('race:')
                ? derived.raceStability[key.slice(5)]
                : key.startsWith('religion:')
                  ? derived.religionStability[key.slice(9)]
                  : null;
            if (value === null || value === undefined || !Number.isFinite(value)) {
              cell.textContent = '—';
              return;
            }
            const sign = value > 0 ? '+' : value < 0 ? '−' : '';
            cell.textContent =
              `${sign}` + `${Math.abs(value * 100).toLocaleString('ru-RU', {maximumFractionDigits: 2})}` + ` п.п.`;
          });
        })
        .catch(error => {
          if (overviewRoot?.isConnected)
            showProjectionRetry(
              overviewRoot.querySelector('.overview-details'),
              `Не удалось загрузить показатели сословий, рас и религий: ${error.message}`,
              loadOverviewPolitics,
            );
        });
    void loadOverviewPolitics();
  }
  if (tab === 'Провинции') {
    const table = host.querySelector('.provinces-data-table');
    const scroll = host.querySelector('.provinces-table-scroll');
    if (table && scroll) {
      stateDevelopmentGrowthApi(Number(state.id))
        .then(rows => {
          if (!table.isConnected) return;
          const byId = new Map(rows.map(row => [Number(row.id), row]));
          for (const row of table.tBodies[0].rows) {
            const data = byId.get(Number(row.cells[1]?.textContent));
            const cell = row.querySelector('[data-development-growth]');
            if (cell && data)
              cell.textContent = Number(data.growth).toLocaleString('ru-RU', {maximumFractionDigits: 4});
          }
        })
        .catch(error => showStatus(error.message, 5000));
      const loadProvinceProjection = () =>
        stateProvinceProjectionApi(Number(state.id))
          .then(result => {
            if (!table.isConnected) return;
            if (!ensureCurrentStateSnapshot(scroll)) return;
            const byId = new Map((result.provinces || []).map(item => [Number(item.id), item]));
            const columns = [
              [8, 'populationGrowth'],
              [9, 'value'],
              [11, 'taxes'],
              [12, 'tradeInfluence'],
              [13, 'production'],
              [14, 'recruitGrowth'],
              [15, 'recruitLimit'],
            ];
            for (const row of table.tBodies[0].rows) {
              const projection = byId.get(Number(row.cells[1]?.textContent));
              if (!projection) continue;
              for (const [index, key] of columns) {
                const value = projection[key];
                row.cells[index].textContent = value == null ? '—' : Number(value).toLocaleString('ru-RU');
              }
              const effectiveControl = projection.effectiveControl ?? projection.productionControl;
              if (effectiveControl != null) {
                row.cells[10].textContent = `${Number(effectiveControl).toLocaleString('ru-RU')}%`;
                row.cells[10].title =
                  `Действующий контроль: ` +
                  `${Number(effectiveControl).toLocaleString('ru-RU')}` +
                  `% (текущий ` +
                  `${
                    projection.currentControl == null
                      ? '—'
                      : `${Number(projection.currentControl).toLocaleString('ru-RU')}` + `%`
                  }` +
                  `; потолок КМ ` +
                  `${
                    projection.controlCap == null
                      ? '—'
                      : `${Number(projection.controlCap).toLocaleString('ru-RU')}` + `%`
                  }` +
                  `)`;
              }
            }
          })
          .catch(error => {
            if (table.isConnected)
              showProjectionRetry(
                scroll,
                `Не удалось загрузить показатели провинций: ${error.message}`,
                loadProvinceProjection,
              );
          });
      void loadProvinceProjection();
      const toolbar = document.createElement('div');
      toolbar.className = 'province-table-toolbar';
      toolbar.innerHTML =
        `<label class="field"><span>Поиск провинции</span><input type="search" data-province-` +
        `search placeholder="Название или ID" value="` +
        `${escape(ui.provinceSearchQuery)}` +
        `"></label><label class="field"><span>Показатели</span><select data-province-columns>` +
        `<option>Основное</option><option>Население</option><option>Экономика</option>` +
        `<option>Торговля</option><option>Управление</option><option>Все</option></select></` +
        `label><output data-province-count></output>`;
      scroll.before(toolbar);
      const presets = {
        Основное: [0, 1, 2, 3, 4, 6, 8, 10, 18, 19],
        Население: [0, 1, 2, 3, 8, 9, 15, 16],
        Экономика: [0, 1, 6, 7, 8, 10, 11, 12, 14, 18, 19],
        Торговля: [0, 1, 5, 7, 12, 13, 14],
        Управление: [0, 1, 4, 6, 10, 11, 15, 16],
      };
      const preset = toolbar.querySelector('[data-province-columns]'),
        search = toolbar.querySelector('[data-province-search]');
      preset.value = ui.provinceColumnPreset;
      const updateColumns = () => {
        ui.provinceColumnPreset = preset.value;
        const visible = presets[ui.provinceColumnPreset];
        [...table.rows].forEach(row =>
          [...row.cells].forEach((cell, index) => {
            if (row.cells.length > 1) cell.hidden = Boolean(visible && !visible.includes(index));
          }),
        );
        table.classList.toggle('compact-columns', Boolean(visible));
      };
      const updateFilter = () => {
        ui.provinceSearchQuery = search.value.trim();
        const needle = ui.provinceSearchQuery.toLocaleLowerCase('ru');
        let shown = 0;
        [...table.tBodies[0].rows].forEach(row => {
          const name = row.querySelector('[data-province-name]')?.value || row.cells[0]?.textContent || '';
          const id = row.cells[1]?.textContent || '';
          row.hidden = Boolean(needle && !`${name} ${id}`.toLocaleLowerCase('ru').includes(needle));
          if (!row.hidden) shown++;
        });
        toolbar.querySelector('[data-province-count]').textContent =
          `Показано: ${shown} из ${table.tBodies[0].rows.length}`;
      };
      preset.onchange = updateColumns;
      search.oninput = updateFilter;
      updateColumns();
      updateFilter();
      table.querySelectorAll('tbody tr').forEach(row => {
        const cell = row.cells[1];
        if (!cell) return;
        const id = Number(cell.textContent);
        if (!Number.isFinite(id)) return;
        cell.innerHTML =
          `<button type="button" class="province-map-link" data-show-province="` +
          `${id}` +
          `" aria-label="Показать провинцию ` +
          `${id}` +
          ` на карте">` +
          `${id}` +
          `</button>`;
        cell.querySelector('button').onclick = () => {
          if (!uiActions.confirmLeaveEdits()) return;
          uiActions.showMap();
          emit('map:search', id);
        };
      });
    }
    const directions = new Map();
    table?.querySelectorAll('[data-sort-column]').forEach(button =>
      button.addEventListener('click', () => {
        const column = Number(button.dataset.sortColumn),
          direction = directions.get(column) === 1 ? -1 : 1;
        directions.clear();
        directions.set(column, direction);
        const rows = [...table.tBodies[0].rows];
        const numeric = value => {
          const cleaned = value.replace(/[\s\u00a0%]/g, '').replace(',', '.');
          return /^-?\d+(?:\.\d+)?$/.test(cleaned) ? Number(cleaned) : null;
        };
        rows.sort((a, b) => {
          const cellValue = cell => cell?.querySelector('input')?.value.trim() || cell?.textContent.trim() || '';
          const left = cellValue(a.cells[column]),
            right = cellValue(b.cells[column]);
          const leftBlank = !left || left === '—',
            rightBlank = !right || right === '—';
          if (leftBlank !== rightBlank) return leftBlank ? 1 : -1;
          const leftNumber = numeric(left),
            rightNumber = numeric(right);
          const comparison =
            leftNumber !== null && rightNumber !== null
              ? leftNumber - rightNumber
              : left.localeCompare(right, 'ru', {numeric: true, sensitivity: 'base'});
          return comparison * direction;
        });
        rows.forEach(row => table.tBodies[0].append(row));
        table.querySelectorAll('.province-sort-button span').forEach((indicator, index) => {
          indicator.textContent = index === column ? (direction === 1 ? ' ▲' : ' ▼') : ' ↕';
        });
        table
          .querySelectorAll('th')
          .forEach((header, index) =>
            header.setAttribute(
              'aria-sort',
              index === column ? (direction === 1 ? 'ascending' : 'descending') : 'none',
            ),
          );
      }),
    );
    if (ui.pendingProvinceId && table) {
      const row = [...table.tBodies[0].rows].find(
        item => Number(item.cells[1]?.textContent) === Number(ui.pendingProvinceId),
      );
      if (row) {
        ui.provinceSearchQuery = '';
        host.querySelector('[data-province-search]').value = '';
        host.querySelector('[data-province-search]').dispatchEvent(new Event('input'));
        row.classList.add('focused-province');
        requestAnimationFrame(() => row.scrollIntoView({block: 'center', inline: 'nearest'}));
      }
      ui.pendingProvinceId = null;
    }
  }
  if (isAdmin) {
    host.querySelector('#state-create-open').onclick = () => {
      if (uiActions.confirmLeaveEdits()) uiActions.renderStatesContent(host, state.id, tab, true);
    };
    host.querySelectorAll('[data-state-tab]').forEach(
      button =>
        (button.onclick = () => {
          if (uiActions.confirmLeaveEdits()) uiActions.renderStatesContent(host, state.id, button.dataset.stateTab);
        }),
    );
  }
}

export {renderStateModifierTab} from './state-modifiers-ui.js?v=population-losses-modular-20261220';

export {
  bindStateEmblem,
  renderColonizationMissions,
  renderStateJournal,
  renderStateRatings,
  renderTurnLimits,
} from './state-panels-ui.js?v=population-losses-modular-20261220';
