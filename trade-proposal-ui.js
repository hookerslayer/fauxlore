// Форма торгового предложения, выбор товаров и выбор маршрута на карте.
import {hasAuthenticatedSession} from './supabase-api.js?v=population-losses-modular-20261220';
import {api, escape, showStatus, ui, uiActions} from './ui-core.js?v=population-losses-modular-20261220';

export function tradeTermsText(goods, gold) {
  const parts = (goods || []).map(item => `${escape(item.name)} — ${Number(item.quantity).toLocaleString('ru-RU')}`);
  if (Number(gold) > 0) parts.push(`${Number(gold).toLocaleString('ru-RU')} G`);
  return parts.length ? parts.join(', ') : 'ничего';
}

export function tradeAvailable(data, stateId, name) {
  return Number(ui.tradeAvailability[Number(stateId)]?.find(row => row.name === name)?.available || 0);
}

const tradeAvailabilityLoads = new Map();

export async function loadTradeAvailability(stateId) {
  const key = Number(stateId);
  if (!key) return [];
  if (Object.prototype.hasOwnProperty.call(ui.tradeAvailability, key)) return ui.tradeAvailability[key];
  if (tradeAvailabilityLoads.has(key)) return tradeAvailabilityLoads.get(key);
  const request = api(`my/trade-availability/${key}`)
    .then(result => {
      ui.tradeAvailability[key] = result.resources || [];
      return ui.tradeAvailability[key];
    })
    .finally(() => {
      if (tradeAvailabilityLoads.get(key) === request) tradeAvailabilityLoads.delete(key);
    });
  tradeAvailabilityLoads.set(key, request);
  return request;
}

export function tradeAvailabilityLoaded(stateId) {
  return Object.prototype.hasOwnProperty.call(ui.tradeAvailability, Number(stateId));
}

export function tradeRouteNames(ids) {
  return ids
    .map(id => {
      const p = ui.allProvinces.find(row => Number(row.id) === Number(id));
      return `${escape(p?.name || 'Провинция')} · ID ${Number(id)}`;
    })
    .join(' → ');
}

function clearTradeRoutePick() {
  ui.tradeRoutePick = null;
  ui.tradeProposalDraft.route = [];
  window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
}

function returnToTradeAgreement(context) {
  ui.activeContractType = 'trade';
  ui.pendingTradeReturn = true;
  if (context?.adminStateId) {
    ui.pendingStateNavigation = {stateId: context.adminStateId, tab: 'Дипломатия'};
    uiActions.renderMenu('Государства');
  } else uiActions.renderMenu('Дипломатия');
}

export function syncTradeDraft(form) {
  ui.tradeProposalDraft.fromStateId = Number(form.elements.from_state.value) || null;
  ui.tradeProposalDraft.toStateId = Number(form.elements.to_state.value) || null;
  ui.tradeProposalDraft.fromGold = Number(form.elements.from_gold.value) || 0;
  ui.tradeProposalDraft.toGold = Number(form.elements.to_gold.value) || 0;
  for (const side of ['from', 'to'])
    ui.tradeProposalDraft[`${side}Goods`] = [
      ...form.querySelectorAll(`[data-trade-side="${side}"] .trade-good-row`),
    ].map(row => ({
      name: row.querySelector('select').value,
      quantity: Number(row.querySelector('input').value) || 0,
    }));
}

export function tradeGoodRows(resources, side, stateId, rows) {
  return (
    `<div class="trade-goods-list" data-trade-side="` +
    `${side}` +
    `">` +
    `${rows
      .map(
        (row, index) =>
          `<div class="trade-good-row"><select aria-label="Ресурс ` +
          `${index + 1}` +
          `"><option value="">Выберите ресурс</option>` +
          `${resources
            .map(
              r =>
                `<option value="` +
                `${escape(r.name)}` +
                `" ` +
                `${r.name === row.name ? 'selected' : ''}` +
                `>` +
                `${escape(r.name)}` +
                `</option>`,
            )
            .join('')}` +
          `</select><input type="number" min="0.01" step="0.01" value="` +
          `${Number(row.quantity) || ''}` +
          `" placeholder="Количество" aria-label="Количество ресурса ` +
          `${index + 1}` +
          `"><small data-available-note>` +
          `${
            !row.name
              ? 'Выберите ресурс'
              : tradeAvailabilityLoaded(stateId)
                ? `Доступно: ` + `${tradeAvailable(null, stateId, row.name).toLocaleString('ru-RU')}`
                : 'Загружаю доступное количество…'
          }` +
          `</small>` +
          `${rows.length > 1 ? `<button type="button" data-trade-remove aria-label="Удалить строку">×</button>` : ''}` +
          `</div>`,
      )
      .join('')}` +
    `<button type="button" class="trade-add-resource" data-trade-add="` +
    `${side}` +
    `" aria-label="Добавить ресурс">+</button></div>`
  );
}

export async function renderTradeProposal(host, options = {}) {
  const stateId = Number(options.stateId) || null;
  if (!host) return;
  host.innerHTML =
    '<section class="application-panel"><h4>Торговые договоры</h4><p class="hint">' +
    'Загружаю доступные товары и предложения…</p></section>';
  try {
    if (!(await hasAuthenticatedSession())) {
      if (host.isConnected)
        host.innerHTML =
          '<section class="application-panel"><h4>Торговые договоры</h4><p class="hint">' +
          'Войдите, чтобы предложить договор.</p></section>';
      return;
    }
    const data = await api('my/trade-agreements');
    if (!host.isConnected) return;
    const allOwn = data.states || [],
      own = stateId && ui.user.role === 'admin' ? allOwn.filter(s => Number(s.id) === stateId) : allOwn,
      targets = data.targets || [];
    if (stateId && ui.user.role === 'admin') ui.tradeProposalDraft.fromStateId = stateId;
    if (
      !ui.tradeProposalDraft.fromStateId ||
      !own.some(s => Number(s.id) === Number(ui.tradeProposalDraft.fromStateId))
    )
      ui.tradeProposalDraft.fromStateId = Number(own[0]?.id) || null;
    const eligible = targets.filter(
      s =>
        Number(s.id) !== Number(ui.tradeProposalDraft.fromStateId) &&
        (ui.user.role === 'admin' || !own.some(x => Number(x.id) === Number(s.id))),
    );
    if (
      !ui.tradeProposalDraft.toStateId ||
      !eligible.some(s => Number(s.id) === Number(ui.tradeProposalDraft.toStateId))
    )
      ui.tradeProposalDraft.toStateId = Number(eligible[0]?.id) || null;
    if (
      ui.tradeRoutePick &&
      (Number(ui.tradeRoutePick.fromStateId) !== Number(ui.tradeProposalDraft.fromStateId) ||
        Number(ui.tradeRoutePick.toStateId) !== Number(ui.tradeProposalDraft.toStateId) ||
        (stateId &&
          ui.tradeRoutePick.adminStateId != null &&
          Number(ui.tradeRoutePick.adminStateId) !== Number(stateId)))
    ) {
      ui.tradeRoutePick = null;
      window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
    }
    if (!ui.tradeProposalDraft.route.length) ui.tradeProposalDraft.route = [];
    const route = ui.tradeProposalDraft.route.length
      ? `<p class="trade-route-preview">${tradeRouteNames(ui.tradeProposalDraft.route)}</p>`
      : ui.tradeRoutePick?.ids.length
        ? `<p class="trade-route-preview" data-trade-route-progress>${tradeRouteNames(ui.tradeRoutePick.ids)}</p>`
        : '<p class="hint" data-trade-route-placeholder>Маршрут ещё не выбран.</p>';
    const routeStatus = ui.tradeRoutePick
      ? ui.tradeRoutePick.ids.length
        ? `Маршрут не завершён: выбрано провинций — ${ui.tradeRoutePick.ids.length}. ` +
          `Нажмите «Продолжить маршрут на карте».`
        : 'Маршрут не завершён. Нажмите «Продолжить маршрут на карте».'
      : ui.tradeProposalDraft.route.length
        ? 'Маршрут выбран'
        : 'Выберите города и промежуточные провинции кликами на карте.';
    const form =
      own.length && eligible.length
        ? `<form class="application-panel trade-agreement-form stack"><h4>Предложить торговый ` +
          `договор</h4><div class="editor-grid"><label class="field"><span>От имени государства` +
          `</span><select name="from_state" required>` +
          `${own
            .map(
              s =>
                `<option value="` +
                `${Number(s.id)}` +
                `" ` +
                `${Number(s.id) === Number(ui.tradeProposalDraft.fromStateId) ? 'selected' : ''}` +
                `>` +
                `${escape(s.name)}` +
                `</option>`,
            )
            .join('')}` +
          `</select></label><label class="field"><span>Государство-получатель</span><select ` +
          `name="to_state" required>` +
          `${eligible
            .map(
              s =>
                `<option value="` +
                `${Number(s.id)}` +
                `" ` +
                `${Number(s.id) === Number(ui.tradeProposalDraft.toStateId) ? 'selected' : ''}` +
                `>` +
                `${escape(s.name)}` +
                `</option>`,
            )
            .join('')}` +
          `</select></label></div><div class="trade-route-controls"><div class="inline-actions"><button ` +
          `type="button" data-trade-pick-route>` +
          `${ui.tradeRoutePick ? 'Продолжить маршрут на карте' : 'Выбрать маршрут на карте'}` +
          `</button>` +
          `${
            ui.tradeRoutePick
              ? '<button type="button" data-trade-route-cancel>Отменить выбор маршрута</button>'
              : ''
          }` +
          `</div><span data-trade-route-status>` +
          `${routeStatus}` +
          `</span>` +
          `${route}` +
          `</div><div class="trade-offer-grid"><section class="trade-offer-side"><h4>Ресурсы ` +
          `от вашего государства</h4>` +
          `${tradeGoodRows(
            data.resources || [],
            'from',
            ui.tradeProposalDraft.fromStateId,
            ui.tradeProposalDraft.fromGoods,
          )}` +
          `</section><section class="trade-offer-side"><h4>Ресурсы от получателя</h4>` +
          `${tradeGoodRows(
            data.resources || [],
            'to',
            ui.tradeProposalDraft.toStateId,
            ui.tradeProposalDraft.toGoods,
          )}` +
          `</section><label class="field"><span>G от вашего государства</span><input ` +
          `name="from_gold" type="number" min="0" step="0.01" value="` +
          `${Number(ui.tradeProposalDraft.fromGold) || 0}` +
          `"></label><label class="field"><span>G от получателя</span><input name="to_gold" ` +
          `type="number" min="0" step="0.01" value="` +
          `${Number(ui.tradeProposalDraft.toGold) || 0}` +
          `"></label></div><button class="primary" type="submit">Отправить предложение</button>` +
          `<p class="hint">Стоимость списывается по тарифу договора с учётом модификаторов ` +
          `государства.</p></form>`
        : '<p class="hint">Для предложения нужны закреплённое за вами государство и другое государство-получатель.</p>';
    const agreements = (data.agreements || []).filter(
      item => !stateId || Number(item.from_state_id) === stateId || Number(item.to_state_id) === stateId,
    );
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
          `</p><small>` +
          `${Number(item.created_year)}` +
          ` год · ` +
          `${Number(item.created_turn)}` +
          ` ход</small>` +
          `${
            item.status === 'pending' && item.incoming
              ? `<div class="inline-actions"><button type="button" data-trade-action="accept" data-` +
                `trade-id="` +
                `${Number(item.id)}` +
                `">Принять</button><button type="button" class="danger-button" data-trade-` +
                `action="decline" data-trade-id="` +
                `${Number(item.id)}` +
                `">Отклонить</button></div>`
              : ''
          }` +
          `${
            ['pending', 'accepted'].includes(item.status) && (!item.incoming || ui.user.role === 'admin')
              ? `<div class="inline-actions"><button type="button" class="danger-button" data-trade-` +
                `action="cancel" data-trade-id="` +
                `${Number(item.id)}` +
                `">Расторгнуть / отозвать</button></div>`
              : ''
          }` +
          `</article>`,
      )
      .join('');
    host.innerHTML = form;
    const tradeForm = host.querySelector('.trade-agreement-form');
    if (!tradeForm) return;
    const refreshAvailability = async side => {
      const stateId = Number(tradeForm.elements[side === 'from' ? 'from_state' : 'to_state'].value);
      let failed = false;
      try {
        await loadTradeAvailability(stateId);
      } catch (error) {
        failed = true;
        showStatus(error.message, 5000);
      }
      if (!tradeForm.isConnected) return;
      const loaded = !failed && tradeAvailabilityLoaded(stateId);
      for (const row of tradeForm.querySelectorAll(`[data-trade-side="${side}"] .trade-good-row`)) {
        const name = row.querySelector('select').value,
          note = row.querySelector('[data-available-note]'),
          input = row.querySelector('input');
        if (!name) {
          note.textContent = 'Выберите ресурс';
          input.removeAttribute('max');
        } else if (!loaded) {
          note.textContent = 'Не удалось загрузить доступное количество. Выберите ресурс ещё раз.';
          input.removeAttribute('max');
        } else {
          const qty = tradeAvailable(data, stateId, name);
          note.textContent = `Доступно: ${qty.toLocaleString('ru-RU')}`;
          input.max = String(qty);
        }
      }
    };
    tradeForm.addEventListener('change', event => {
      if (event.target.name === 'from_state' || event.target.name === 'to_state') {
        ui.tradeProposalDraft.route = [];
        ui.tradeRoutePick = null;
        window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
        tradeForm.querySelector('.trade-route-preview')?.remove();
        tradeForm.querySelector('[data-trade-route-cancel]')?.remove();
        const pickRoute = tradeForm.querySelector('[data-trade-pick-route]');
        if (pickRoute) pickRoute.textContent = 'Выбрать маршрут на карте';
        const placeholder = tradeForm.querySelector('[data-trade-route-placeholder]');
        if (!placeholder) {
          const note = document.createElement('p');
          note.className = 'hint';
          note.dataset.tradeRoutePlaceholder = '';
          note.textContent = 'Маршрут ещё не выбран.';
          tradeForm.querySelector('.trade-route-controls')?.append(note);
        }
        const status = tradeForm.querySelector('[data-trade-route-status]');
        if (status) status.textContent = 'Выберите города и промежуточные провинции кликами на карте.';
        void refreshAvailability(event.target.name === 'from_state' ? 'from' : 'to');
      } else if (event.target.matches('.trade-good-row select')) {
        const row = event.target.closest('.trade-good-row'),
          name = event.target.value,
          side = row.closest('.trade-goods-list').dataset.tradeSide,
          stateId = Number(tradeForm.elements[side === 'from' ? 'from_state' : 'to_state'].value);
        const duplicates = [...row.closest('.trade-goods-list').querySelectorAll('.trade-good-row select')].filter(
          select => select.value === name,
        );
        if (name && duplicates.length > 1) {
          event.target.value = '';
          showStatus('Каждый ресурс можно добавить только один раз на сторону договора.', 3500);
        }
        const selectedName = event.target.value;
        const loaded = tradeAvailabilityLoaded(stateId);
        row.querySelector('[data-available-note]').textContent = !selectedName
          ? 'Выберите ресурс'
          : loaded
            ? `Доступно: ${tradeAvailable(data, stateId, selectedName).toLocaleString('ru-RU')}`
            : 'Загружаю доступное количество…';
        if (selectedName && loaded)
          row.querySelector('input').max = String(tradeAvailable(data, stateId, selectedName));
        else row.querySelector('input').removeAttribute('max');
        if (selectedName && !loaded) void refreshAvailability(side);
      }
      syncTradeDraft(tradeForm);
    });
    tradeForm.addEventListener('input', () => syncTradeDraft(tradeForm));
    tradeForm.querySelectorAll('[data-trade-add]').forEach(
      button =>
        (button.onclick = () => {
          syncTradeDraft(tradeForm);
          ui.tradeProposalDraft[`${button.dataset.tradeAdd}Goods`].push({name: '', quantity: 0});
          void renderTradeProposal(host, options);
        }),
    );
    tradeForm.querySelectorAll('[data-trade-remove]').forEach(
      button =>
        (button.onclick = () => {
          const side = button.closest('.trade-goods-list').dataset.tradeSide;
          syncTradeDraft(tradeForm);
          ui.tradeProposalDraft[`${side}Goods`].splice(
            [...button.closest('.trade-goods-list').querySelectorAll('.trade-good-row')].indexOf(
              button.closest('.trade-good-row'),
            ),
            1,
          );
          void renderTradeProposal(host, options);
        }),
    );
    void refreshAvailability('from');
    void refreshAvailability('to');
    tradeForm.querySelector('[data-trade-pick-route]').onclick = () => {
      syncTradeDraft(tradeForm);
      const fromStateId = Number(tradeForm.elements.from_state.value),
        toStateId = Number(tradeForm.elements.to_state.value);
      const fromState = own.find(s => Number(s.id) === fromStateId);
      const resume =
        ui.tradeRoutePick &&
        Number(ui.tradeRoutePick.fromStateId) === fromStateId &&
        Number(ui.tradeRoutePick.toStateId) === toStateId;
      ui.activeContractType = 'trade';
      if (resume) {
        ui.tradeRoutePick.adminStateId = stateId;
        ui.tradeRoutePick.landLimit = Number(fromState?.land_trade_limit);
        ui.tradeRoutePick.seaLimit = Number(fromState?.sea_trade_limit);
      } else {
        ui.tradeProposalDraft.route = [];
        ui.tradeRoutePick = {
          fromStateId,
          toStateId,
          adminStateId: stateId,
          ids: [],
          hasSea: false,
          landLimit: Number(fromState?.land_trade_limit),
          seaLimit: Number(fromState?.sea_trade_limit),
        };
      }
      const pick = ui.tradeRoutePick;
      uiActions.showMap();
      window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: true, ids: [...pick.ids]}}));
      const limitsText =
        Number.isFinite(pick.landLimit) && Number.isFinite(pick.seaLimit)
          ? ` Лимит: ${pick.landLimit} пров. по суше, ${pick.seaLimit} по морю.`
          : '';
      const continueText = pick.ids.length
        ? ` Маршрут не завершён: выбрано провинций — ${pick.ids.length}. ` +
          `Кликните по выбранной провинции, чтобы убрать её из маршрута.`
        : ' Кликните по уже выбранной провинции, чтобы убрать её из маршрута.';
      showStatus(
        `Выберите на карте начальный город, маршрут по соседним провинциям и город получателя.` +
          `${limitsText}${continueText} Esc — отмена.`,
        0,
      );
    };
    tradeForm.querySelector('[data-trade-route-cancel]')?.addEventListener('click', () => {
      syncTradeDraft(tradeForm);
      clearTradeRoutePick();
      showStatus('Выбор маршрута отменён.', 2500);
      void renderTradeProposal(host, options);
    });
    tradeForm.addEventListener('submit', async event => {
      event.preventDefault();
      syncTradeDraft(tradeForm);
      const button = tradeForm.querySelector('[type="submit"]');
      try {
        const route = ui.tradeProposalDraft.route.map(Number);
        if (route.length < 2) throw new Error('Сначала выберите маршрут на карте');
        const cleanGoods = side =>
          ui.tradeProposalDraft[`${side}Goods`]
            .filter(row => row.name && Number(row.quantity) > 0)
            .map(row => ({name: row.name, quantity: Number(row.quantity)}));
        const fromGoods = cleanGoods('from'),
          toGoods = cleanGoods('to');
        const payload = {
          from_state_id: Number(tradeForm.elements.from_state.value),
          to_state_id: Number(tradeForm.elements.to_state.value),
          from_city_province_id: route[0],
          to_city_province_id: route.at(-1),
          route_province_ids: route,
          from_goods: fromGoods,
          to_goods: toGoods,
          from_gold: Number(tradeForm.elements.from_gold.value || 0),
          to_gold: Number(tradeForm.elements.to_gold.value || 0),
        };
        button.disabled = true;
        const preview = await api('my/trade-agreements/preview-route', {method: 'POST', body: JSON.stringify(payload)});
        await api('my/trade-agreements', {method: 'POST', body: JSON.stringify(payload)});
        ui.tradeProposalDraft = {
          fromStateId: payload.from_state_id,
          toStateId: null,
          route: [],
          fromGoods: [{name: '', quantity: 0}],
          toGoods: [{name: '', quantity: 0}],
          fromGold: 0,
          toGold: 0,
        };
        window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
        showStatus(
          ui.user.role === 'admin'
            ? 'Предложение создано'
            : `Предложение отправлено · ${Number(preview.proposal_cost).toLocaleString('ru-RU')} ОП`,
          4000,
        );
        void renderTradeProposal(host, options);
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    });
    host.querySelectorAll('[data-trade-action]').forEach(button =>
      button.addEventListener('click', async () => {
        button.disabled = true;
        try {
          const prefix = ui.user.role === 'admin' ? 'admin' : 'my';
          const result = await api(
            `${prefix}/trade-agreements/${Number(button.dataset.tradeId)}/${button.dataset.tradeAction}`,
            {method: 'POST', body: '{}'},
          );
          showStatus(result.status === 'accepted' ? 'Договор согласован' : 'Статус договора обновлён', 4000);
          void renderTradeProposal(host, options);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
  } catch (error) {
    if (host.isConnected)
      host.innerHTML =
        `<section class="application-panel"><h4>Торговые договоры</h4><p class="form-` +
        `message">` +
        `${escape(error.message)}` +
        `</p></section>`;
  }
}

window.addEventListener('trade:route-province-picked', event => {
  const province = event.detail;
  if (!ui.tradeRoutePick || !province) return;
  const id = Number(province.id),
    first = ui.tradeRoutePick.ids.length === 0,
    last = ui.tradeRoutePick.ids.at(-1);
  const stateId = Number(province.layers?.states?.id),
    isCity =
      province.kind === 'land' &&
      (province.has_capital_marker ||
        province.has_city_marker ||
        ui.mapMarkers.some(marker => Number(marker.province_id) === id && ['capital', 'city'].includes(marker.type)));
  if (first) {
    if (!isCity || stateId !== ui.tradeRoutePick.fromStateId) {
      showStatus('Начните маршрут с города или столицы своего государства.', 3500);
      return;
    }
    ui.tradeRoutePick.ids.push(id);
    showStatus(`Начало маршрута: ${province.name || id}. Выбирайте соседние провинции или город получателя.`, 0);
    window.dispatchEvent(new CustomEvent('trade:route-progress', {detail: {ids: [...ui.tradeRoutePick.ids]}}));
    return;
  }
  if (ui.tradeRoutePick.ids.includes(id)) {
    const index = ui.tradeRoutePick.ids.indexOf(id);
    const removed = ui.tradeRoutePick.ids.slice(index);
    ui.tradeRoutePick.ids = ui.tradeRoutePick.ids.slice(0, index);
    ui.tradeRoutePick.hasSea = ui.tradeRoutePick.ids.some(
      provinceId => ui.allProvinces.find(row => Number(row.id) === Number(provinceId))?.kind === 'sea',
    );
    window.dispatchEvent(new CustomEvent('trade:route-progress', {detail: {ids: [...ui.tradeRoutePick.ids]}}));
    if (!ui.tradeRoutePick.ids.length) {
      showStatus(`Провинция «${province.name || id}» убрана из маршрута. Выберите начальный город.`, 0);
    } else {
      showStatus(
        `Провинция «${province.name || id}» убрана из маршрута` +
          (removed.length > 1 ? ` вместе со следующими провинциями (${removed.length - 1})` : '') +
          `. Выберите следующую соседнюю провинцию или город получателя.`,
        0,
      );
    }
    return;
  }
  if (!(ui.provinceAdjacency[last] || []).some(value => Number(value) === id)) {
    showStatus('Следующая провинция должна быть соседней. Выберите промежуточную провинцию.', 3500);
    return;
  }
  const hasSea = ui.tradeRoutePick.hasSea || province.kind === 'sea',
    limit = Number(hasSea ? ui.tradeRoutePick.seaLimit : ui.tradeRoutePick.landLimit);
  if (!Number.isFinite(limit)) {
    showStatus('Не удалось определить лимит торгового маршрута. Обновите страницу.', 3500);
    return;
  }
  if (ui.tradeRoutePick.ids.length >= limit) {
    showStatus(`Торговый маршрут ограничен ${limit} провинциями.`, 3500);
    return;
  }
  ui.tradeRoutePick.ids.push(id);
  ui.tradeRoutePick.hasSea = hasSea;
  window.dispatchEvent(new CustomEvent('trade:route-progress', {detail: {ids: [...ui.tradeRoutePick.ids]}}));
  if (isCity && stateId === ui.tradeRoutePick.toStateId) {
    const context = ui.tradeRoutePick;
    ui.tradeProposalDraft.route = [...context.ids];
    ui.tradeProposalDraft.fromStateId = context.fromStateId;
    ui.tradeProposalDraft.toStateId = context.toStateId;
    ui.tradeRoutePick = null;
    window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
    showStatus('Маршрут выбран.', 3000);
    returnToTradeAgreement(context);
    return;
  }
  showStatus(
    `Провинция добавлена (${ui.tradeRoutePick.ids.length}/${limit}). Выберите следующую соседнюю провинцию.`,
    0,
  );
});

window.addEventListener('trade:route-cancelled', () => {
  if (!ui.tradeRoutePick) return;
  const context = ui.tradeRoutePick;
  clearTradeRoutePick();
  showStatus('Выбор маршрута отменён.', 2500);
  returnToTradeAgreement(context);
});

function renderTradeRoutePanel() {
  const pick = ui.tradeRoutePick;
  if (!pick || document.body.dataset.view !== 'map') return;
  let panel = document.getElementById('trade-route-panel');
  if (!panel) {
    panel = document.createElement('section');
    panel.id = 'trade-route-panel';
    panel.className = 'surface trade-route-panel';
    panel.setAttribute('aria-label', 'Выбор маршрута торгового договора');
    panel.addEventListener('click', event => {
      const button = event.target.closest('button');
      if (!button || !ui.tradeRoutePick) return;
      const context = ui.tradeRoutePick;
      if (button.matches('[data-trade-route-back]')) {
        window.dispatchEvent(new CustomEvent('trade:route-pick', {detail: {active: false, clear: true}}));
        showStatus('Выбор маршрута приостановлен. Данные договора сохранены.', 3000);
        returnToTradeAgreement(context);
      } else if (button.matches('[data-trade-route-cancel]')) {
        clearTradeRoutePick();
        showStatus('Выбор маршрута отменён.', 2500);
        returnToTradeAgreement(context);
      }
    });
    document.body.append(panel);
  }
  const ids = pick.ids || [];
  const limit = Number(pick.hasSea ? pick.seaLimit : pick.landLimit);
  const last = ids.length ? ui.allProvinces.find(row => Number(row.id) === Number(ids.at(-1))) : null;
  panel.innerHTML =
    `<div class="trade-route-panel-info"><strong>Маршрут торгового договора</strong>` +
    `<span data-trade-route-count>Провинций: ${ids.length}${Number.isFinite(limit) ? ` / ${limit}` : ''}</span>` +
    `<span class="trade-route-panel-hint">` +
    `${
      ids.length
        ? `Последняя выбранная: ${escape(last?.name || 'Провинция')} · ID ${Number(ids.at(-1))}. ` +
          `Повторный клик по выбранной провинции убирает её из маршрута.`
        : 'Кликните начальный город своего государства, затем соседние провинции.'
    }` +
    `</span></div>` +
    `<div class="trade-route-panel-actions"><button type="button" data-trade-route-back>Вернуться к договору</button>` +
    `<button type="button" data-trade-route-cancel>Отменить маршрут</button></div>`;
}

window.addEventListener('trade:route-pick', event => {
  if (event.detail?.active) renderTradeRoutePanel();
  else document.getElementById('trade-route-panel')?.remove();
});

window.addEventListener('trade:route-progress', () => {
  if (ui.tradeRoutePick) renderTradeRoutePanel();
});
