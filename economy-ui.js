// Раздел «Экономика»: обзор, финансы, налоги, константы экономики и ополчения.
// Зависит только от ui-core.js и API-слоя.
import {
  $,
  api,
  escape,
  showProjectionPanelError,
  showStatus,
  stateProvinceProjectionApi,
  ui,
} from './ui-core.js?v=battle-icon-expiry-20261221';

// Текущий престиж и его лимит приходят с сервера готовыми; здесь только формат.
function prestigeRatio(value, limit) {
  const format = amount => Math.floor(Number(amount) || 0).toLocaleString('ru-RU').replace('-', '−');
  return limit == null ? `${format(value)} ОП` : `${format(value)}/${format(limit)} ОП`;
}

window.addEventListener('state:resources-changed', () => {
  ui.economyFinanceCache.clear();
  ui.economyEstatesKey = '';
});

window.addEventListener('map:refresh', () => {
  ui.economyEstatesKey = '';
});

export async function renderEconomyMenu(host) {
  host.innerHTML = '<h3>Экономика</h3><p class="hint">Загружаю показатели экономики…</p>';
  try {
    if (ui.user?.role === 'admin') {
      host.innerHTML =
        '<h3>Экономика государства</h3><p class="hint">Откройте «Государства», выберите ' +
        'государство и перейдите во вкладку «Экономика».</p>';
    } else {
      const states = await api('my/states');
      if (!host.isConnected) return;
      if (!states.length) {
        host.innerHTML =
          '<h3>Экономика</h3><p class="hint">За вашим аккаунтом пока не закреплено ' +
          'государство. Администратор должен назначить вам государство.</p>';
        return;
      }
      const state = states.find(row => ui.user.state_ids?.includes(Number(row.id))) || states[0];
      host.innerHTML =
        `<div class="state-menu stack"><h3>Экономика · ` +
        `${escape(state.name)}` +
        `</h3><div data-state-economy><p class="hint">Загружаю баланс…</p></div></div>`;
      await renderStateEconomy(host, Number(state.id), false);
    }
  } catch (error) {
    if (host.isConnected) host.innerHTML = `<h3>Экономика</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export function showEconomyTab(key) {
  const panels = [...document.querySelectorAll('[data-economy-panel]')];
  if (!panels.some(panel => panel.dataset.economyPanel === key)) key = 'treasury';
  ui.economyActiveTab = key;
  document.querySelectorAll('[data-economy-tab]').forEach(button => {
    const active = button.dataset.economyTab === key;
    button.classList.toggle('active', active);
    if (active) button.setAttribute('aria-current', 'page');
    else button.removeAttribute('aria-current');
  });
  document.querySelectorAll('[data-economy-panel]').forEach(panel => {
    panel.hidden = panel.dataset.economyPanel !== key;
  });
  if (key === 'estates' && ui.economyReload && ui.economyEstatesKey !== ui.economyCurrentKey) ui.economyReload();
}

export function syncEconomyOverviewLoyalty(root) {
  root.querySelectorAll('[data-overview-loyalty]').forEach(output => {
    const cell = root.querySelector(`[data-fiscal-effective-loyalty="${CSS.escape(output.dataset.overviewLoyalty)}"]`);
    const text = cell?.textContent?.trim();
    if (!text || text === '…' || text === 'Не загружено') return;
    output.textContent = text;
    const track = output.parentElement?.querySelector('.economy-loyalty-track i'),
      value = parseFloat(text);
    if (track && Number.isFinite(value)) track.style.width = `${Math.max(0, Math.min(100, value))}%`;
  });
}

export async function renderStateEconomy(host, stateId, isAdmin, onRefresh = () => {}, cachedIndicators = null) {
  const target = host.querySelector('[data-state-economy]');
  if (!target) return;
  ui.economyReload = () => {
    if (target.isConnected) void renderStateEconomy(host, stateId, isAdmin, onRefresh, cachedIndicators);
  };
  target.innerHTML = '<p class="hint">Загружаю финансовые показатели…</p>';
  try {
    const cacheKey = `${stateId}:${ui.mapDataRevision}:${ui.mapLiveRevision}`;
    ui.economyCurrentKey = cacheKey;
    const withEstates = ui.economyActiveTab === 'estates';
    const cachedFinance = ui.economyFinanceCache.get(cacheKey);
    const estateRequests = withEstates
      ? [api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/loans`)]
      : [Promise.resolve({loans: []})];
    const [loans, tradeProjection] = await Promise.all([
      ...estateRequests,
      cachedFinance || stateProvinceProjectionApi(stateId, 'finance'),
    ]);
    if (withEstates) ui.economyEstatesKey = cacheKey;
    if (!cachedFinance) ui.economyFinanceCache.set(cacheKey, tradeProjection);
    const indicators =
      cachedIndicators ||
      tradeProjection.indicators ||
      (await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/indicators`));
    const estateLoyalties = Object.fromEntries(
      (indicators?.estate_loyalties || []).map(row => [row.name, Number(row.effective_loyalty)]),
    );
    if (!target.isConnected) return;
    const finance = tradeProjection.finance;
    if (!finance) throw new Error('Сервер не вернул финансовый прогноз');
    const buckets = ['Корона', 'Знать', 'Духовенство', 'Горожане', 'Крестьяне'];
    const roundMoney = value => Math.floor(Number(value) || 0);
    // Прогноз налогов уже пришёл в finance-проекции из SQL; отдельный запрос не нужен.
    const taxData = tradeProjection.tax_forecast || {};
    const taxForecast = {
      total: Number(taxData.total) || 0,
      buckets: Object.fromEntries(
        buckets.map(name => [name, Number(taxData.buckets?.[name]) || 0]),
      ),
    };
    const tradeGoldIn = finance.trade_gold_in,
      tradeGoldOut = finance.trade_gold_out;
    const upkeep = finance.upkeep,
      colonyUpkeep = finance.colony_upkeep;
    const zoneIncomeByEstate = tradeProjection.zone_income_by_estate || {},
      estateBudget = finance.estate_budget;
    const money = value => `${roundMoney(value).toLocaleString('ru-RU').replace('-', '−')} G`,
      prestige = value => `${roundMoney(value).toLocaleString('ru-RU').replace('-', '−')} ОП`;
    const treasuryIncomeRows = finance.treasury_income_rows,
      treasuryExpenseRows = finance.treasury_expense_rows;
    const prestigeIncomeRows = finance.prestige_income_rows,
      prestigeExpenseRows = finance.prestige_expense_rows;
    const sumRows = rows => roundMoney(rows.reduce((sum, [, value]) => sum + (Number(value) || 0), 0));
    const treasurySaldo = finance.treasury_saldo,
      prestigeSaldo = finance.prestige_saldo;
    const chartColors = ['#75c78a', '#e7c667', '#69b1c8', '#b38bd4', '#e57970', '#d99765', '#91a15f', '#bd7398'];
    const chartMarkup = (title, items, unit, compact = false) => {
      const total = items.reduce((sum, item) => sum + Math.max(0, Number(item.value) || 0), 0),
        circumference = 2 * Math.PI * 38;
      let offset = 0;
      const arcs = items
        .map((item, index) => {
          const value = Math.max(0, Number(item.value) || 0);
          if (!total || !value) return '';
          const length = (value / total) * circumference,
            arc =
              `<circle cx="50" cy="50" r="38" fill="none" stroke="` +
              `${chartColors[index % chartColors.length]}` +
              `" stroke-width="15" stroke-dasharray="` +
              `${length}` +
              ` ` +
              `${circumference - length}` +
              `" stroke-dashoffset="` +
              `${-offset}` +
              `" transform="rotate(-90 50 50)"/>`;
          offset += length;
          return arc;
        })
        .join('');
      const ring = !total ? '<circle cx="50" cy="50" r="38" fill="none" stroke="#59605a" stroke-width="15"/>' : arcs;
      return (
        `<div class="economy-chart ` +
        `${compact ? 'economy-chart-compact' : ''}` +
        `"><h5>` +
        `${title}` +
        `</h5><div class="economy-chart-content"><div class="economy-chart-donut"><svg ` +
        `viewBox="0 0 100 100" role="img" aria-label="` +
        `${title}` +
        `: ` +
        `${items.map(item => `${item.label}` + ` ` + `${unit(item.value)}`).join(', ')}` +
        `">` +
        `${ring}` +
        `</svg><span>` +
        `${total ? unit(total) : 'Нет оборота'}` +
        `</span></div><div class="economy-chart-legend">` +
        `${items
          .map(
            (item, index) =>
              `<div><i style="--chart-color:` +
              `${chartColors[index % chartColors.length]}` +
              `"></i><span>` +
              `${item.label}` +
              `</span><strong>` +
              `${unit(item.value)}` +
              `</strong></div>`,
          )
          .join('')}` +
        `</div></div></div>`
      );
    };
    const sourceBlock = (title, rows, unit, kind) => {
      const total = sumRows(rows),
        items = rows.map(([label, value]) => ({label, value}));
      return (
        `<section class="application-panel economy-source-card ` +
        `${kind}` +
        `"><h4>` +
        `${title}` +
        `</h4><div class="economy-source-body"><div class="table-scroll"><table class="state-` +
        `data-table"><thead><tr><th>Источник</th><th>Прогноз</th></tr></thead><tbody>` +
        `${rows
          .map(([name, value]) => `<tr><td>` + `${name}` + `</td><td>` + `${unit(value)}` + `</td></tr>`)
          .join('')}` +
        `<tr class="economy-source-total"><td><strong>Итого</strong></td><td><strong>` +
        `${unit(total)}` +
        `</strong></td></tr></tbody></table></div>` +
        `${chartMarkup('По источникам', items, unit, true)}` +
        `</div></section>`
      );
    };
    const summaryCard = (name, current, saldo, next, unit, currentText = null) =>
      `<section class="application-panel economy-summary-card"><h4>` +
      `${name}` +
      `</h4><dl><div><dt>Текущая сумма</dt><dd>` +
      `${currentText ?? unit(current)}` +
      `</dd></div><div><dt>Сальдо · прогноз</dt><dd class="` +
      `${saldo > 0 ? 'balance-positive' : saldo < 0 ? 'balance-negative' : 'balance-neutral'}` +
      `">` +
      `${saldo > 0 ? '+' : ''}` +
      `${unit(saldo)}` +
      `</dd></div><div><dt>На следующий ход · прогноз</dt><dd>` +
      `${unit(next)}` +
      `</dd></div></dl></section>`;
    const flowCard = (title, income, expense, unit) =>
      `<section class="application-panel economy-flow-card"><h4>${title}</h4>${chartMarkup(
        'Соотношение доходов и расходов',
        [
          {label: 'Доходы', value: income},
          {label: 'Расходы', value: expense},
        ],
        unit,
      )}</section>`;
    target.innerHTML =
      `<div class="economy-overview-grid">` +
      `${summaryCard('Казна', finance.current_treasury, treasurySaldo, finance.next_treasury, money)}` +
      `${summaryCard(
        'Престиж',
        finance.current_prestige,
        prestigeSaldo,
        finance.next_prestige,
        prestige,
        prestigeRatio(finance.current_prestige, finance.prestige_limit),
      )}` +
      `${flowCard('Казна · доходы и расходы', sumRows(treasuryIncomeRows), sumRows(treasuryExpenseRows), money)}` +
      `${flowCard('Престиж · доходы и расходы', sumRows(prestigeIncomeRows), sumRows(prestigeExpenseRows), prestige)}` +
      `</div><div class="economy-ledger-grid">` +
      `${sourceBlock('Доходы Казны', treasuryIncomeRows, money, 'treasury-income')}` +
      `${sourceBlock('Доходы Престижа', prestigeIncomeRows, prestige, 'prestige-income')}` +
      `${sourceBlock('Расходы Казны', treasuryExpenseRows, money, 'treasury-expense')}` +
      `${sourceBlock('Расходы Престижа', prestigeExpenseRows, prestige, 'prestige-expense')}` +
      `</div><section class="application-panel economy-loans-panel"><h4>Займы Казны</h4><p ` +
      `class="hint">Базовая ставка — 5%, её могут изменять модификаторы кредитора; срок — ` +
      `5 ходов. Просрочка снижает лояльность кредитора на 5 п.п. Отрицательная казна ` +
      `списывает 2 ОП за ход.</p><form class="estate-loan-borrow"><label class="field">` +
      `Кредитор <select name="lender">` +
      `${buckets
        .slice(1)
        .map(
          name =>
            `<option value="` +
            `${name}` +
            `">` +
            `${name}` +
            ` · ` +
            `${Number(loans.buckets?.[name] || 0).toLocaleString('ru-RU')}` +
            ` G · ` +
            `${Number(loans.rates?.[name] ?? 5).toLocaleString('ru-RU')}` +
            `%</option>`,
        )
        .join('')}` +
      `</select></label><label class="field">Сумма, G <input name="amount" type="number" ` +
      `min="1" step="1" required></label><button type="submit">Взять в долг</button></form>` +
      `<div class="table-scroll"><table class="state-data-table estate-loans-table"><thead>` +
      `<tr><th>Кредитор</th><th>Взято</th><th>К возврату</th><th>Остаток</th><th>Срок: ход` +
      `</th><th>Погашение</th></tr></thead><tbody>` +
      `${
        (loans.loans || [])
          .map(
            item =>
              `<tr><td data-label="Кредитор">` +
              `${escape(item.lender)}` +
              `${item.overdue ? ' · просрочено' : ''}` +
              `</td><td data-label="Взято">` +
              `${Number(item.principal).toLocaleString('ru-RU')}` +
              `</td><td data-label="К возврату">` +
              `${Number(item.total_due).toLocaleString('ru-RU')}` +
              `</td><td data-label="Остаток">` +
              `${Number(item.remaining).toLocaleString('ru-RU')}` +
              `</td><td data-label="Срок: ход">` +
              `${Number(item.due_turn)}` +
              `</td><td data-label="Погашение">` +
              `${
                Number(item.remaining) > 0
                  ? `<form class="estate-loan-repay" data-loan-id="` +
                    `${Number(item.id)}` +
                    `"><input name="amount" type="number" inputmode="numeric" min="1" max="` +
                    `${Math.floor(Number(item.remaining))}` +
                    `" step="1" value="` +
                    `${Number(item.remaining)}` +
                    `" required><button type="submit">Вернуть</button></form>`
                  : 'Погашено'
              }` +
              `</td></tr>`,
          )
          .join('') || '<tr><td colspan="6">Займов пока нет.</td></tr>'
      }` +
      `</tbody></table></div></section>`;
    target.querySelector('.estate-loan-borrow')?.addEventListener('submit', async event => {
      event.preventDefault();
      const form = event.currentTarget,
        button = form.querySelector('button');
      button.disabled = true;
      try {
        await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/loans/borrow`, {
          method: 'POST',
          body: JSON.stringify({lender: form.elements.lender.value, amount: Number(form.elements.amount.value)}),
        });
        window.dispatchEvent(new Event('state:resources-changed'));
        showStatus('Займ оформлен.', 4000);
        void renderStateEconomy(host, stateId, isAdmin, onRefresh);
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    });
    target.querySelectorAll('.estate-loan-repay').forEach(form =>
      form.addEventListener('submit', async event => {
        event.preventDefault();
        const button = form.querySelector('button');
        button.disabled = true;
        try {
          await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/loans/${form.dataset.loanId}/repay`, {
            method: 'POST',
            body: JSON.stringify({amount: Number(form.elements.amount.value)}),
          });
          window.dispatchEvent(new Event('state:resources-changed'));
          showStatus('Погашение записано.', 4000);
          void renderStateEconomy(host, stateId, isAdmin, onRefresh);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
    const last = indicators.last_turn;
    const condition = document.createElement('section');
    condition.className = 'application-panel economy-condition-panel';
    condition.innerHTML =
      `<h4>Причины изменения состояния</h4>` +
      `${
        last?.crime_rate_after_pct == null
          ? '<p class="hint">Нет отчёта с изменением преступности.</p>'
          : `<div class="table-scroll"><table class="state-data-table state-condition-report">` +
            `<tbody>` +
            `${[
              ['Обеспеченность пищей', `${Number(last.food_coverage_pct).toLocaleString('ru-RU')}%`],
              ['Стабильность на начало хода', `${Number(last.stability_at_turn_start_pct).toLocaleString('ru-RU')}%`],
              ['Шаг от пищи', `${Number(last.food_step_pp).toLocaleString('ru-RU')} п.п.`],
              ['Поправка стабильности', `${Number(last.stability_step_pp).toLocaleString('ru-RU')} п.п.`],
              [
                'Преступность до → после',
                `${Number(last.crime_rate_at_turn_start_pct).toLocaleString('ru-RU')}` +
                  `% → ` +
                  `${Number(last.crime_rate_after_pct).toLocaleString('ru-RU')}` +
                  `%`,
              ],
              ['Фактическое изменение', `${Number(last.crime_change_pp).toLocaleString('ru-RU')} п.п.`],
              [
                'Нагрузка / лимит на начало хода',
                `${last.indicators_at_turn_start?.development_load ?? '—'}` +
                  ` / ` +
                  `${last.indicators_at_turn_start?.development_limit ?? '—'}`,
              ],
              ...(last.corruption_rate_after_pct == null
                ? []
                : [
                    ['Нагрузка сверх лимита', `${last.indicators_at_turn_start?.overload ?? '—'}`],
                    [
                      'Коррупция: поправка стабильности',
                      `${Number(last.corruption_stability_step_pp).toLocaleString('ru-RU')} п.п.`,
                    ],
                    [
                      'Коррупция до → после',
                      `${Number(last.corruption_rate_at_turn_start_pct).toLocaleString('ru-RU', {
                        maximumFractionDigits: 5,
                      })}` +
                        `% → ` +
                        `${Number(last.corruption_rate_after_pct).toLocaleString('ru-RU', {
                          maximumFractionDigits: 5,
                        })}` +
                        `%`,
                    ],
                    [
                      'Изменение коррупции',
                      `${Number(last.corruption_change_pp).toLocaleString('ru-RU', {maximumFractionDigits: 5})} п.п.`,
                    ],
                    [
                      'Бонус лояльности высших сословий: начало → следующий ход',
                      `${Number(last.corruption_loyalty_bonus_at_start_pp).toLocaleString('ru-RU')}` +
                        ` → ` +
                        `${Number(last.corruption_loyalty_bonus_next_pp).toLocaleString('ru-RU')}` +
                        ` п.п.`,
                    ],
                  ]),
              ...(last.net_taxes == null
                ? []
                : [
                    ['Валовой налог', money(last.gross_taxes)],
                    ['Вычет коррупции', money(last.corruption_tax_loss)],
                    ['Вычет преступности', money(last.crime_tax_loss)],
                    ['Чистый налог', money(last.net_taxes)],
                    ['Начислено Казне / сословиям', `${money(last.crown_taxes)} / ${money(last.estate_taxes)}`],
                  ]),
            ]
              .map(([label, value]) => `<tr><td>${label}</td><td>${escape(value)}</td></tr>`)
              .join('')}` +
            `</tbody></table></div><p class="hint">Производство, налоги и стабильность ` +
            `рассчитаны с начальными показателями. Новые преступность и коррупция действуют со ` +
            `следующего хода.</p>`
      }`;
    target.append(condition);
    const estateSummary = document.createElement('section');
    estateSummary.className = 'application-panel economy-estate-summary';
    estateSummary.innerHTML =
      `<h4>Доходы и расходы сословий · прогноз</h4><div class="table-scroll"><table ` +
      `class="state-data-table"><thead><tr><th>Сословие</th><th>Баланс сейчас</th><th>` +
      `Налоги</th><th>Торговые зоны</th><th>Внутренняя торговля</th><th>Договоры G</th><th>` +
      `Итого доходы</th><th>Содержание армии</th><th>Порты</th><th>Колонии</th><th>Платежи ` +
      `по договорам</th><th>Прочие расходы</th><th>Итого расходы</th><th>Сальдо</th></tr></` +
      `thead><tbody>` +
      `${buckets
        .map(name => {
          const income = estateBudget[name].income,
            expense = estateBudget[name].expense,
            saldo = estateBudget[name].saldo;
          return (
            `<tr><td>` +
            `${name}` +
            `</td><td>` +
            `${money(finance.current_balances?.[name] || 0)}` +
            `</td><td>` +
            `${money(taxForecast.buckets[name])}` +
            `</td><td>` +
            `${money(zoneIncomeByEstate[name] || 0)}` +
            `</td><td>` +
            `${money(tradeProjection.adjusted_estate_income?.[name] || 0)}` +
            `</td><td>` +
            `${money(name === 'Корона' ? tradeGoldIn : 0)}` +
            `</td><td>` +
            `${money(income)}` +
            `</td><td>` +
            `${money(finance.army_by_estate?.[name] || 0)}` +
            `</td><td>` +
            `${money(name === 'Корона' ? finance.port_upkeep : 0)}` +
            `</td><td>` +
            `${money(name === 'Корона' ? colonyUpkeep : 0)}` +
            `</td><td>` +
            `${money(name === 'Корона' ? tradeGoldOut : 0)}` +
            `</td><td>` +
            `${money(0)}` +
            `</td><td>` +
            `${money(expense)}` +
            `</td><td class="` +
            `${saldo > 0 ? 'balance-positive' : saldo < 0 ? 'balance-negative' : ''}` +
            `">` +
            `${saldo > 0 ? '+' : ''}` +
            `${money(saldo)}` +
            `</td></tr>`
          );
        })
        .join('')}` +
      `</tbody></table></div>`;
    target.append(estateSummary);
    const organizeEconomy = () => {
      const oldOverview = target.querySelector('.economy-overview-grid');
      const ledger = target.querySelector('.economy-ledger-grid');
      const loansPanel = target.querySelector('.economy-loans-panel');
      const conditionPanel = target.querySelector('.economy-condition-panel');
      const estatesTable = target.querySelector('.economy-estate-summary');
      const book = (title, rows, unit, tone) => {
        const visible = rows.filter(([, value]) => Math.abs(Number(value) || 0) > 0);
        const hidden = rows.length - visible.length,
          total = sumRows(rows);
        const max = Math.max(1, ...visible.map(([, value]) => Math.abs(Number(value) || 0)));
        const body = visible.length
          ? visible
              .map(([name, value]) => {
                const number = Number(value) || 0,
                  width = Math.max(2, (Math.abs(number) / max) * 100);
                const pct = total ? Math.round((Math.abs(number) / Math.abs(total)) * 100) : 0;
                return (
                  `<div class="economy-book-row"><span class="name">` +
                  `${name}` +
                  `</span><span class="bar"><i style="width:` +
                  `${width}` +
                  `%;--bar-tone:` +
                  `${number < 0 ? 'var(--ui-negative)' : tone}` +
                  `"></i></span><span class="num">` +
                  `${unit(number)}` +
                  `</span><span class="pct">` +
                  `${pct}` +
                  `%</span></div>`
                );
              })
              .join('')
          : '<p class="hint">Движения нет.</p>';
        return (
          `<section class="economy-book"><header><h3>` +
          `${title}` +
          `</h3><span class="sum">` +
          `${unit(total)}` +
          `</span></header><div class="economy-book-head"><span>Источник</span><span>Доля</` +
          `span><span>Сумма</span><span>%</span></div><div class="economy-book-rows">` +
          `${body}` +
          `</div>` +
          `${hidden ? `<p class="hint">Скрыто статей без движения: ` + `${hidden}` + `</p>` : ''}` +
          `<footer><span>Итого</span><strong>` +
          `${unit(total)}` +
          `</strong></footer></section>`
        );
      };
      const debtTotal = (loans.loans || []).reduce((sum, item) => sum + (Number(item.remaining) || 0), 0);
      const kpiCards =
        `<article class="economy-kpi-card"><span class="economy-kpi-label">Казна</span>` +
        `<strong class="economy-kpi-value">` +
        `${money(finance.current_treasury)}` +
        `</strong><span class="economy-kpi-delta">следующий ход: <b class="` +
        `${treasurySaldo > 0 ? 'balance-positive' : treasurySaldo < 0 ? 'balance-negative' : ''}` +
        `">` +
        `${treasurySaldo > 0 ? '+' : ''}` +
        `${money(treasurySaldo)}` +
        `</b></span><small>прогноз ` +
        `${money(finance.next_treasury)}` +
        `</small></article><article class="economy-kpi-card"><span class="economy-kpi-label">` +
        `Престиж</span><strong class="economy-kpi-value">` +
        `${prestigeRatio(finance.current_prestige, finance.prestige_limit)}` +
        `</strong><span class="economy-kpi-delta">следующий ход: <b class="` +
        `${prestigeSaldo > 0 ? 'balance-positive' : prestigeSaldo < 0 ? 'balance-negative' : ''}` +
        `">` +
        `${prestigeSaldo > 0 ? '+' : ''}` +
        `${prestige(prestigeSaldo)}` +
        `</b></span><small>прогноз ` +
        `${prestige(finance.next_prestige)}` +
        `</small></article><article class="economy-kpi-card"><span class="economy-kpi-label">` +
        `Долг</span><strong class="economy-kpi-value">` +
        `${debtTotal ? money(debtTotal) : '0 G'}` +
        `</strong><span class="economy-kpi-delta">` +
        `${debtTotal ? 'к возврату по займам' : 'займов нет'}` +
        `</span><small>займы у сословий</small></article><article class="economy-kpi-card">` +
        `<span class="economy-kpi-label">Баланс хода</span><strong class="economy-kpi-value">` +
        `${treasurySaldo > 0 ? '+' : ''}` +
        `${money(treasurySaldo)}` +
        `</strong><span class="economy-kpi-delta">доходы ` +
        `${money(sumRows(treasuryIncomeRows))}` +
        ` · расходы ` +
        `${money(sumRows(treasuryExpenseRows))}` +
        `</span><small>Казна</small></article>`;
      const estateRows = buckets
        .map(name => {
          const budget = estateBudget[name] || {income: 0, expense: 0, saldo: 0},
            saldo = Number(budget.saldo) || 0;
          return (
            `<tr><td>` +
            `${escape(name)}` +
            `</td><td class="num">` +
            `${money(finance.current_balances?.[name] || 0)}` +
            `</td><td><div class="economy-loyalty"><span data-overview-loyalty="` +
            `${escape(name)}` +
            `">…</span><span class="economy-loyalty-track"><i style="width:0%"></i></span></div>` +
            `</td><td class="num">` +
            `${money(budget.income || 0)}` +
            `</td><td class="num">` +
            `${money(budget.expense || 0)}` +
            `</td><td class="num ` +
            `${saldo > 0 ? 'balance-positive' : saldo < 0 ? 'balance-negative' : ''}` +
            `">` +
            `${saldo > 0 ? '+' : ''}` +
            `${money(saldo)}` +
            `</td></tr>`
          );
        })
        .join('');
      const estatesTableHtml =
        `<div class="table-scroll"><table class="state-data-table economy-estates-table">` +
        `<thead><tr><th>Сословие</th><th>Баланс</th><th>Лояльность</th><th>Доходы</th><th>` +
        `Расходы</th><th>Сальдо</th></tr></thead><tbody>` +
        `${estateRows}` +
        `</tbody></table></div>`;
      const fold = (title, hint, node, open = false) => {
        const details = document.createElement('details');
        details.className = 'economy-fold';
        if (open) details.open = true;
        details.innerHTML =
          `<summary>` +
          `${title}` +
          `${hint ? ` <span class="hint">` + `${hint}` + `</span>` : ''}` +
          `</summary><div class="economy-fold-body"></div>`;
        if (node) details.querySelector('.economy-fold-body').append(node);
        return details;
      };
      const tabDefs = [
        ['treasury', 'Казна'],
        ['estates', 'Сословия · займы'],
      ];
      const tabsBar = document.createElement('nav');
      tabsBar.className = 'economy-tabs';
      tabsBar.setAttribute('aria-label', 'Разделы экономики');
      const panels = {};
      for (const [key, label] of tabDefs) {
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = label;
        button.dataset.economyTab = key;
        tabsBar.append(button);
        const panel = document.createElement('div');
        panel.className = 'economy-panel';
        panel.dataset.economyPanel = key;
        panel.hidden = key !== ui.economyActiveTab;
        panels[key] = panel;
      }
      panels.treasury.innerHTML =
        `<div class="economy-kpi">` +
        `${kpiCards}` +
        `</div><div class="economy-books">` +
        `${book('Доходы Казны', treasuryIncomeRows, money, 'var(--ui-positive)')}` +
        `${book('Расходы Казны', treasuryExpenseRows, money, 'var(--ui-info)')}` +
        `</div><div class="economy-books">` +
        `${book('Доходы Престижа', prestigeIncomeRows, prestige, 'var(--ui-positive)')}` +
        `${book('Расходы Престижа', prestigeExpenseRows, prestige, 'var(--ui-info)')}` +
        `</div>`;
      if (conditionPanel) panels.treasury.append(fold('Состояние государства', 'прошлый ход', conditionPanel));
      panels.estates.innerHTML =
        `<section class="application-panel"><h3>Сословия · текущий ход</h3>` + `${estatesTableHtml}` + `</section>`;
      if (loansPanel) panels.estates.append(fold('Займы Казны', 'кредиторы — сословия', loansPanel));
      if (estatesTable) panels.estates.append(fold('Прогноз доходов и расходов', 'подробная таблица', estatesTable));
      oldOverview?.remove();
      ledger?.remove();
      target.replaceChildren(tabsBar, ...Object.values(panels));
      tabsBar.addEventListener('click', event => {
        const button = event.target.closest('[data-economy-tab]');
        if (button) showEconomyTab(button.dataset.economyTab);
      });
      if (!target.dataset.economyBound) {
        target.dataset.economyBound = '1';
        target.addEventListener('click', event => {
          const goto = event.target.closest('[data-economy-goto]');
          if (goto) showEconomyTab(goto.dataset.economyGoto);
        });
      }
      showEconomyTab(ui.economyActiveTab);
      syncEconomyOverviewLoyalty(target);
    };
    try {
      organizeEconomy();
    } catch (error) {
      console.error('Не удалось собрать подвкладки экономики', error);
    }
  } catch (error) {
    showProjectionPanelError(target, error.message, () => renderStateEconomy(host, stateId, isAdmin, onRefresh));
  }
}

export async function loadStateFinances(host, stateId, isAdmin) {
  const target = host.querySelector('[data-state-finances]');
  if (!target) return;
  try {
    const data = await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/tax-rates`);
    if (!target.isConnected) return;
    target.innerHTML =
      `<section class="state-dashboard-card"><h4>Казна</h4><strong class="state-finance-` +
      `total">` +
      `${Number(data.buckets?.Корона || 0).toLocaleString('ru-RU')}` +
      ` G</strong></section><section class="state-dashboard-card"><h4>Престиж</h4><strong ` +
      `class="state-finance-total">` +
      `${prestigeRatio(data.prestige, data.prestige_limit)}</strong></section>`;
    if (Number(ui.user?.state_ids?.[0]) === Number(stateId)) {
      $('header-treasury').textContent = Number(data.buckets?.Корона || 0).toLocaleString('ru-RU');
      $('header-prestige').textContent = Number(data.prestige || 0).toLocaleString('ru-RU');
    }
  } catch (error) {
    if (target.isConnected)
      target.innerHTML =
        `<section class="state-dashboard-card"><h4>Казна и престиж</h4><p class="form-` +
        `message">` +
        `${escape(error.message)}` +
        `</p></section>`;
  }
}

export function productionTableHtml(productionRows, crime) {
  const resourceGroups = [...new Set(productionRows.map(row => row.category))];
  const qty = value => (value == null ? '—' : Number(value).toLocaleString('ru-RU', {maximumFractionDigits: 2}));
  const flowTitle = row =>
    `Договоры: ` +
    `${qty(row.contract_import)}` +
    ` импорт / ` +
    `${qty(row.contract_export)}` +
    ` экспорт · Зоны: ` +
    `${qty(row.zone_import)}` +
    ` импорт / ` +
    `${qty(row.zone_export)}` +
    ` экспорт`;
  const rows = resourceGroups
    .map(
      category =>
        `<tr class="resource-category-row"><th colspan="6">` +
        `${escape(category)}` +
        `</th></tr>` +
        `${productionRows
          .filter(row => row.category === category)
          .map(
            row =>
              `<tr><td>` +
              `${escape(row.resource)}` +
              `</td><td>` +
              `${qty(row.production)}` +
              `</td><td>` +
              `${qty(row.consumption)}` +
              `</td><td class="` +
              `${
                row.balance === null
                  ? ''
                  : row.balance > 0
                    ? 'balance-positive'
                    : row.balance < 0
                      ? 'balance-negative'
                      : ''
              }` +
              `" title="Производство − потребление + импорт − экспорт">` +
              `${qty(row.balance)}` +
              `</td><td title="` +
              `${escape(flowTitle(row))}` +
              `">` +
              `${qty(row.import)}` +
              `</td><td title="` +
              `${escape(flowTitle(row))}` +
              `">` +
              `${qty(row.export)}` +
              `</td></tr>`,
          )
          .join('')}`,
    )
    .join('');
  const unresolved = productionRows.filter(row => row.unresolved).length;
  return (
    `<div class="table-scroll"><table class="state-data-table"><thead><tr><th>Ресурс</th>` +
    `<th>Производство</th><th>Потребление</th><th>Баланс</th><th>Импорт</th><th>Экспорт</` +
    `th></tr></thead><tbody>` +
    `${rows}` +
    `</tbody></table></div><p class="hint">Производство рассчитано по назначенному ` +
    `ресурсу, населению, типу провинции и контролю, затем уменьшено на преступность ` +
    `государства (` +
    `${Math.floor(crime * 100)}` +
    `%). Потребление = округление вниз от населения / 10 × коэффициент. Объёмы ` +
    `производства и потребления отображаются целыми числами; импорт, экспорт и баланс — ` +
    `с точностью до двух знаков, если есть дробная часть. Эфемерная и Магическая пустоши ` +
    `в таблицу не включаются. ` +
    `${
      unresolved ? `Не рассчитано ресурсных строк: ` + `${unresolved}` + ` из-за отсутствующих входных данных.` : ''
    }` +
    ` Баланс = производство − потребление + импорт − экспорт по фактическим поставкам ` +
    `последнего расчётного хода; запасы не ведутся. Статус дефицита (−100 и ниже) или ` +
    `профицита (+500 и выше) определяется по базовому выпуску без штрафов за дефицит и ` +
    `тем же поставкам; действующие эффекты перечислены во вкладке «Модификаторы».</p>`
  );
}

export {
  economyConfigMarkup,
  loadTaxEditor,
  renderEconomyConstants,
} from './economy-config-ui.js?v=battle-icon-expiry-20261221';
