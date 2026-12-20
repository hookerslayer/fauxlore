// Раздел «Дипломатия»: династические предложения, договоры и эмблемы государств.
import {api, escape, showStatus, ui, uiActions} from './ui-core.js?v=population-losses-modular-20261220';
import {tradeTermsText, tradeRouteNames, renderTradeProposal} from './trade-ui.js?v=population-losses-modular-20261220';
import {
  hasAuthenticatedSession,
  militaryApi,
  playerContactsApi,
} from './supabase-api.js?v=population-losses-modular-20261220';
import {renderMilitaryContract, renderMilitaryDiplomacy} from './military-ui.js?v=population-losses-modular-20261220';

export function hydrateDiplomacyFlags(root) {
  if (!root) return;
  root.querySelectorAll('[data-state-flag]').forEach(async flag => {
    const id = Number(flag.dataset.stateFlag);
    if (!id) return;
    try {
      let emblem = ui.stateEmblemCache.get(id);
      if (!emblem) {
        emblem = await api(`state-emblem/${id}`);
        ui.stateEmblemCache.set(id, emblem || {});
      }
      if (emblem?.emblem_url) {
        flag.style.backgroundImage = `url("${emblem.emblem_url}")`;
        flag.classList.add('has-emblem');
      }
    } catch {
      /* The state color remains as a usable fallback when no emblem is available. */
    }
  });
}

window.addEventListener('ui:hydrate-state-flags', event => hydrateDiplomacyFlags(event.detail?.root));

export async function renderDynasticDiplomacy(host, options = {}) {
  const stateId = Number(options.stateId) || null,
    isAdminState = ui.user?.role === 'admin' && stateId !== null;
  host.innerHTML = '<h3>Династические браки</h3><p class="hint">Загружаю дипломатические предложения…</p>';
  try {
    if (!(await hasAuthenticatedSession())) {
      if (host.isConnected)
        host.innerHTML =
          '<h3>Династические браки</h3><p class="hint">Войдите через Google, чтобы открыть ' +
          'дипломатические предложения.</p>';
      return;
    }
    const [data, tradeData, proposalData] = await Promise.all([
      api('my/marriage-offers'),
      api('my/trade-agreements'),
      api('my/diplomatic-proposals'),
    ]);
    if (!host.isConnected) return;
    const contextStateId = stateId || Number(data.states?.[0]?.id) || null;
    const militarySnapshot = contextStateId ? await militaryApi('snapshot', contextStateId).catch(() => null) : null;
    const states = (ui.categories || [])
      .filter(row => row.layer === 'states')
      .map(row => ({id: Number(row.id), name: row.name, color: row.color}));
    const relationRows = militarySnapshot?.states || [];
    const relationFor = id => {
      const war = relationRows.find(row => Number(row.id) === Number(id));
      if (war?.relation?.includes('war')) return 'Война';
      const agreements = (tradeData.agreements || []).filter(
        row => [Number(row.from_state_id), Number(row.to_state_id)].includes(Number(id)) && row.status === 'accepted',
      );
      if (agreements.length) return 'Торговый договор';
      const passage = militarySnapshot?.diplomacy?.find(
        row =>
          row.kind === 'passage' &&
          row.status === 'accepted' &&
          [Number(row.from_state_id), Number(row.to_state_id)].includes(Number(id)),
      );
      if (passage) return 'Право прохода';
      const marriage = (data.incoming || [])
        .concat(data.outgoing || [])
        .some(
          row => [Number(row.from_state_id), Number(row.to_state_id)].includes(Number(id)) && row.status === 'accepted',
        );
      return marriage ? 'Династический брак' : 'Нейтрально';
    };
    const stateRowsHtml = states
      .filter(row => row.id !== contextStateId)
      .map(
        row =>
          `<button type="button" class="diplomacy-state-row" data-diplomacy-state="` +
          `${row.id}` +
          `"><span class="diplomacy-flag" data-state-flag="` +
          `${row.id}` +
          `" style="--state-color:` +
          `${escape(row.color)}` +
          `"></span><span class="diplomacy-state-name">` +
          `${escape(row.name)}` +
          `</span><span class="badge">` +
          `${escape(relationFor(row.id))}` +
          `</span></button>`,
      )
      .join('');
    const multilateralCards = (proposalData.proposals || [])
      .map(
        proposal =>
          `<article class="application-panel diplomacy-proposal-card"><header><strong>` +
          `${escape(proposal.title)}` +
          `</strong><span class="badge">` +
          `${escape(
            {
              pending: 'Ожидает ответов',
              active: 'Действует',
              rejected: 'Отклонено',
              cancelled: 'Отозвано',
              ended: 'Завершено',
            }[proposal.status] || proposal.status,
          )}` +
          `</span></header><p class="hint">Инициатор: ` +
          `${escape(proposal.proposer_state)}` +
          `</p><p>` +
          `${escape(proposal.terms)}` +
          `</p><div class="diplomacy-participants">` +
          `${(proposal.participants || [])
            .map(
              item =>
                `<span>` +
                `${escape(item.state_name)}` +
                ` · ` +
                `${escape(
                  {pending: 'ожидает', accepted: 'принято', rejected: 'отклонено'}[item.decision] || item.decision,
                )}` +
                `</span>`,
            )
            .join('')}` +
          `</div>` +
          `${
            proposal.status === 'pending'
              ? (proposal.participants || [])
                  .filter(
                    item =>
                      item.decision === 'pending' &&
                      (ui.user.role === 'admin' ||
                        (data.states || []).some(s => Number(s.id) === Number(item.state_id))),
                  )
                  .map(
                    item =>
                      `<button type="button" data-proposal-action="accept" data-proposal-id="` +
                      `${Number(proposal.id)}` +
                      `" data-proposal-state="` +
                      `${Number(item.state_id)}` +
                      `">Принять от имени ` +
                      `${escape(item.state_name)}` +
                      `</button><button type="button" class="danger-button" data-proposal-action="reject" ` +
                      `data-proposal-id="` +
                      `${Number(proposal.id)}` +
                      `" data-proposal-state="` +
                      `${Number(item.state_id)}` +
                      `">Отклонить</button>`,
                  )
                  .join('')
              : ''
          }` +
          `${
            proposal.status === 'active'
              ? `<button type="button" class="danger-button" data-proposal-action="end" data-` +
                `proposal-id="` +
                `${Number(proposal.id)}` +
                `">Завершить договор</button>`
              : ''
          }` +
          `${
            proposal.status === 'pending' && Number(proposal.proposer_state_id) === contextStateId
              ? `<button type="button" class="danger-button" data-proposal-action="cancel" data-` +
                `proposal-id="` +
                `${Number(proposal.id)}` +
                `">Отозвать предложение</button>`
              : ''
          }` +
          `</article>`,
      )
      .join('');
    const multiCreate =
      states.length >= 3 && (ui.user.role === 'admin' || data.states?.length)
        ? `<form class="application-panel diplomacy-multilateral-form"><h4>Новое ` +
          `многостороннее предложение</h4>` +
          `${
            isAdminState
              ? `<input type="hidden" name="proposer_state_id" value="` + `${stateId}` + `">`
              : ui.user.role === 'admin'
                ? `<label class="field"><span>От имени государства</span><select ` +
                  `name="proposer_state_id" required>` +
                  `${states
                    .map(row => `<option value="` + `${row.id}` + `">` + `${escape(row.name)}` + `</option>`)
                    .join('')}` +
                  `</select></label>`
                : ''
          }` +
          `<label class="field"><span>Название</span><input name="title" maxlength="160" ` +
          `required></label><label class="field"><span>Условия договора</span><textarea ` +
          `name="terms" rows="4" maxlength="10000" required></textarea></label><fieldset ` +
          `class="diplomacy-participant-picker"><legend>Участники (выберите минимум два)</` +
          `legend>` +
          `${states
            .filter(row => row.id !== contextStateId)
            .map(
              row =>
                `<label><input type="checkbox" name="participant_state_ids" value="` +
                `${row.id}` +
                `"><span>` +
                `${escape(row.name)}` +
                `</span></label>`,
            )
            .join('')}` +
          `</fieldset><button class="primary" type="submit">Отправить текстовое предложение</` +
          `button></form>`
        : '<p class="hint">Для предложения нужен доступ хотя бы к одному государству.</p>';
    const participantLabel = person =>
      `${person.name} ${person.surname || ''} · ${person.age} лет · ${person.gender} · ${person.race}`.trim();
    const sendForm =
      !isAdminState && data.states.length && data.targets.length
        ? `<form class="dynastic-offer-form stack"><label class="field"><span>От имени ` +
          `государства</span><select name="from_state" required>` +
          `${data.states
            .map(
              state =>
                `<option value="` +
                `${Number(state.id)}` +
                `">` +
                `${escape(state.name)}` +
                ` · ` +
                `${escape(state.authority || 'Форма власти не задана')}` +
                `</option>`,
            )
            .join('')}` +
          `</select></label><label class="field"><span>Государство-получатель</span><select ` +
          `name="to_state" required></select></label><label class="field"><span>Персонаж ` +
          `вашего государства</span><select name="from_character" required></select></label>` +
          `<label class="field"><span>Персонаж государства-получателя (противоположный пол)</` +
          `span><select name="to_character" required></select></label><div class="marriage-` +
          `warning" data-marriage-warning role="status">Выберите персонажей, чтобы увидеть ` +
          `последствия договора.</div><button class="primary" type="submit">Отправить ` +
          `предложение</button></form>`
        : '<p class="hint">Предложения династического брака создаются игроками государств.</p>';
    const statusLabel = status =>
      ({
        pending: 'Ожидает ответа',
        accepted: 'Заключён',
        declined: 'Отклонён',
        rejected: 'Отклонён',
        cancelled: 'Отозван',
        ended: 'Расторгнут',
        active: 'Действует',
        awaiting_admin: 'Ожидает решения администратора',
      })[status] ||
      status ||
      'Статус неизвестен';
    const proposalCard = (proposal, incoming) =>
      `<article class="application-panel marriage-candidate"><strong>Династический брак · ` +
      `${escape(proposal.from_state)}` +
      ` → ` +
      `${escape(proposal.to_state)}` +
      `</strong><span>` +
      `${escape(statusLabel(proposal.status))}` +
      `</span><span>` +
      `${escape(proposal.from_ruler)}` +
      ` ↔ ` +
      `${escape(proposal.to_ruler)}` +
      `</span><p class="hint">Законность детей: ` +
      `${
        proposal.lawful_for_children
          ? 'дети будут законными наследниками в государстве матери-Династии и войдут в её семейный реестр'
          : 'брак не даёт детям законного права на наследование'
      }` +
      `. Зачатие: ` +
      `${
        proposal.child_race &&
        Number(proposal.from_age) < (proposal.from_gender === 'Мужской' ? 60 : 45) &&
        Number(proposal.to_age) < (proposal.to_gender === 'Мужской' ? 60 : 45)
          ? `возможно, раса ребёнка — ` + `${escape(proposal.child_race)}`
          : 'невозможно по возрасту или сочетаемости рас'
      }` +
      `.</p><small>` +
      `${new Date(proposal.created_at).toLocaleDateString('ru-RU')}` +
      `</small>` +
      `${
        incoming && proposal.status === 'pending'
          ? `<div class="inline-actions"><button type="button" data-marriage-decision="accept" ` +
            `data-proposal-id="` +
            `${Number(proposal.id)}` +
            `">Принять</button><button type="button" class="danger-button" data-marriage-` +
            `decision="reject" data-proposal-id="` +
            `${Number(proposal.id)}` +
            `">Отклонить</button></div>`
          : ''
      }` +
      `</article>`;
    const relevant = item => !stateId || Number(item.from_state_id) === stateId || Number(item.to_state_id) === stateId;
    const marriageRecords = (data.incoming || []).map(item => ({
      ...item,
      contractType: 'marriage',
      incoming: Number(item.to_state_id) === stateId || (!stateId && ui.user.role !== 'admin'),
    }));
    const marriageIncoming = isAdminState
      ? marriageRecords.filter(item => Number(item.to_state_id) === stateId)
      : (data.incoming || []).map(item => ({...item, contractType: 'marriage', incoming: true}));
    const marriageOutgoing = isAdminState
      ? marriageRecords.filter(item => Number(item.from_state_id) === stateId)
      : (data.outgoing || []).map(item => ({...item, contractType: 'marriage', incoming: false}));
    const tradeRecords = (tradeData.agreements || []).filter(relevant).map(item => ({...item, contractType: 'trade'}));
    const tradeIncoming = tradeRecords.filter(
      item => Number(item.to_state_id) === stateId || (!stateId && item.incoming),
    );
    const tradeOutgoing = tradeRecords.filter(
      item => Number(item.from_state_id) === stateId || (!stateId && !item.incoming),
    );
    const tradeCard = (item, incoming) =>
      `<article class="application-panel marriage-candidate"><strong>Торговый договор · ` +
      `${escape(item.from_state)}` +
      ` → ` +
      `${escape(item.to_state)}` +
      `</strong><span>` +
      `${escape(statusLabel(item.status))}` +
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
        item.status === 'pending' && incoming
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
        ['pending', 'accepted'].includes(item.status) && (!incoming || ui.user.role === 'admin')
          ? `<div class="inline-actions"><button type="button" class="danger-button" data-trade-` +
            `action="cancel" data-trade-id="` +
            `${Number(item.id)}` +
            `">Отозвать / расторгнуть</button></div>`
          : ''
      }` +
      `</article>`;
    const incoming = [...marriageIncoming, ...tradeIncoming].sort((a, b) =>
      String(b.created_at || '').localeCompare(String(a.created_at || '')),
    );
    const outgoing = [...marriageOutgoing, ...tradeOutgoing].sort((a, b) =>
      String(b.created_at || '').localeCompare(String(a.created_at || '')),
    );
    const outgoingRows = outgoing
      .map(
        item =>
          `<tr><td>` +
          `${escape(item.to_state || '—')}` +
          `</td><td>` +
          `${item.contractType === 'trade' ? 'Торговый договор' : 'Династический брак'}` +
          `</td><td>` +
          `${escape(statusLabel(item.status))}` +
          `</td></tr>`,
      )
      .join('');
    host.innerHTML =
      `<div class="state-menu stack diplomacy-page"><h3>Дипломатия</h3><nav ` +
      `class="diplomacy-tabs" aria-label="Разделы дипломатии"><button type="button" ` +
      `class="active" data-diplomacy-tab="countries" aria-selected="true">Государства</` +
      `button><button type="button" data-diplomacy-tab="summary" aria-selected="false">` +
      `Дипломатическая сводка</button></nav><section class="diplomacy-view" data-diplomacy-` +
      `view="countries"><div class="diplomacy-state-list">` +
      `${stateRowsHtml || '<p class="hint">Нет других государств для отображения.</p>'}` +
      `</div></section><section class="diplomacy-view" data-diplomacy-view="summary" ` +
      `hidden><h4>Договоры и дипломатические состояния</h4><div class="diplomacy-existing">` +
      `<section class="application-panel"><h4>Предложить договор</h4><label class="field">` +
      `<span>Тип договора</span><select data-contract-type><option ` +
      `value="dynastic_marriage" ` +
      `${ui.activeContractType === 'dynastic_marriage' ? 'selected' : ''}` +
      `>Династический брак</option><option value="trade" ` +
      `${ui.activeContractType === 'trade' ? 'selected' : ''}` +
      `>Торговый договор</option></select></label><div data-contract-` +
      `panel="dynastic_marriage" ` +
      `${ui.activeContractType === 'dynastic_marriage' ? '' : 'hidden'}` +
      `>` +
      `${sendForm}` +
      `</div><div data-contract-panel="trade" ` +
      `${ui.activeContractType === 'trade' ? '' : 'hidden'}` +
      `><div data-trade-proposal></div></div></section><section class="application-panel">` +
      `<h4>Входящие договоры</h4>` +
      `${
        incoming.length
          ? `<div class="marriage-candidates">` +
            `${incoming
              .map(item => (item.contractType === 'marriage' ? proposalCard(item, true) : tradeCard(item, true)))
              .join('')}` +
            `</div>`
          : '<p class="hint">Входящих договоров нет.</p>'
      }` +
      `</section><section class="application-panel"><h4>Отправленные договоры</h4>` +
      `${
        outgoing.length
          ? `<div class="table-scroll"><table class="state-data-table diplomacy-contract-table">` +
            `<thead><tr><th>Государство</th><th>Тип договора</th><th>Статус договора</th></tr></` +
            `thead><tbody>` +
            `${outgoingRows}` +
            `</tbody></table></div>`
          : '<p class="hint">Отправленных договоров нет.</p>'
      }` +
      `</section><section class="application-panel"><h4>Многосторонние договоры</h4>` +
      `${multiCreate}` +
      `${multilateralCards || '<p class="hint">Договоров пока нет.</p>'}` +
      `</section></div></section><dialog class="diplomacy-dialog"><div class="modal-shell ` +
      `surface"><header><strong data-diplomacy-modal-title></strong><button type="button" ` +
      `class="icon-button" data-diplomacy-close aria-label="Закрыть">×</button></header>` +
      `<div class="diplomacy-modal-content" data-diplomacy-modal-content></div></div></` +
      `dialog></div>`;
    hydrateDiplomacyFlags(host);
    const contractSelect = host.querySelector('[data-contract-type]');
    const contractSection = contractSelect?.closest('section');
    for (const [kind, label] of [
      ['war', 'Объявить войну'],
      ['peace', 'Заключить мир'],
      ['passage', 'Право прохода'],
    ]) {
      contractSelect.add(new Option(label, kind));
      const panel = document.createElement('div');
      panel.dataset.contractPanel = kind;
      panel.hidden = ui.activeContractType !== kind;
      panel.innerHTML = '<p class="hint">Загружаю форму…</p>';
      contractSection.append(panel);
    }
    if (['war', 'peace', 'passage'].includes(ui.activeContractType)) {
      contractSelect.value = ui.activeContractType;
      host.querySelectorAll('[data-contract-panel]').forEach(panel => {
        panel.hidden = panel.dataset.contractPanel !== ui.activeContractType;
      });
    }
    const militaryRelations = document.createElement('div');
    militaryRelations.className = 'diplomacy-military';
    host.querySelector('[data-diplomacy-view="summary"] .diplomacy-existing').append(militaryRelations);
    void renderMilitaryDiplomacy(militaryRelations, {stateId, notify: message => showStatus(message, 4000)});
    const showMilitaryContract = kind => {
      if (['war', 'peace', 'passage'].includes(kind))
        void renderMilitaryContract(host.querySelector(`[data-contract-panel="${kind}"]`), kind, {
          stateId,
          notify: message => showStatus(message, 4000),
        }).catch(error => showStatus(error.message, 4000));
    };
    showMilitaryContract(ui.activeContractType);
    contractSelect.addEventListener('change', event => showMilitaryContract(event.target.value));
    const diplomacyPanels = [...host.querySelector('.state-menu').children].filter(node =>
      node.classList.contains('application-panel'),
    );
    if (diplomacyPanels.length === 3) diplomacyPanels[2].after(diplomacyPanels[0]);
    const tradeHost = host.querySelector('[data-trade-proposal]');
    const tradeRenderPromise = renderTradeProposal(tradeHost, {stateId});
    if (ui.pendingTradeReturn) {
      ui.pendingTradeReturn = false;
      tradeRenderPromise
        .then(() => {
          host.querySelector('[data-diplomacy-tab="summary"]')?.click();
          ui.activeContractType = 'trade';
          const selector = host.querySelector('[data-contract-type]');
          if (selector) {
            selector.value = 'trade';
            selector.dispatchEvent(new Event('change', {bubbles: true}));
          }
        })
        .catch(() => {});
    }
    host.querySelector('[data-contract-type]')?.addEventListener('change', event => {
      ui.activeContractType = event.target.value;
      host.querySelectorAll('[data-contract-panel]').forEach(panel => {
        panel.hidden = panel.dataset.contractPanel !== event.target.value;
      });
    });
    host.querySelectorAll('[data-diplomacy-tab]').forEach(button =>
      button.addEventListener('click', () => {
        host.querySelectorAll('[data-diplomacy-tab]').forEach(tab => {
          const active = tab === button;
          tab.classList.toggle('active', active);
          tab.setAttribute('aria-selected', String(active));
        });
        host.querySelectorAll('[data-diplomacy-view]').forEach(view => {
          view.hidden = view.dataset.diplomacyView !== button.dataset.diplomacyTab;
        });
      }),
    );
    const modal = host.querySelector('.diplomacy-dialog'),
      modalContent = host.querySelector('[data-diplomacy-modal-content]');
    const openCountry = country => {
      if (!country) return;
      host.querySelector('[data-diplomacy-modal-title]').textContent = country.name;
      const id = Number(country.id),
        relationship = relationFor(id);
      const playerStateIds = (states || []).map(stateRow => Number(stateRow.id));
      const contracts = (tradeData.agreements || [])
        .filter(row => [Number(row.from_state_id), Number(row.to_state_id)].includes(id))
        .map(row => {
          const incoming = Number(row.to_state_id) === id;
          const playerIsParty =
            playerStateIds.includes(Number(row.from_state_id)) || playerStateIds.includes(Number(row.to_state_id));
          const canAnswer =
            row.status === 'pending' && (ui.user.role === 'admin' || playerStateIds.includes(Number(row.to_state_id)));
          const canCancel = ['pending', 'accepted'].includes(row.status) && (ui.user.role === 'admin' || playerIsParty);
          const actions =
            `${
              canAnswer
                ? `<button type="button" data-modal-agreement="trade" data-modal-id="` +
                  `${Number(row.id)}` +
                  `" data-modal-action="accept">Принять</button><button type="button" class="danger-` +
                  `button" data-modal-agreement="trade" data-modal-id="` +
                  `${Number(row.id)}` +
                  `" data-modal-action="decline">Отклонить</button>`
                : ''
            }` +
            `${
              canCancel
                ? `<button type="button" class="danger-button" data-modal-agreement="trade" data-modal-` +
                  `id="` +
                  `${Number(row.id)}` +
                  `" data-modal-action="cancel">Отозвать / расторгнуть</button>`
                : ''
            }`;
          return (
            `<li>Торговый договор · ` +
            `${escape(
              {pending: 'ожидает ответа', accepted: 'действует', declined: 'отклонён', cancelled: 'завершён'}[
                row.status
              ] || row.status,
            )}` +
            ` ` +
            `${actions ? `<div class="inline-actions">` + `${actions}` + `</div>` : ''}` +
            `</li>`
          );
        });
      for (const row of [...(data.incoming || []), ...(data.outgoing || [])])
        if ([Number(row.from_state_id), Number(row.to_state_id)].includes(id)) {
          const incoming = Number(row.to_state_id) === id,
            actions =
              row.status === 'pending' && incoming
                ? `<button type="button" data-modal-agreement="marriage" data-modal-id="` +
                  `${Number(row.id)}` +
                  `" data-modal-action="accept">Принять</button><button type="button" class="danger-` +
                  `button" data-modal-agreement="marriage" data-modal-id="` +
                  `${Number(row.id)}` +
                  `" data-modal-action="reject">Отклонить</button>`
                : '';
          contracts.push(
            `<li>Династический брак · ` +
              `${escape(
                {pending: 'ожидает ответа', accepted: 'заключён', declined: 'отклонён', cancelled: 'отозван'}[
                  row.status
                ] || row.status,
              )}` +
              ` ` +
              `${actions ? `<div class="inline-actions">` + `${actions}` + `</div>` : ''}` +
              `</li>`,
          );
        }
      for (const row of militarySnapshot?.diplomacy || [])
        if ([Number(row.from_state_id), Number(row.to_state_id)].includes(id))
          contracts.push(
            `<li>` +
              `${escape(
                {passage: 'Право прохода', peace: 'Мирный договор', war: 'Военное действие'}[row.kind] || row.kind,
              )}` +
              ` · ` +
              `${escape(
                {
                  pending: 'Ожидает ответа',
                  awaiting_admin: 'На рассмотрении администратора',
                  accepted: 'Действует',
                  rejected: 'Отклонено',
                  ended: 'Расторгнуто',
                }[row.status] || statusLabel(row.status),
              )}` +
              `</li>`,
          );
      for (const row of proposalData.proposals || [])
        if ((row.participants || []).some(item => Number(item.state_id) === id))
          contracts.push(
            `<li>` +
              `${escape(row.title)}` +
              ` · ` +
              `${escape(
                {
                  pending: 'ожидает ответов',
                  active: 'действует',
                  rejected: 'отклонено',
                  cancelled: 'отозвано',
                  ended: 'завершено',
                }[row.status] || row.status,
              )}` +
              `</li>`,
          );
      modalContent.innerHTML =
        `<div class="diplomacy-country-summary"><span class="diplomacy-flag large" data-` +
        `state-flag="` +
        `${id}` +
        `" style="--state-color:` +
        `${escape(country.color || '#6b7464')}` +
        `"></span><div><strong>` +
        `${escape(country.name)}` +
        `</strong><span class="badge">` +
        `${escape(relationship)}` +
        `</span></div></div><section class="application-panel"><h4>Текущие договоры и ` +
        `отношения</h4>` +
        `${
          contracts.length
            ? `<ul>` + `${contracts.join('')}` + `</ul>`
            : `<p class="hint">Активных договоров не найдено.</p>`
        }` +
        `</section><section class="application-panel"><h4>Дипломатические действия</h4><div ` +
        `class="diplomacy-actions"><button type="button" data-contract-jump="trade">` +
        `Предложить торговый договор</button><button type="button" data-contract-` +
        `jump="passage">Предложить право прохода</button>` +
        `${
          !isAdminState
            ? '<button type="button" data-contract-jump="dynastic_marriage">Предложить династический брак</button>'
            : ''
        }` +
        `</div></section>`;
      const playerSection = document.createElement('section');
      playerSection.className = 'application-panel';
      playerSection.innerHTML = '<h4>Игроки</h4><p class="hint">Загружаю…</p>';
      modalContent.insertBefore(playerSection, modalContent.children[1]);
      void playerContactsApi('state', id)
        .then(players => {
          if (!playerSection.isConnected) return;
          playerSection.replaceChildren();
          const heading = document.createElement('h4');
          heading.textContent = 'Игроки';
          playerSection.append(heading);
          if (!players.length) {
            const empty = document.createElement('p');
            empty.className = 'hint';
            empty.textContent = 'Игрок не указан.';
            playerSection.append(empty);
            return;
          }
          for (const player of players) {
            const button = document.createElement('button');
            button.type = 'button';
            button.textContent = player.nickname;
            button.onclick = () => {
              playerSection.replaceChildren();
              const title = document.createElement('h4');
              title.textContent = player.nickname;
              playerSection.append(title);
              let hasContacts = false;
              for (const [name, url] of [
                ['Telegram', player.telegram_url],
                ['ВКонтакте', player.vk_url],
              ]) {
                if (!url) continue;
                const link = document.createElement('a');
                link.href = url;
                link.target = '_blank';
                link.rel = 'noopener noreferrer';
                link.textContent = name;
                const row = document.createElement('p');
                row.append(link);
                playerSection.append(row);
                hasContacts = true;
              }
              if (!hasContacts) {
                const empty = document.createElement('p');
                empty.className = 'hint';
                empty.textContent = 'Контакты не указаны.';
                playerSection.append(empty);
              }
            };
            playerSection.append(button);
          }
        })
        .catch(error => {
          if (playerSection.isConnected) playerSection.querySelector('p').textContent = error.message;
        });
      hydrateDiplomacyFlags(modalContent);
      modalContent.querySelectorAll('[data-modal-agreement]').forEach(action =>
        action.addEventListener('click', async () => {
          action.disabled = true;
          try {
            const prefix = ui.user.role === 'admin' ? 'admin' : 'my',
              kind = action.dataset.modalAgreement,
              route =
                kind === 'trade'
                  ? `${prefix}/trade-agreements/${Number(action.dataset.modalId)}/${action.dataset.modalAction}`
                  : `${prefix}/marriage-offers/${Number(action.dataset.modalId)}/${action.dataset.modalAction}`;
            await api(route, {method: 'POST', body: '{}'});
            showStatus('Статус договора обновлён', 3500);
            void renderDynasticDiplomacy(host, options);
          } catch (error) {
            action.disabled = false;
            showStatus(error.message, 5000);
          }
        }),
      );
      modalContent.querySelectorAll('[data-contract-jump]').forEach(action =>
        action.addEventListener('click', () => {
          const kind = action.dataset.contractJump;
          modal.close();
          host.querySelector('[data-diplomacy-tab="summary"]').click();
          ui.activeContractType = kind;
          const selector = host.querySelector('[data-contract-type]');
          if (selector) {
            selector.value = kind;
            selector.dispatchEvent(new Event('change', {bubbles: true}));
          }
          const target =
            kind === 'dynastic_marriage'
              ? host.querySelector('.dynastic-offer-form select[name="to_state"]')
              : kind === 'trade'
                ? host.querySelector('.trade-agreement-form select[name="to_state"]')
                : host.querySelector('[data-contract-panel="passage"] select[name="to_state_id"]');
          if (target) {
            target.value = String(id);
            target.dispatchEvent(new Event('change', {bubbles: true}));
          }
        }),
      );
      if (typeof modal.showModal === 'function') modal.showModal();
    };
    host
      .querySelectorAll('[data-diplomacy-state]')
      .forEach(button =>
        button.addEventListener('click', () =>
          openCountry(states.find(row => row.id === Number(button.dataset.diplomacyState))),
        ),
      );
    host.querySelector('[data-diplomacy-close]')?.addEventListener('click', () => modal.close());
    modal?.addEventListener('click', event => {
      if (event.target === modal) modal.close();
    });
    const multiForm = host.querySelector('.diplomacy-multilateral-form');
    if (multiForm?.elements.proposer_state_id?.tagName === 'SELECT') {
      const syncInitiator = () =>
        multiForm.querySelectorAll('[name="participant_state_ids"]').forEach(input => {
          input.disabled = Number(input.value) === Number(multiForm.elements.proposer_state_id.value);
          if (input.disabled) input.checked = false;
        });
      multiForm.elements.proposer_state_id.addEventListener('change', syncInitiator);
      syncInitiator();
    }
    multiForm?.addEventListener('submit', async event => {
      event.preventDefault();
      const form = event.currentTarget,
        button = form.querySelector('[type="submit"]'),
        participants = [...form.querySelectorAll('[name="participant_state_ids"]:checked')].map(input =>
          Number(input.value),
        );
      if (participants.length < 2) {
        showStatus('Выберите как минимум два других государства', 3500);
        return;
      }
      button.disabled = true;
      try {
        const payload = {
          title: form.elements.title.value,
          terms: form.elements.terms.value,
          participant_state_ids: participants,
        };
        if (form.elements.proposer_state_id) payload.proposer_state_id = Number(form.elements.proposer_state_id.value);
        await api('my/diplomatic-proposals', {method: 'POST', body: JSON.stringify(payload)});
        showStatus('Текстовое предложение отправлено участникам', 4000);
        void renderDynasticDiplomacy(host, options);
      } catch (error) {
        button.disabled = false;
        showStatus(error.message, 5000);
      }
    });
    host.querySelectorAll('[data-proposal-action]').forEach(button =>
      button.addEventListener('click', async () => {
        button.disabled = true;
        try {
          const result = await api(
            `my/diplomatic-proposals/${Number(button.dataset.proposalId)}/${button.dataset.proposalAction}`,
            {method: 'POST', body: JSON.stringify({state_id: Number(button.dataset.proposalState) || undefined})},
          );
          showStatus(
            result.status === 'active'
              ? 'Договор принят всеми участниками и действует как текстовая запись'
              : 'Ответ сохранён',
            4000,
          );
          void renderDynasticDiplomacy(host, options);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
    if (ui.pendingDiplomacyStateId) {
      const country = states.find(row => row.id === Number(ui.pendingDiplomacyStateId));
      ui.pendingDiplomacyStateId = null;
      if (country) openCountry(country);
    }
    const form = host.querySelector('.dynastic-offer-form');
    if (form) {
      const fromState = form.elements.from_state,
        toState = form.elements.to_state,
        fromCharacter = form.elements.from_character,
        toCharacter = form.elements.to_character,
        warning = form.querySelector('[data-marriage-warning]');
      const participants = data.participants || [];
      const fill = (select, items, placeholder) => {
        select.innerHTML =
          `<option value="">` +
          `${escape(placeholder)}` +
          `</option>` +
          `${items
            .map(
              item =>
                `<option value="` + `${Number(item.id)}` + `">` + `${escape(participantLabel(item))}` + `</option>`,
            )
            .join('')}`;
      };
      const refresh = () => {
        const previousTarget = toState.value,
          previousSource = fromCharacter.value,
          previousTargetCharacter = toCharacter.value,
          sourceState = Number(fromState.value);
        const targets = data.targets.filter(state => Number(state.id) !== sourceState);
        toState.innerHTML = targets
          .map(
            state =>
              `<option value="` +
              `${Number(state.id)}` +
              `">` +
              `${escape(state.name)}` +
              ` · ` +
              `${escape(state.authority || 'Форма власти не задана')}` +
              `</option>`,
          )
          .join('');
        if (targets.some(state => Number(state.id) === Number(previousTarget))) toState.value = previousTarget;
        const sourcePeople = participants.filter(person => Number(person.state_id) === sourceState);
        fill(fromCharacter, sourcePeople, 'Выберите персонажа');
        const selectedSource =
          sourcePeople.find(person => Number(person.id) === Number(previousSource)) || sourcePeople[0];
        if (selectedSource) fromCharacter.value = String(selectedSource.id);
        const targetPeople = participants.filter(
          person =>
            Number(person.state_id) === Number(toState.value) &&
            (!selectedSource || person.gender !== selectedSource.gender),
        );
        fill(
          toCharacter,
          targetPeople,
          targetPeople.length ? 'Выберите персонажа' : 'Нет доступных персонажей противоположного пола',
        );
        const selectedTarget =
          targetPeople.find(person => Number(person.id) === Number(previousTargetCharacter)) || targetPeople[0];
        if (selectedTarget) toCharacter.value = String(selectedTarget.id);
        const source = sourcePeople.find(person => Number(person.id) === Number(fromCharacter.value)),
          target = targetPeople.find(person => Number(person.id) === Number(toCharacter.value));
        if (!source || !target) {
          warning.textContent = 'Для выбранного сочетания нет доступной пары совершеннолетних персонажей без супруга.';
          return;
        }
        const lawful =
          data.states.find(state => Number(state.id) === sourceState)?.authority === 'Династия' &&
          targets.find(state => Number(state.id) === Number(toState.value))?.authority === 'Династия';
        const childRace = compatibleChildRace(source.race, target.race),
          male = source.gender === 'Мужской' ? source : target,
          female = source.gender === 'Женский' ? source : target;
        const canConceive = Boolean(childRace) && Number(male.age) < 60 && Number(female.age) < 45;
        warning.textContent =
          `Законность детей: ` +
          `${
            lawful
              ? 'дети будут законными наследниками в государстве матери-Династии; ребёнок вносится в её семейный реестр'
              : 'брак не даёт детям законного права на наследование'
          }` +
          `. Зачатие: ` +
          `${
            canConceive
              ? `возможно; раса ребёнка — ` + `${childRace}`
              : `невозможно` + `${childRace ? ' из-за возраста персонажа' : ' из-за несовместимости рас'}`
          }` +
          `. При принятии оба государства получат по 10 ОП.`;
      };
      const compatibleChildRace = (a, b) => {
        if (a === b && ['Люди', 'Эльфы', 'Дварфы', 'Зверолюди'].includes(a)) return a;
        if (['Люди', 'Эльфы', 'Полуэльфы'].includes(a) && ['Люди', 'Эльфы', 'Полуэльфы'].includes(b))
          return a === 'Люди' && b === 'Люди' ? 'Люди' : 'Полуэльфы';
        return null;
      };
      fromState.addEventListener('change', refresh);
      toState.addEventListener('change', refresh);
      fromCharacter.addEventListener('change', refresh);
      refresh();
      form.addEventListener('submit', async event => {
        event.preventDefault();
        const button = form.querySelector('[type="submit"]');
        if (!fromCharacter.value || !toCharacter.value) {
          showStatus('Выберите допустимую пару персонажей', 3500);
          return;
        }
        button.disabled = true;
        try {
          await api('my/marriage-offers', {
            method: 'POST',
            body: JSON.stringify({
              from_state_id: Number(fromState.value),
              to_state_id: Number(toState.value),
              from_character_id: Number(fromCharacter.value),
              to_character_id: Number(toCharacter.value),
            }),
          });
          showStatus('Предложение отправлено', 3500);
          renderDynasticDiplomacy(host, options);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      });
    }
    host.querySelectorAll('[data-marriage-decision]').forEach(button =>
      button.addEventListener('click', async () => {
        button.disabled = true;
        try {
          const prefix = ui.user.role === 'admin' ? 'admin' : 'my';
          await api(
            `${prefix}/marriage-offers/${Number(button.dataset.proposalId)}/${button.dataset.marriageDecision}`,
            {method: 'POST', body: '{}'},
          );
          showStatus(
            button.dataset.marriageDecision === 'accept'
              ? 'Брак заключён; обе стороны получили по 10 ОП'
              : 'Предложение отклонено',
            4000,
          );
          renderDynasticDiplomacy(host, options);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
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
          renderDynasticDiplomacy(host, options);
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      }),
    );
  } catch (error) {
    if (host.isConnected) {
      host.innerHTML =
        `<div class="state-menu stack"><h3>Дипломатия</h3><section class="application-panel">` +
        `<h4>Предложить договор</h4><label class="field"><span>Тип договора</span><select ` +
        `data-contract-type><option value="dynastic_marriage">Династический брак</option>` +
        `<option value="trade">Торговый договор</option></select></label><div data-contract-` +
        `panel="dynastic_marriage"><p class="form-message">Предложения брака не загрузились: ` +
        `${escape(error.message)}` +
        `</p></div><div data-contract-panel="trade" hidden><div data-trade-proposal></div></` +
        `div></section></div>`;
      void renderTradeProposal(host.querySelector('[data-trade-proposal]'));
      host.querySelector('[data-contract-type]')?.addEventListener('change', event => {
        ui.activeContractType = event.target.value;
        host.querySelectorAll('[data-contract-panel]').forEach(panel => {
          panel.hidden = panel.dataset.contractPanel !== event.target.value;
        });
      });
    }
  }
}

window.addEventListener('ui:open-diplomacy-state', event => {
  const stateId = Number(event.detail?.stateId);
  if (!stateId) return;
  ui.pendingDiplomacyStateId = stateId;
  if (ui.user?.role === 'admin') {
    ui.lastAdminStateId = stateId;
    ui.pendingStateNavigation = {stateId, tab: 'Дипломатия'};
    uiActions.renderMenu('Государства');
  } else uiActions.renderMenu('Дипломатия');
});
