// Админские константы экономики, налоговая разметка и конструктор коэффициентов.
import {militiaApi} from './supabase-api.js?v=population-losses-modular-20261220';
import {api, emit, escape, group, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export function economyConfigMarkup() {
  const config = ui.economyDraft || {};
  const numberField = (path, label, value, step = '0.01', max = '1000000') =>
    `<label class="field economy-number"><span>` +
    `${escape(label)}` +
    `</span><input type="number" data-economy-path="` +
    `${escape(path)}` +
    `" value="` +
    `${Number(value ?? 0)}` +
    `" min="0" max="` +
    `${max}` +
    `" step="` +
    `${step}` +
    `"></label>`;
  const table = (title, rows) =>
    group(title, `<h4>${escape(title)}</h4><div class="economy-config-grid">${rows.join('')}</div>`);
  const resources = (config.resources || []).map(
    (r, i) =>
      `<div class="economy-config-row"><strong>` +
      `${escape(r.name)}` +
      `</strong>` +
      `${numberField(`resources.` + `${i}` + `.value`, 'Ценность, G', r.value)}` +
      `${numberField(`resources.` + `${i}` + `.consumption`, 'Потребление на жителя', r.consumption, '0.0001')}` +
      `</div>`,
  );
  const types = Object.entries(config.provinceModifiers || {}).flatMap(([name, row]) =>
    [
      ['production', 'Множитель производства'],
      ['trade', 'Множитель влияния'],
      ['tradeBase', 'База торговли'],
    ].map(([key, label]) => numberField(`provinceModifiers.${name}.${key}`, `${name} · ${label}`, row[key])),
  );
  const trade = Object.entries(config.tradeStatusModifiers || {}).map(([name, value]) =>
    numberField(`tradeStatusModifiers.${name}`, `${name} · множитель`, value),
  );
  const growth = Object.entries(config.raceGrowthModifiers || {}).map(([name, value]) =>
    numberField(`raceGrowthModifiers.${name}`, `${name} · рост населения`, value),
  );
  const recruitGrowth = Object.entries(config.recruitGrowthModifiers || {}).map(([name, value]) =>
    numberField(`recruitGrowthModifiers.${name}`, `${name} · прирост рекрутов`, value),
  );
  const recruitLimit = Object.entries(config.recruitLimitModifiers || {}).map(([name, value]) =>
    numberField(`recruitLimitModifiers.${name}`, `${name} · лимит рекрутов`, value),
  );
  const estateRecruit = Object.entries(config.estateRecruitModifiers || {}).map(([name, value]) =>
    numberField(`estateRecruitModifiers.${name}`, `${name} · множитель лимита рекрутов`, value),
  );
  const valueWeights = Object.entries(config.provinceValueWeights || {}).map(([name, value]) =>
    numberField(
      `provinceValueWeights.${name}`,
      `${
        {gold: 'Золото', trade: 'Торговля', production: 'Производство', recruits: 'Рекруты', population: 'Население'}[
          name
        ] || name
      }` + ` · вес`,
      value,
      '0.0001',
    ),
  );
  const estateTaxGreed = Object.entries(config.estateTaxGreed || {}).map(([key, value]) => {
    const [status, estate] = key.split('|');
    return numberField(`estateTaxGreed.${key}`, `${status} · ${estate} · доля сословия`, value, 0.01, '1');
  });
  const effectField = (key, label, max = '100') =>
    numberField(`stateEffects.${key}`, label, config.stateEffects?.[key], '.001', max);
  const stateEffects =
    table('Население', [
      effectField('urbanizationThreshold', 'Порог урбанизации (доля)', '1'),
      effectField('urbanizationPenaltySlope', 'Штраф прироста на долю урбанизации'),
      effectField('urbanizationPenaltyCap', 'Предел штрафа урбанизации (доля)', '1'),
    ]) +
    table('Управление', [
      effectField('corruptionRecoveryCapPP', 'Предел снижения коррупции за ход, п.п.'),
      effectField('corruptionGrowthCapPP', 'Предел роста коррупции за ход, п.п.'),
      effectField('corruptionLoyaltyDivisor', 'Делитель бонуса лояльности'),
      effectField('corruptionLoyaltyCap', 'Потолок бонуса лояльности (доля)', '1'),
    ]) +
    table('Налоги', [
      effectField('corruptionTaxPenalty', 'Штраф сбора на долю коррупции', '1'),
      effectField('crimeTaxPenalty', 'Штраф сбора на долю преступности', '1'),
    ]) +
    table('Преступность', [
      effectField('crimePopulationPenalty', 'Штраф прироста населения на долю преступности', '1'),
      effectField('crimeRecruitBonus', 'Бонус прироста рекрутов на долю преступности'),
    ]);
  return (
    `<form id="economy-config-form" class="stack"><p class="hint">Изменения сохраняются ` +
    `в Supabase и используются всеми клиентами при расчётах. Коэффициент оккупации ` +
    `закреплён на уровне 50%. Влияние участвует в распределении дефицитных ресурсов по ` +
    `правилам документа «Торговля». Выпуск ячейки = T × численность × доля ячейки × ` +
    `множители; потребление = численность × доля ресурса, сумма долей равна 1 на жителя.` +
    `</p>` +
    `${table('Модификаторы типов провинций', types)}` +
    `${table('Распределение налогов по сословиям', estateTaxGreed)}` +
    `${table('Торговые статусы', trade)}` +
    `${table('Производство', [
      numberField('productionBase', 'Базовый выпуск на жителя (T)', config.productionBase, 0.01, '1000'),
    ])}` +
    `${table('Ресурсы', resources)}` +
    `${stateEffects}` +
    `${table('Расовые множители прироста населения', growth)}` +
    `${table('Прирост рекрутов по типу провинции', recruitGrowth)}` +
    `${table('Лимит рекрутов по типу провинции', recruitLimit)}` +
    `${table('Лимит рекрутов по сословиям', estateRecruit)}` +
    `${table('Веса ценности провинции', valueWeights)}` +
    `${table('Влияние налогов на лояльность', [
      numberField(
        'taxLoyaltySensitivity',
        'Потеря лояльности на 100% превышения налога',
        config.taxLoyaltySensitivity,
        0.05,
        '5',
      ),
    ])}` +
    `<p class="hint">Базовые ставки сословий: Знать 10 G, Духовенство 1 G, Горожане 3 G, ` +
    `Крестьяне 1 G на жителя. Повышение ставки снижает расчётную лояльность ` +
    `соответствующего сословия.</p><button class="primary" type="submit">Сохранить ` +
    `коэффициенты</button></form>`
  );
}

export function renderEconomyConstants(host) {
  if (ui.user?.role !== 'admin') {
    host.innerHTML = '<h3>Константы</h3><p class="hint">Раздел доступен только администратору.</p>';
    return;
  }
  host.innerHTML =
    `<h3>Константы</h3><section class="application-panel"><h4>Ополчение</h4><form ` +
    `class="inline-actions" data-militia-coefficient><label class="field"><span>Общий ` +
    `коэффициент мобилизации</span><input name="coefficient" type="number" min="0" ` +
    `max="10" step="0.001" required value="` +
    `${ui.militiaCoefficient ?? ''}` +
    `" ` +
    `${ui.militiaCoefficient == null ? 'disabled' : ''}` +
    `></label><button type="submit" ` +
    `${ui.militiaCoefficient == null ? 'disabled' : ''}` +
    `>Сохранить</button></form><p class="hint" data-militia-coefficient-message aria-` +
    `live="polite">` +
    `${ui.militiaCoefficient == null ? 'Загружаю коэффициент…' : 'Базовое значение — 1.'}` +
    `</p></section>` +
    `${ui.economyDraft ? economyConfigMarkup() : '<p class="hint">Загружаю константы экономики…</p>'}`;
  const militiaForm = host.querySelector('[data-militia-coefficient]');
  militiaForm.onsubmit = async event => {
    event.preventDefault();
    const button = militiaForm.querySelector('button'),
      message = host.querySelector('[data-militia-coefficient-message]');
    button.disabled = true;
    try {
      const result = await militiaApi('set_coefficient', null, {
        coefficient: Number(militiaForm.elements.coefficient.value),
      });
      ui.militiaCoefficient = Number(result.coefficient);
      message.textContent = 'Коэффициент сохранён. Прогноз ополчения пересчитается при открытии подраздела.';
    } catch (error) {
      message.textContent = error.message;
    } finally {
      button.disabled = false;
    }
  };
  if (ui.militiaCoefficient == null && !ui.militiaCoefficientLoading) {
    ui.militiaCoefficientLoading = true;
    militiaApi('settings')
      .then(result => {
        ui.militiaCoefficient = Number(result.coefficient);
        if (host.isConnected && ui.activeMenuSection === 'Константы') renderEconomyConstants(host);
      })
      .catch(error => {
        if (host.isConnected) host.querySelector('[data-militia-coefficient-message]').textContent = error.message;
      })
      .finally(() => (ui.militiaCoefficientLoading = false));
  }
  host.querySelectorAll('[data-economy-path]').forEach(
    input =>
      (input.oninput = () => {
        ui.economyDirty = true;
      }),
  );
  const form = host.querySelector('#economy-config-form');
  if (form)
    form.onsubmit = async event => {
      event.preventDefault();
      const config = JSON.parse(JSON.stringify(ui.economyDraft || {}));
      for (const input of form.querySelectorAll('[data-economy-path]')) {
        const parts = input.dataset.economyPath.split('.');
        let target = config;
        for (const part of parts.slice(0, -1)) target = target[Array.isArray(target) ? Number(part) : part];
        target[Array.isArray(target) ? Number(parts.at(-1)) : parts.at(-1)] = Number(input.value);
      }
      const button = form.querySelector('[type="submit"]');
      button.disabled = true;
      try {
        const result = await api('admin/economy/config', {method: 'PATCH', body: JSON.stringify({config})});
        ui.economyDraft = result.config;
        ui.economyDirty = false;
        emit('map:refresh');
        showStatus('Константы сохранены', 3000);
      } catch (error) {
        showStatus(error.message, 5000);
      } finally {
        if (button.isConnected) button.disabled = false;
      }
    };
  if (!ui.economyDraft && !ui.economyLoading) {
    ui.economyLoading = true;
    api('admin/economy/config')
      .then(config => {
        ui.economyDraft = config;
        ui.economyDirty = false;
        if (host.isConnected && ui.activeMenuSection === 'Константы') renderEconomyConstants(host);
      })
      .catch(error => {
        if (host.isConnected) host.innerHTML = `<h3>Константы</h3><p class="form-message">${escape(error.message)}</p>`;
      })
      .finally(() => (ui.economyLoading = false));
  }
}

export async function loadTaxEditor(host, stateId, isAdmin) {
  const saveButton = host.querySelector('[data-tax-save-all]');
  if (!saveButton || !stateId) return;
  const inputs = [...host.querySelectorAll('[data-tax-estate]')];
  const statusInputs = [...host.querySelectorAll('[data-group-status]')];
  saveButton.disabled = true;
  try {
    const [data, politicsRows] = await Promise.all([
      api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/estate-tax-rates`),
      api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/politics`),
    ]);
    if (!saveButton.isConnected) return;
    const rateCost = Number(data.rate_change_cost) || 0;
    const statusCost = Number(data.status_change_cost) || 0;
    for (const input of inputs) {
      const group = data.groups.find(row => row.estate === input.dataset.taxEstate);
      if (!group) continue;
      input.value = Number(group.rate);
      input.disabled = !isAdmin && group.changed_this_turn;
      input.title = group.changed_this_turn
        ? 'Эту ставку уже меняли в текущем ходу'
        : isAdmin
          ? 'Изменение бесплатно'
          : `Стоимость изменения — ${rateCost} ОП`;
      input.dataset.originalValue = String(Number(group.rate));
    }
    for (const input of statusInputs) {
      const type = input.dataset.groupType === 'race' ? 'race' : 'religion',
        row = politicsRows.find(
          item => item.group_type === type && Number(item.group_key) === Number(input.dataset.groupId),
        );
      if (!row) continue;
      input.value = row.status;
      input.dataset.originalValue = row.status;
      const fixed = row.status === 'Официальная';
      input.disabled = fixed || (!isAdmin && row.changed_this_turn);
      input.title = fixed
        ? 'Официальный статус закреплён регистрацией'
        : row.changed_this_turn
          ? 'Эту группу уже меняли в текущем ходу'
          : isAdmin
            ? 'Изменение бесплатно'
            : `Стоимость смены статуса — ${statusCost} ОП`;
    }
    saveButton.disabled = false;
    const costLabel = host.querySelector('[data-tax-cost]');
    const pendingCost = () => {
      const rates = inputs.filter(
        input => !input.disabled && Number(input.value) !== Number(input.dataset.originalValue),
      ).length;
      const statuses = statusInputs.filter(
        input => !input.disabled && input.value !== input.dataset.originalValue,
      ).length;
      return {rates, statuses, total: isAdmin ? 0 : rates * rateCost + statuses * statusCost};
    };
    const updateCost = () => {
      if (!costLabel) return;
      const {rates, statuses, total} = pendingCost();
      costLabel.textContent = isAdmin
        ? 'Изменения администратора бесплатны.'
        : total > 0
          ? `К оплате: ${total} ОП (ставки: ${rates}×${rateCost}, ` +
            `статусы: ${statuses}×${statusCost}).`
          : `Стоимость: ${rateCost} ОП за изменённую ставку, ` +
            `${statusCost} ОП за изменённый статус.`;
    };
    inputs.forEach(input => input.addEventListener('input', updateCost));
    statusInputs.forEach(input => input.addEventListener('change', updateCost));
    updateCost();
    saveButton.onclick = async () => {
      const changed = inputs.filter(
        input => !input.disabled && Number(input.value) !== Number(input.dataset.originalValue),
      );
      const statusChanges = statusInputs.filter(
        input => !input.disabled && input.value !== input.dataset.originalValue,
      );
      if (!changed.length && !statusChanges.length) {
        showStatus('Изменений нет', 3000);
        return;
      }
      const requiredPrestige = changed.length * rateCost + statusChanges.length * statusCost;
      if (!isAdmin && Number(data.prestige) < requiredPrestige) {
        showStatus(
          `Для этих изменений нужно ` +
            `${requiredPrestige}` +
            ` ОП (ставки: ` +
            `${changed.length}` +
            `×${rateCost}, статусы: ` +
            `${statusChanges.length}` +
            `×${statusCost}); в вашем государстве ` +
            `${Number(data.prestige)}` +
            ` ОП.`,
          6000,
        );
        return;
      }
      for (const input of changed) {
        const value = Number(input.value);
        if (!Number.isFinite(value) || value < 0 || value > 10000) {
          showStatus('Ставка должна быть от 0 до 10 000 G', 4000);
          input.focus();
          return;
        }
      }
      saveButton.disabled = true;
      try {
        for (const input of changed)
          await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/estate-tax-rates`, {
            method: 'POST',
            body: JSON.stringify({estate: input.dataset.taxEstate, rate: Number(input.value)}),
          });
        for (const input of statusChanges)
          await api(`${isAdmin ? 'admin' : 'my'}/states/${stateId}/politics`, {
            method: 'PATCH',
            body: JSON.stringify({
              group_type: input.dataset.groupType,
              group_id: Number(input.dataset.groupId),
              status: input.value,
            }),
          });
        window.dispatchEvent(new Event('state:resources-changed'));
        showStatus(
          isAdmin
            ? 'Изменения сохранены'
            : `Изменения сохранены; списано ` +
                `${requiredPrestige}` +
                ` ОП (ставки: ` +
                `${changed.length}` +
                `×${rateCost}, статусы: ` +
                `${statusChanges.length}` +
                `×${statusCost}).`,
          5000,
        );
        await loadTaxEditor(host, stateId, isAdmin);
      } catch (error) {
        saveButton.disabled = false;
        const message = host.querySelector('[data-tax-save-message]');
        if (message) message.textContent = error.message;
        showStatus(error.message, 5000);
      }
    };
  } catch (error) {
    saveButton.disabled = true;
    const message = host.querySelector('[data-tax-save-message]');
    if (message) message.textContent = error.message;
  }
}
