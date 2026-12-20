// Раздел «Торговля»: торговый обзор, предложения, договоры и выбор маршрута.
import {tradeRouteNames, tradeTermsText} from './trade-proposal-ui.js?v=population-losses-modular-20261220';
import {filterRows, makeSortable} from './table-tools.js?v=conquest-20261110f';
import {
  api,
  escape,
  showProjectionPanelError,
  showStatus,
  stateProvinceProjectionApi,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';

export async function renderTradeDashboard(host, stateId, productionRows = [], stateName = '') {
  host.innerHTML = '<p class="hint">Загружаю торговлю…</p>';
  try {
    const prefix = ui.user?.role === 'admin' ? 'admin' : 'my';
    const [agreements, settlements, duty, transit, projection, zoneShare] = await Promise.all([
      api('my/trade-agreements'),
      api('my/trade-settlements'),
      api(`${prefix}/states/${stateId}/trade-duty`),
      api(`${prefix}/states/${stateId}/transit-tolls`),
      stateProvinceProjectionApi(stateId, 'trade'),
      api(`${prefix}/states/${stateId}/trade-zone-share`),
    ]);
    if (!host.isConnected) return;
    const money = value =>
      `${Number(value || 0)
        .toLocaleString('ru-RU')
        .replace('-', '−')} G`;
    const unitPrice = value =>
      `${Number(value || 0)
        .toLocaleString('ru-RU', {minimumFractionDigits: 2, maximumFractionDigits: 2})
        .replace('-', '−')} G`;
    const priceTrend = value =>
      value === 'up'
        ? '<span class="price-trend-up" title="Ожидается рост цены" aria-label="Ожидается рост цены">↑</span>'
        : value === 'down'
          ? '<span class="price-trend-down" title="Ожидается снижение цены" aria-' +
            'label="Ожидается снижение цены">↓</span>'
          : '<span class="price-trend-stable" title="Цена почти не изменится" aria-label="Цена ' +
            'почти не изменится">→</span>';
    const qty = value =>
      Number(value || 0)
        .toLocaleString('ru-RU', {maximumFractionDigits: 2})
        .replace('-', '−');
    const table = (headers, rows, empty) =>
      rows.length
        ? `<div class="table-scroll"><table class="state-data-table"><thead><tr>` +
          `${headers.map(h => `<th>` + `${h}` + `</th>`).join('')}` +
          `</tr></thead><tbody>` +
          `${rows.join('')}` +
          `</tbody></table></div>`
        : `<p class="hint">${empty}</p>`;
    const displayResources = projection.resources || [];
    const shareByResource = zoneShare.shares || {};
    const resourceRows = displayResources.map(row => {
      const keep = Number(row.keep_percent ?? shareByResource[row.resource_name] ?? 100);
      return (
        `<tr data-balance="` +
        `${Number(row.balance)}` +
        `"><td>` +
        `${escape(row.resource_name)}` +
        `</td><td>` +
        `${qty(row.production)}` +
        `</td><td>` +
        `${qty(row.consumption)}` +
        `</td><td class="` +
        `${Number(row.balance) > 0 ? 'balance-positive' : Number(row.balance) < 0 ? 'balance-negative' : ''}` +
        `">` +
        `${qty(row.balance)}` +
        `</td><td>` +
        `${qty(row.available ?? 0)}` +
        `</td><td class="trade-share-cell"><input type="range" min="0" max="100" step="1" ` +
        `value="` +
        `${keep}` +
        `" data-trade-share="` +
        `${escape(row.resource_name)}` +
        `" aria-label="Доля ресурса ` +
        `${escape(row.resource_name)}` +
        `, остающаяся внутри государства"><output data-trade-share-value>` +
        `${keep}` +
        `%</output></td><td>` +
        `${money(row.base_price)}` +
        `</td><td>` +
        `${unitPrice(row.dynamic_price)}` +
        `</td><td>` +
        `${priceTrend(row.price_trend)}` +
        `</td><td>` +
        `${qty(row.contract_import)}` +
        ` / ` +
        `${qty(row.zone_import)}` +
        `</td><td>` +
        `${qty(row.contract_export)}` +
        ` / ` +
        `${qty(row.zone_export)}` +
        `</td><td>` +
        `${money(row.duty_income)}` +
        `</td></tr>`
      );
    });
    const ownAgreements = (agreements.agreements || []).filter(
      a => Number(a.from_state_id) === stateId || Number(a.to_state_id) === stateId,
    );
    const agreementRows = ownAgreements.map(
      a =>
        `<tr><td>` +
        `${escape(a.from_state)}` +
        ` → ` +
        `${escape(a.to_state)}` +
        `</td><td>` +
        `${escape(a.status === 'accepted' ? 'Действует' : a.status === 'pending' ? 'Ожидает' : 'Завершён')}` +
        `</td><td>` +
        `${tradeTermsText(a.terms?.from_goods, a.terms?.from_gold)}` +
        `</td><td>` +
        `${tradeTermsText(a.terms?.to_goods, a.terms?.to_gold)}` +
        `</td><td>` +
        `${tradeRouteNames(a.route_province_ids || [])}` +
        `</td></tr>`,
    );
    const transitRows = (settlements.lines || [])
      .filter(line => (line.transit_fees || []).some(f => Number(f.state_id) === stateId))
      .map(line => {
        const fee = (line.transit_fees || []).find(f => Number(f.state_id) === stateId);
        return (
          `<tr><td>` +
          `${Number(line.year)}` +
          ` · ` +
          `${Number(line.turn)}` +
          `</td><td>` +
          `${escape(line.sender)}` +
          ` → ` +
          `${escape(line.recipient)}` +
          `</td><td>` +
          `${escape(line.item_name || 'G')}` +
          `</td><td>` +
          `${qty(line.sent)}` +
          `</td><td>` +
          `${money(fee?.amount)}` +
          `</td></tr>`
        );
      });
    const visibleZones = projection.zones || [];
    const zoneTabs = visibleZones
      .map(
        (zone, index) =>
          `<button type="button" role="tab" data-trade-panel="zone-` +
          `${Number(zone.id)}` +
          `" aria-selected="false">` +
          `${escape(zone.name || `Торговая зона №` + `${index + 1}`)}` +
          `</button>`,
      )
      .join('');
    const zonePanels = visibleZones
      .map(zone => {
        const resourceRows = (zone.resources || []).map(r => {
          const balance = Number(r.balance || 0);
          return (
            `<tr><td>` +
            `${escape(r.resource_name)}` +
            `</td><td>` +
            `${qty(r.local_supply)}` +
            `</td><td>` +
            `${qty(r.demand)}` +
            `</td><td class="` +
            `${balance > 0 ? 'balance-positive' : balance < 0 ? 'balance-negative' : ''}` +
            `">` +
            `${qty(balance)}` +
            `</td><td>` +
            `${unitPrice(r.dynamic_price)}` +
            `</td><td>` +
            `${priceTrend(r.price_trend)}` +
            `</td><td>` +
            `${money(r.local_turnover)}` +
            `</td></tr>`
          );
        });
        const participants = (zone.participants || []).map(
          p =>
            `<tr><td>` +
            `${escape(p.state_name)}` +
            `</td><td>` +
            `${qty(p.influence)}` +
            `</td><td>` +
            `${(Number(p.share || 0) * 100).toLocaleString('ru-RU', {maximumFractionDigits: 1})}` +
            `%</td><td>` +
            `${p.local_income == null ? '—' : money(p.local_income)}` +
            `</td><td><strong>` +
            `${p.local_income == null ? '—' : money(p.local_income)}` +
            `</strong></td></tr>`,
        );
        return (
          `<section data-trade-view="zone-` +
          `${Number(zone.id)}` +
          `" hidden><h4>` +
          `${escape(zone.name)}` +
          `</h4><p class="hint">Прогноз следующего хода по последнему расчётному срезу ` +
          `торговой зоны: предложение и спрос после договоров и доли «Остаётся, %». Доход ` +
          `участника = прогнозный оборот зоны × его доля торгового влияния.</p>` +
          `${table(
            [
              'Ресурс',
              'Местное производство',
              'Потребление',
              'Баланс',
              'Цена зоны',
              '<span title="Ожидается рост или снижение динамической цены за ход">Тенденция</span>',
              'Оборот',
            ],
            resourceRows,
            'У контролируемых провинций зоны пока нет ресурсных показателей.',
          )}` +
          `${table(
            ['Государство', 'Влияние', 'Доля дохода', 'Прибыль зоны', 'Всего прибыль'],
            participants,
            'Государств с торговым влиянием в зоне пока нет.',
          )}` +
          `</section>`
        );
      })
      .join('');
    host.innerHTML =
      `<div class="trade-dashboard"><div class="trade-subtabs" role="tablist" aria-` +
      `label="Разделы торговли"><button type="button" role="tab" data-trade-` +
      `panel="internal" aria-selected="true">Внутренняя торговля</button>` +
      `${zoneTabs}` +
      `</div>
      <section data-trade-view="internal"><div class="trade-top-cards"><form ` +
      `class="application-panel trade-duty-form"><h4>Внутренняя пошлина</h4><label ` +
      `class="field"><span>Ставка, % · ` +
      `${Number(duty.cost)}` +
      ` ОП за изменение</span><input name="rate" type="number" min="0" max="30" step="0.5" ` +
      `value="` +
      `${Number(duty.rate)}` +
      `" ` +
      `${duty.changed_this_turn ? 'disabled' : ''}` +
      `></label><p class="hint">Доход Казны = обеспеченное внутреннее потребление × ` +
      `динамическая цена × ставка. Влияние на лояльность горожан: ` +
      `${Number(duty.loyalty_change_pp || 0).toLocaleString('ru-RU')}` +
      ` п.п. за ход.</p><button type="submit" ` +
      `${duty.changed_this_turn ? 'disabled' : ''}` +
      `>Сохранить ставку</button></form></div>
      <h4>Ресурсы и внутренняя торговля</h4>` +
      `<p class="hint">Единый серверный прогноз: производство и потребление; импорт по ` +
      `договорам — ожидаемые поставки действующих договоров, импорт из зон — фактический ` +
      `ввоз прошлого расчётного хода; экспорт по договорам — согласованные объёмы ` +
      `действующих договоров; экспорт в зоны — плановый автоэкспорт согласно доле ` +
      `«Остаётся, %». Баланс = производство − потребление + импорт по договорам + импорт ` +
      `из зон − экспорт по договорам − экспорт в зоны; при положительном балансе он ` +
      `равен доступному остатку и не ` +
      `уменьшается отдельно на «Доступно для договора». «Внутренняя пошлина» — доход Казны ` +
      `от внутреннего потребления, а не прибыль от вывоза в торговую зону (доход зоны ` +
      `считается во вкладке зоны).</p><div data-trade-resources-block><label class="table-` +
      `filter"><input type="checkbox" data-trade-deficit> Только дефицит</label>` +
      `${table(
        [
          'Ресурс',
          'Производство',
          'Потребление',
          'Баланс с поставками',
          'Доступно для договора',
          'Остаётся, %',
          'Базовая цена',
          'Динамическая цена',
          '<span title="Ожидается рост или снижение динамической цены за ход">Тенденция</span>',
          '<span title="По договорам — ожидаемые поставки действующих договоров; из зон — ' +
            'фактический ввоз прошлого расчётного хода">Импорт: договор / зоны</span>',
          '<span title="По договорам — согласованные объёмы; в зоны — плановый автоэкспорт">' +
            'Экспорт: договор / зоны</span>',
          '<span title="Доход Казны от внутренней пошлины с обеспеченного внутреннего ' +
            'потребления">Внутренняя пошлина</span>',
        ],
        resourceRows,
        'Ресурсов пока нет.',
      )}` +
      `</div>
      <h4>Торговые договоры</h4>` +
      `${table(
        ['Стороны', 'Статус', 'Условия отправителя', 'Условия получателя', 'Маршрут'],
        agreementRows,
        'Торговых договоров пока нет.',
      )}` +
      `
      <h4>Пошлины транзитёра по маршрутам</h4>` +
      `${table(
        ['Договор и маршрут', 'Стороны', 'Статус', 'Ставка, %'],
        (transit.routes || []).map(
          route =>
            `<tr><td>` +
            `${tradeRouteNames(route.route_province_ids || [])}` +
            `</td><td>` +
            `${escape(route.from_state)}` +
            ` → ` +
            `${escape(route.to_state)}` +
            `</td><td>` +
            `${escape(route.status === 'accepted' ? 'Действует' : 'Ожидает ответа')}` +
            `</td><td><form class="route-toll-form" data-agreement-id="` +
            `${Number(route.agreement_id)}` +
            `"><input name="rate" type="number" min="0" max="100" step="0.01" value="` +
            `${Number(route.rate)}` +
            `" aria-label="Ставка пошлины по маршруту"><button type="submit">Сохранить</button></` +
            `form></td></tr>`,
        ),
        'Нет чужих договоров, проходящих через ваши провинции.',
      )}` +
      `${table(
        ['Ход', 'Стороны', 'Ресурс / G', 'Отправлено', 'Полученная пошлина'],
        transitRows,
        'Через ваши территории ещё не проходили договорные поставки.',
      )}` +
      `</section>
      ` +
      `${zonePanels}` +
      `</div>`;
    const tradeResources = host.querySelector('[data-trade-resources-block]');
    if (tradeResources) {
      const table = tradeResources.querySelector('table');
      if (table) {
        makeSortable(table);
        const deficit = tradeResources.querySelector('[data-trade-deficit]');
        const apply = () => filterRows(table, row => !deficit?.checked || Number(row.dataset.balance) < 0);
        deficit?.addEventListener('change', apply);
      }
    }
    host.querySelectorAll('[data-trade-share]').forEach(input => {
      const output = input.closest('.trade-share-cell')?.querySelector('output');
      input.addEventListener('input', () => {
        if (output) output.textContent = `${input.value}%`;
      });
      input.addEventListener('change', async () => {
        input.disabled = true;
        try {
          await api(`${prefix}/states/${stateId}/trade-zone-share`, {
            method: 'POST',
            body: JSON.stringify({resource_name: input.dataset.tradeShare, keep_percent: Number(input.value)}),
          });
          delete ui.tradeAvailability[Number(stateId)];
          showStatus(`Доля «${input.dataset.tradeShare}»: ${input.value}% остаётся внутри.`, 3500);
        } catch (error) {
          showStatus(error.message, 5000);
        } finally {
          input.disabled = false;
        }
      });
    });
    host.querySelectorAll('[data-trade-panel]').forEach(button =>
      button.addEventListener('click', () => {
        host
          .querySelectorAll('[data-trade-panel]')
          .forEach(tab => tab.setAttribute('aria-selected', String(tab === button)));
        host.querySelectorAll('[data-trade-view]').forEach(panel => {
          panel.hidden = panel.dataset.tradeView !== button.dataset.tradePanel;
        });
      }),
    );
    for (const [selector, route] of [['.trade-duty-form', 'trade-duty']]) {
      const form = host.querySelector(selector);
      form?.addEventListener('submit', async event => {
        event.preventDefault();
        const button = form.querySelector('[type="submit"]');
        button.disabled = true;
        try {
          await api(`${prefix}/states/${stateId}/${route}`, {
            method: 'POST',
            body: JSON.stringify({rate: Number(form.elements.rate.value)}),
          });
          showStatus('Ставка обновлена.', 4000);
          void renderTradeDashboard(host, stateId, productionRows, stateName);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      });
    }
    host.querySelectorAll('.route-toll-form').forEach(form =>
      form.addEventListener('submit', async event => {
        event.preventDefault();
        const button = form.querySelector('[type="submit"]');
        button.disabled = true;
        try {
          await api(`${prefix}/states/${stateId}/transit-tolls`, {
            method: 'POST',
            body: JSON.stringify({
              agreement_id: Number(form.dataset.agreementId),
              rate: Number(form.elements.rate.value),
            }),
          });
          showStatus('Пошлина по маршруту обновлена.', 4000);
          void renderTradeDashboard(host, stateId, productionRows, stateName);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
  } catch (error) {
    showProjectionPanelError(host, error.message, () => renderTradeDashboard(host, stateId, productionRows, stateName));
  }
}

export async function renderTradeAgreements(host, stateId) {
  host.innerHTML = '<p class="hint">Загружаю данные торговли…</p>';
  try {
    const statePrefix = ui.user?.role === 'admin' ? 'admin' : 'my';
    const [data, settlements, market, duty, transit] = await Promise.all([
      api('my/trade-agreements'),
      api('my/trade-settlements'),
      api('my/trade-market'),
      api(`${statePrefix}/states/${Number(stateId)}/trade-duty`),
      api(`${statePrefix}/states/${Number(stateId)}/transit-toll`),
    ]);
    if (!host.isConnected) return;
    const relates = item =>
      Number(item.from_state_id) === Number(stateId) || Number(item.to_state_id) === Number(stateId);
    const tradeState = (data.states || []).find(state => Number(state.id) === Number(stateId));
    const landRouteRange = tradeState?.land_trade_limit;
    const seaRouteRange = tradeState?.sea_trade_limit;
    const routeLimit = value =>
      Number.isFinite(Number(value)) ? Number(value).toLocaleString('ru-RU') : '—';
    const agreements = (data.agreements || []).filter(relates),
      settlementRows = (settlements.lines || [])
        .filter(
          line =>
            Number(line.sender_state_id) === Number(stateId) ||
            Number(line.recipient_state_id) === Number(stateId) ||
            (line.transit_fees || []).some(fee => Number(fee.state_id) === Number(stateId)),
        )
        .map(line => {
          const fees =
            (line.transit_fees || [])
              .map(fee => `${escape(fee.state_name)} · ${Number(fee.amount || 0).toLocaleString('ru-RU')} G`)
              .join('<br>') || '—';
          return (
            `<tr><td>` +
            `${Number(line.year)}` +
            ` · ` +
            `${Number(line.turn)}` +
            `</td><td>` +
            `${escape(line.sender)}` +
            ` → ` +
            `${escape(line.recipient)}` +
            `</td><td>` +
            `${line.item_kind === 'gold' ? 'G' : escape(line.item_name)}` +
            `</td><td>` +
            `${Number(line.sent).toLocaleString('ru-RU')}` +
            `</td><td>` +
            `${Number(line.received).toLocaleString('ru-RU')}` +
            `</td><td>` +
            `${Number(line.lost).toLocaleString('ru-RU')}` +
            `</td><td>` +
            `${fees}` +
            `</td></tr>`
          );
        })
        .join('');
    const marketRows = (market.lines || [])
      .filter(
        line => Number(line.buyer_state_id) === Number(stateId) || Number(line.seller_state_id) === Number(stateId),
      )
      .map(
        line =>
          `<tr><td>` +
          `${Number(line.year)}` +
          ` · ` +
          `${Number(line.turn)}` +
          `</td><td>` +
          `${escape(line.zone)}` +
          `</td><td>` +
          `${escape(line.resource_name)}` +
          `</td><td>` +
          `${escape(line.seller)}` +
          ` → ` +
          `${escape(line.buyer)}` +
          `</td><td>` +
          `${Number(line.quantity).toLocaleString('ru-RU')}` +
          `</td><td>` +
          `${Number(line.internal_duty_amount || 0).toLocaleString('ru-RU')}` +
          ` G</td><td>` +
          `${Number(line.buyer_influence || 0).toLocaleString('ru-RU')}` +
          `</td></tr>`,
      )
      .join('');
    const cards = agreements
      .map(
        item =>
          `<article class="application-panel marriage-candidate"><strong>` +
          `${escape(item.from_state)}` +
          ` → ` +
          `${escape(item.to_state)}` +
          `</strong><span>` +
          `${escape(
            item.status === 'pending'
              ? 'Ожидает ответа'
              : item.status === 'accepted'
                ? 'Исполняется каждый ход'
                : item.status,
          )}` +
          `</span><p>Маршрут: ` +
          `${tradeRouteNames(item.route_province_ids || [])}` +
          `</p><p>Отправитель: ` +
          `${tradeTermsText(item.terms?.from_goods, item.terms?.from_gold)}` +
          `</p><p>Получатель: ` +
          `${tradeTermsText(item.terms?.to_goods, item.terms?.to_gold)}` +
          `</p></article>`,
      )
      .join('');
    const loyaltyEffect = Number(duty.loyalty_change_pp || 0),
      dutyForm =
        `<form class="application-panel trade-duty-form"><h4>Внутренняя пошлина</h4><label ` +
        `class="field"><span>Ставка государства · ` +
        `${Number(duty.cost)}` +
        ` ОП за изменение</span><input name="rate" type="number" min="0" max="30" step="0.5" ` +
        `value="` +
        `${Number(duty.rate)}` +
        `" ` +
        `${duty.changed_this_turn ? 'disabled' : ''}` +
        `></label><p class="hint">Базовая ставка — 15%. Доход от сбора поступает в Казну ` +
        `государства-покупателя. За каждый ход ставка выше базы снижает лояльность горожан ` +
        `на 0,25 п.п. за каждый процентный пункт ставки; ниже базы — повышает. Сейчас ` +
        `изменение: ` +
        `${loyaltyEffect > 0 ? '+' : ''}` +
        `${loyaltyEffect.toLocaleString('ru-RU')}` +
        ` п.п./ход. ` +
        `${duty.changed_this_turn ? 'В этом ходу ставку уже меняли.' : ''}` +
        `</p><button type="submit" ` +
        `${duty.changed_this_turn ? 'disabled' : ''}` +
        `>Изменить ставку</button></form>`;
    host.innerHTML =
      `<div class="trade-top-cards"><div class="trade-distance-card"><small>Торговая ` +
      `дистанция</small><strong>` +
      `${routeLimit(landRouteRange)}` +
      ` суша · ` +
      `${routeLimit(seaRouteRange)}` +
      ` море</strong><span>Максимальная длина маршрута с учётом Принципов государства.</` +
      `span></div>` +
      `${dutyForm}` +
      `<form class="application-panel transit-toll-form"><h4>Транзитный сбор</h4><label ` +
      `class="field"><span>Ставка за проход договора через государство, %</span><input ` +
      `name="rate" type="number" min="0" max="100" step="0.01" value="` +
      `${Number(transit.rate)}` +
      `"></label><p class="hint">По умолчанию 5%; можно установить 0%.</p><button ` +
      `type="submit">Сохранить ставку</button></form></div><p class="hint">Торговые ` +
      `договоры, поставки по ним и распределение товаров в торговых зонах для этого ` +
      `государства.</p><section class="application-panel"><h4>Договоры</h4>` +
      `${cards || '<p class="hint">Торговых договоров пока нет.</p>'}` +
      `</section><section class="application-panel"><h4>Поставки по договорам</h4>` +
      `${
        settlementRows
          ? `<div class="table-scroll"><table><thead><tr><th>Ход</th><th>Стороны</th><th>Ресурс /` +
            ` G</th><th>Отправлено</th><th>Получено</th><th>Потери</th><th>Пошлины третьих стран` +
            `</th></tr></thead><tbody>` +
            `${settlementRows}` +
            `</tbody></table></div>`
          : '<p class="hint">Поставок пока нет.</p>'
      }` +
      `</section><section class="application-panel"><h4>Рынок торговой зоны</h4>` +
      `${
        marketRows
          ? `<div class="table-scroll"><table><thead><tr><th>Ход</th><th>Зона</th><th>Ресурс</th>` +
            `<th>Источник → получатель</th><th>Количество</th><th>Пошлина покупателя</th><th>` +
            `Влияние получателя</th></tr></thead><tbody>` +
            `${marketRows}` +
            `</tbody></table></div>`
          : '<p class="hint">Расчёт рынка выполняется при смене хода. Пока нет записей ' +
            'завершённых торговых расчётов.</p>'
      }` +
      `</section>`;
    const transitForm = host.querySelector('.transit-toll-form');
    transitForm?.addEventListener('submit', async event => {
      event.preventDefault();
      const button = transitForm.querySelector('[type="submit"]');
      button.disabled = true;
      try {
        await api(`${statePrefix}/states/${Number(stateId)}/transit-toll`, {
          method: 'POST',
          body: JSON.stringify({rate: Number(transitForm.elements.rate.value)}),
        });
        showStatus('Транзитный сбор обновлён.', 4000);
        void renderTradeAgreements(host, stateId);
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    });
    const dutyFormNode = host.querySelector('.trade-duty-form');
    dutyFormNode?.addEventListener('submit', async event => {
      event.preventDefault();
      const button = dutyFormNode.querySelector('[type="submit"]');
      button.disabled = true;
      try {
        const rate = Number(dutyFormNode.elements.rate.value);
        const result = await api(`${statePrefix}/states/${Number(stateId)}/trade-duty`, {
          method: 'POST',
          body: JSON.stringify({rate}),
        });
        showStatus(
          result.unchanged
            ? 'Ставка не изменилась'
            : `Ставка обновлена${result.cost ? ` · списано ${result.cost} ОП` : ''}`,
          4000,
        );
        void renderTradeAgreements(host, stateId);
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    });
  } catch (error) {
    if (host.isConnected) host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

export {
  loadTradeAvailability,
  renderTradeProposal,
  syncTradeDraft,
  tradeAvailable,
  tradeGoodRows,
  tradeRouteNames,
  tradeTermsText,
} from './trade-proposal-ui.js?v=population-losses-modular-20261220';
