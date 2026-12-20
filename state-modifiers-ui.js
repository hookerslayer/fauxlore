// Вкладка «Модификаторы» государства: постоянные эффекты и их источники.
import {filterRows, makeSortable} from './table-tools.js?v=conquest-20261110f';
import {
  escape,
  showProjectionPanelError,
  stateProvinceProjectionApi,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';

export async function renderStateModifierTab(host, state, provinces, isAdmin) {
  const target = host.querySelector('[data-state-modifiers]');
  if (!target) return;
  try {
    const stateId = Number(state.id);
    const projection = await stateProvinceProjectionApi(stateId, 'politics');
    if (!target.isConnected) return;
    const {politics, indicators, derived, system_effects: system} = projection;
    const number = value => Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: 2});
    const signedPP = value => `${value > 0 ? '+' : value < 0 ? '−' : ''}${number(Math.abs(value) * 100)} п.п.`;
    const mult = value => `×${number(value)}`;
    const statusNames = {Ключевое: 'Ключевое', Значимое: 'Значимое', Бесправное: 'Бесправное'};
    const estateNames = ['Знать', 'Духовенство', 'Горожане', 'Крестьяне'];
    const estateRows = estateNames
      .map(name => {
        const row = politics.find(item => item.group_type === 'estate' && item.group_key === name);
        const b = derived.estateModifierBreakdown[name];
        return (
          `<tr><td>` +
          `${escape(name)}` +
          `</td><td>` +
          `${escape(statusNames[b.status] || b.status)}` +
          `</td><td>×` +
          `${number(b.statusWeightFactor)}` +
          `</td><td>` +
          `${number(b.baseLoyalty * 100)}` +
          `%</td><td>` +
          `${signedPP(b.influence)}` +
          `</td><td>` +
          `${signedPP(-b.ambition)}` +
          `</td><td>` +
          `${signedPP(-b.taxAdjustment)}` +
          `</td><td>` +
          `${signedPP(b.corruptionBonus)}` +
          `</td><td>` +
          `${signedPP(b.principleLoyalty)}` +
          `</td><td><strong>` +
          `${number(b.effectiveLoyalty * 100)}` +
          `%</strong></td><td>` +
          `${derived.estateStability[name] == null ? '—' : signedPP(derived.estateStability[name])}` +
          `</td></tr>`
        );
      })
      .join('');
    const groupRows = [];
    for (const [kind, layer, breakdowns] of [
      ['Раса', 'races', derived.raceModifierBreakdown],
      ['Религия', 'religions', derived.religionModifierBreakdown],
    ]) {
      for (const [id, b] of Object.entries(breakdowns)) {
        const name =
          ui.categories.find(item => item.layer === layer && String(item.id) === String(id))?.name || String(id);
        const statusEffects = b.statusEffects;
        const loyaltyModifier = b.loyaltyModifier;
        const stability = kind === 'Раса' ? derived.raceStability[id] : derived.religionStability[id];
        groupRows.push(
          `<tr><td>` +
            `${kind}` +
            `</td><td>` +
            `${escape(name)}` +
            `</td><td>` +
            `${escape(b.status)}` +
            `</td><td>` +
            `${Number(b.population || 0).toLocaleString('ru-RU')}` +
            `</td><td>` +
            `${number(b.baseLoyalty * 100)}` +
            `%</td><td>` +
            `${signedPP(loyaltyModifier)}` +
            `</td><td>` +
            `${signedPP(b.permanentLoyalty)}` +
            `</td><td><strong>` +
            `${number(b.effectiveLoyalty * 100)}` +
            `%</strong></td><td>` +
            `${mult(statusEffects.population)}` +
            `</td><td>` +
            `${mult(statusEffects.tax)}` +
            `</td><td>` +
            `${mult(statusEffects.production)}` +
            `</td><td>` +
            `${mult(statusEffects.recruit)}` +
            `</td><td>` +
            `${signedPP(stability || 0)}` +
            `</td></tr>`,
        );
      }
    }
    const crime = Number(indicators.crime ?? 0),
      corruption = Number(indicators.corruption ?? 0);
    const permanentModifiers = Array.isArray(indicators.permanent_modifiers) ? indicators.permanent_modifiers : [];
    const modifierSources = [...new Set(permanentModifiers.map(item => item.source))].sort((a, b) =>
      String(a).localeCompare(String(b), 'ru'),
    );
    const modifierScopes = [...new Set(permanentModifiers.map(item => item.scope))].sort((a, b) =>
      String(a).localeCompare(String(b), 'ru'),
    );
    const modifierStatuses = [...new Set(permanentModifiers.map(item => item.status))].sort((a, b) =>
      String(a).localeCompare(String(b), 'ru'),
    );
    const optionList = (values, label) =>
      `<option value="">${label}</option>` +
      values.map(value => `<option value="${escape(value)}">${escape(value)}</option>`).join('');
    const modifiersFilter =
      `<div class="table-filters"><select data-modifier-source aria-label="Источник">` +
      `${optionList(modifierSources, 'Все источники')}` +
      `</select><select data-modifier-scope aria-label="Область">` +
      `${optionList(modifierScopes, 'Все области')}` +
      `</select><select data-modifier-status aria-label="Статус">` +
      `${optionList(modifierStatuses, 'Все статусы')}` +
      `</select></div>`;
    const permanentRows = permanentModifiers
      .map(item => {
        const amount = ['%', 'п.п.'].includes(item.unit) ? Number(item.value) * 100 : Number(item.value);
        const formatted = number(Math.abs(amount));
        const isCap = item.condition === 'Максимум';
        const valueText =
          item.unit === 'статус'
            ? 'Ограничение'
            : isCap
              ? `не более ${formatted} ${item.unit}`
              : `${amount > 0 ? '+' : amount < 0 ? '−' : ''}${formatted} ${item.unit}`;
        const effectHtml =
          `${escape(item.effect)}` +
          `${isCap ? ' <span class="modifier-cap" title="Потолок прироста, а не бонус">потолок</span>' : ''}`;
        return (
          `<tr data-source="` +
          `${escape(item.source)}` +
          `" data-scope="` +
          `${escape(item.scope)}` +
          `" data-status="` +
          `${escape(item.status)}` +
          `"><td>` +
          `${effectHtml}` +
          `</td><td>` +
          `${escape(valueText)}` +
          `</td><td>` +
          `${escape(item.scope)}` +
          `</td><td>` +
          `${escape(item.source)}` +
          `</td><td>` +
          `${escape(item.condition || '—')}` +
          `</td><td>` +
          `${escape(item.duration)}` +
          `</td><td>` +
          `${escape(item.status)}` +
          `</td></tr>`
        );
      })
      .join('');
    const crimeTax = system.crimeTaxPenalty,
      crimePopulation = system.crimePopulationPenalty,
      crimeRecruit = system.crimeRecruitBonus,
      corruptionTax = system.corruptionTaxPenalty;
    const urbanGrowth = system.urbanGrowthMultiplier;
    const systemRows = [
      `<tr><td>Преступность · ` +
        `${number(crime * 100)}` +
        `%</td><td>Производство ресурсов</td><td>Государство</td><td>` +
        `${mult(system.productionMultiplier)}` +
        `</td><td>Постоянное значение; штраф участвует в каждом расчёте провинции</td></tr>`,
      `<tr><td>Преступность · ` +
        `${number(crime * 100)}` +
        `%</td><td>Налоговые поступления</td><td>Государство</td><td>` +
        `${mult(system.crimeTaxMultiplier)}` +
        `</td><td>Ставка влияния: ` +
        `${number(crimeTax * 100)}` +
        `% от уровня преступности</td></tr>`,
      `<tr><td>Преступность · ` +
        `${number(crime * 100)}` +
        `%</td><td>Прирост населения</td><td>Государство</td><td>` +
        `${mult(system.crimePopulationMultiplier)}` +
        `</td><td>Ставка влияния: ` +
        `${number(crimePopulation * 100)}` +
        `% от уровня преступности</td></tr>`,
      `<tr><td>Преступность · ` +
        `${number(crime * 100)}` +
        `%</td><td>Прирост рекрутов</td><td>Государство</td><td>` +
        `${mult(system.crimeRecruitMultiplier)}` +
        `</td><td>Бонус от преступности по действующей формуле</td></tr>`,
      `<tr><td>Коррупция · ` +
        `${number(corruption * 100)}` +
        `%</td><td>Налоговые поступления</td><td>Государство</td><td>` +
        `${mult(system.corruptionTaxMultiplier)}` +
        `</td><td>Ставка влияния: ` +
        `${number(corruptionTax * 100)}` +
        `% от уровня коррупции</td></tr>`,
      `<tr><td>Коррупция · ` +
        `${number(corruption * 100)}` +
        `%</td><td>Лояльность Знати и Духовенства</td><td>Два сословия</td><td>` +
        `${signedPP(system.corruptionLoyaltyBonus)}` +
        `</td><td>Добавляется к эффективной лояльности, не к сохранённой</td></tr>`,
      `<tr><td>Урбанизация</td><td>Прирост населения</td><td>Государство</td><td>` +
        `${mult(urbanGrowth)}` +
        `</td><td>Множитель от текущего уровня урбанизации</td></tr>`,
    ].join('');
    const peasant = derived.estateModifierBreakdown['Крестьяне'];
    const peasantRaw = system.peasantRawLoyalty;
    const peasantExplanation = peasant
      ? `Сохранённая лояльность Крестьян ` +
        `${number(peasant.baseLoyalty * 100)}` +
        `% + влияние ` +
        `${number(peasant.influence * 100)}` +
        ` п.п. (учитывает коэффициент статуса ×` +
        `${number(peasant.statusWeightFactor)}` +
        ` и ограничение для бесправных сословий) − ` +
        `${number(peasant.ambition * 100)}` +
        ` п.п. амбиций − ` +
        `${number(peasant.taxAdjustment * 100)}` +
        ` п.п. налоговой поправки + ` +
        `${number(peasant.corruptionBonus * 100)}` +
        ` п.п. от коррупции + ` +
        `${number(peasant.principleLoyalty * 100)}` +
        ` п.п. постоянных эффектов = ` +
        `${number(peasantRaw * 100)}` +
        `%; после ограничения 0–100% сейчас ` +
        `${number(peasant.effectiveLoyalty * 100)}` +
        `%.`
      : '';
    target.innerHTML =
      `<p class="hint">Перечислены постоянные модификаторы, условия их действия и ` +
      `рассчитанные социальные эффекты. Строки с пометкой «потолок» ограничивают прирост, ` +
      `а не дают бонус. Статус меняет вес сословия: Ключевое ×3, Значимое ×1,5, Бесправное ` +
      `×0,25. Общая доля бесправных сословий ограничена 10%, если есть сословия с правами ` +
      `и ненулевым весом.</p><section class="application-panel"><h4>Постоянные модификаторы` +
      `</h4>` +
      `${modifiersFilter}` +
      `<div class="table-scroll"><table class="state-data-table modifier-table"><thead><tr>` +
      `<th>Показатель</th><th>Значение</th><th>Область</th><th>Источник</th><th>Условие</` +
      `th><th>Срок</th><th>Статус</th></tr></thead><tbody>` +
      `${permanentRows || '<tr><td colspan="7" class="hint">Нет действующих модификаторов.</td></tr>'}` +
      `</tbody></table></div></section><section class="application-panel"><h4>Лояльность ` +
      `сословий</h4><div class="table-scroll"><table class="state-data-table modifier-` +
      `table"><thead><tr><th>Сословие</th><th>Статус</th><th>Коэффициент влияния</th><th>` +
      `Сохранённая</th><th>Влияние</th><th>Амбиции статуса</th><th>Налоговая поправка</th>` +
      `<th>Коррупция</th><th>Постоянные эффекты</th><th>Итоговая</th><th>Вклад в ` +
      `стабильность</th></tr></thead><tbody>` +
      `${estateRows}` +
      `</tbody></table></div><p class="hint">` +
      `${peasantExplanation}` +
      `</p><p class="hint">Лояльность = сохранённая + влияние − амбиции статуса − ` +
      `налоговая поправка + бонус коррупции + постоянные эффекты; итог ограничивается ` +
      `диапазоном 0–100%. Статус уменьшает политический вес сословия и тем самым снижает ` +
      `его прибавку к эффективной лояльности.</p></section><section class="application-` +
      `panel"><h4>Эффекты статусов рас и религий</h4><div class="table-scroll"><table ` +
      `class="state-data-table modifier-table"><thead><tr><th>Тип</th><th>Группа</th><th>` +
      `Статус</th><th>Население</th><th>Сохранённая лояльность</th><th>Поправка к ` +
      `лояльности</th><th>Постоянные эффекты</th><th>Итоговая лояльность</th><th>Прирост ` +
      `населения</th><th>Налоги</th><th>Производство</th><th>Рекруты</th><th>Стабилизация</` +
      `th></tr></thead><tbody>` +
      `${groupRows.join('') || '<tr><td colspan="13" class="hint">Нет присутствующих рас и религий.</td></tr>'}` +
      `</tbody></table></div></section><section class="application-panel"><h4>` +
      `Общегосударственные расчётные эффекты</h4><div class="table-scroll"><table ` +
      `class="state-data-table modifier-table"><thead><tr><th>Источник</th><th>Показатель</` +
      `th><th>Область</th><th>Текущий эффект</th><th>Правило</th></tr></thead><tbody>` +
      `${systemRows}` +
      `</tbody></table></div></section>`;
    const modifierTable = target.querySelector('table.modifier-table');
    if (modifierTable) {
      makeSortable(modifierTable);
      const source = target.querySelector('[data-modifier-source]'),
        scope = target.querySelector('[data-modifier-scope]'),
        status = target.querySelector('[data-modifier-status]');
      const apply = () =>
        filterRows(
          modifierTable,
          row =>
            (!source?.value || row.dataset.source === source.value) &&
            (!scope?.value || row.dataset.scope === scope.value) &&
            (!status?.value || row.dataset.status === status.value),
        );
      [source, scope, status].forEach(element => element?.addEventListener('change', apply));
      apply();
    }
  } catch (error) {
    showProjectionPanelError(target, `Не удалось загрузить модификаторы: ${error.message}`, () =>
      renderStateModifierTab(host, state, provinces, isAdmin),
    );
  }
}
