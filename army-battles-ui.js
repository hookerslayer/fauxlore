// Сражения: карточка боя на карте, список «Сражения» и полный отчёт.
// Все игровые значения приходят готовыми с сервера; модуль только показывает их.
import {militaryBattleAdminApi, militaryBattleReportApi} from './supabase-api.js?v=battle-sides-20261222';
import {emit, escape, pluralRu, showStatus, ui, uiActions} from './ui-core.js?v=battle-sides-20261222';

const fmt = (value, digits = 0) =>
  Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: digits});
const SIDE_KEYS = ['attacker', 'defender', 'third'];
const SIDE = {attacker: 'Атакующий', defender: 'Защитник', third: 'Третья сторона'};
const SIDE_VERB = {attacker: 'Атакует', defender: 'Обороняет', third: 'Сражается'};
const STATUS = {
  pending: 'Ожидает расчёта',
  needs_admin: 'Нужно определить стороны',
  resolved: 'Завершён',
  cancelled: 'Отменён',
};
const LANDFORM = {
  none: '',
  forest: 'лес',
  marsh: 'болото',
  ephemeral_wastes: 'эфемерная пустошь',
};
const RELIEF = {plains: 'равнины', hills: 'холмы', mountains: 'горы', high_mountains: 'высокие горы'};
const WEATHER = {
  storm: 'шторм', heavy_rain: 'сильный дождь', rain: 'дождь', snow: 'снег',
  mud: 'грязь', heat: 'жара', wind: 'ветер',
};
const DIE_PIPS = {1: [5], 2: [1, 9], 3: [1, 5, 9], 4: [1, 3, 7, 9], 5: [1, 3, 5, 7, 9], 6: [1, 3, 4, 6, 7, 9]};
const SAFE_COLOR = /^#[0-9a-f]{6}$/i;

const ownStateIds = () => (ui.user?.state_ids || []).map(Number);

function reportSideKeys(report) {
  return SIDE_KEYS.filter(
    side =>
      (report.participants || []).some(p => p.side === side) ||
      report[`${side}_state_name`] != null ||
      report[`${side}_state_id`] != null,
  );
}

function stateWon(report, stateId) {
  const id = Number(stateId);
  if (!Number.isInteger(id) || id <= 0 || report.status !== 'resolved') return false;
  const side = (report.participants || []).find(p => Number(p.state_id) === id)?.side;
  if (report.winner_side) return side === report.winner_side;
  return Number(report.winner_state_id) === id;
}

function stateColor(stateId) {
  const color = ui.categories.find(c => c.layer === 'states' && Number(c.id) === Number(stateId))?.color;
  return SAFE_COLOR.test(color || '') ? color : '#a89984';
}

function stateSwatch(stateId) {
  return `<i class="legend-swatch battle-state-swatch" style="background:${stateColor(stateId)}"></i>`;
}

function statusLabel(status) {
  if (status === 'victory') return 'Победа';
  if (status === 'defeat') return 'Поражение';
  return STATUS[status] || status || '—';
}

function statusBadge(status) {
  return `<span class="battle-status battle-status-${escape(status)}">${escape(statusLabel(status))}</span>`;
}

function retreatText(report) {
  if (report.status !== 'resolved') return '';
  const retreats = Array.isArray(report.retreats) ? report.retreats : [];
  if (retreats.length > 1)
    return retreats
      .map(r =>
        r.province_name
          ? `${SIDE[r.side] || 'Сторона'}: отступление в ${escape(r.province_name)}.`
          : `${SIDE[r.side] || 'Сторона'}: безопасного пути отхода не было — остатки уничтожены.`,
      )
      .join(' ');
  const retreatName = retreats.length === 1 ? retreats[0].province_name : report.retreat_province_name;
  return retreatName
    ? `Отступление: ${escape(retreatName)}.`
    : 'Безопасного пути отхода не было: остатки разбитой стороны уничтожены.';
}

function period(report) {
  const year = report.resolved_year ?? report.year;
  const turn = report.resolved_turn ?? report.turn;
  return `${fmt(year)} год · ход ${fmt(turn)}`;
}

function terrainText(report) {
  const t = report.terrain || {};
  if (report.domain === 'naval') {
    const weather = WEATHER[t.weather] || 'обычная погода';
    return `Море · ${weather}`;
  }
  const parts = [];
  if (LANDFORM[t.landform]) parts.push(LANDFORM[t.landform]);
  if (RELIEF[t.relief] && RELIEF[t.relief] !== 'равнины') parts.push(RELIEF[t.relief]);
  const terrain = parts.length ? parts.join(', ') : 'равнины';
  const penalty = Math.round(Number(t.assault_penalty || 0) * 100);
  return `${terrain[0].toUpperCase()}${terrain.slice(1)}${penalty ? ` · штраф атакующего ${penalty}%` : ''}`;
}

function participantUnits(participant) {
  return participant.final_units || participant.current_units || participant.initial_units || [];
}

function unitsSummary(units) {
  if (!units?.length) return '<span class="hint">Нет частей</span>';
  return units
    .map(unit => `${escape(unit.name || 'Часть')} × ${fmt(unit.quantity)}`)
    .join(', ');
}

function peopleLost(participants) {
  return participants.reduce((sum, p) => sum + Number(p.losses?.people_lost || 0), 0);
}

function participantMarkup(participant) {
  const dead = participant.commander_fate === 'dead';
  const commander = participant.commander_name
    ? `${participant.passenger ? 'Десант' : 'Командир'}: ${escape(participant.commander_name)}${dead ? ' · погиб' : ''}`
    : participant.passenger
      ? 'Десант'
      : 'Без командира';
  return (
    `<div class="battle-contingent">` +
    `<div class="battle-contingent-head"><strong>${escape(participant.formation_name)}</strong>` +
    `<span class="hint">${commander}</span></div>` +
    `<p class="hint battle-contingent-units">${participant.passenger ? 'На борту: ' : ''}` +
    `${unitsSummary(participantUnits(participant))}</p></div>`
  );
}

export function sideMarkup(report, side, {compact = false} = {}) {
  const participants = report.participants.filter(p => p.side === side);
  const stateId = Number(report[`${side}_state_id`]);
  const stateName = report[`${side}_state_name`] || 'Государство';
  const resolved = report.status === 'resolved';
  const main = participants.filter(p => !p.passenger);
  const before = main.reduce((sum, p) => sum + Number(p.initial_combat_models || 0), 0);
  const lostModels = main.reduce((sum, p) => sum + Number(p.losses?.combat_models_lost || 0), 0);
  const people = peopleLost(participants);
  const total =
    resolved
      ? `<p class="battle-side-total"><strong>${fmt(before)} → ${fmt(Math.max(0, before - lostModels))}</strong> ` +
        `ед. боевого состава</p><p class="battle-side-loss">Прямые людские потери: ` +
        `<strong>${fmt(people)}</strong></p>`
      : '';
  return (
    `<section class="battle-side battle-side-${side}">` +
    `<header>${stateSwatch(stateId)}<div><span class="battle-side-role">${SIDE_VERB[side]}</span>` +
    `<h4>${escape(stateName)}</h4></div></header>` +
    `${total}<div class="battle-contingents">` +
    `${participants.map(participantMarkup).join('') || '<p class="hint">Участники не указаны.</p>'}` +
    `</div></section>`
  );
}

function dieMarkup(value, label) {
  const die = Math.max(1, Math.min(6, Number(value) || 1));
  const pips = DIE_PIPS[die]
    .map(index => {
      const row = Math.floor((index - 1) / 3) + 1,
        col = ((index - 1) % 3) + 1;
      return `<i style="grid-row:${row};grid-column:${col}"></i>`;
    })
    .join('');
  return (
    `<span class="battle-die" role="img" aria-label="${escape(label)}">${pips}</span>` +
    `<span class="battle-roll-number" aria-hidden="true">${die}</span>`
  );
}

function roundSideData(round, side) {
  const stored = round.sides?.[side];
  if (stored) return stored;
  if (side === 'attacker')
    return {
      die: round.attacker_die,
      luck: round.attacker_luck,
      power: round.attacker_power,
      losses: round.attacker_losses,
      morale_after: round.morale_attacker_after,
    };
  if (side === 'defender')
    return {
      die: round.defender_die,
      luck: round.defender_luck,
      power: round.defender_power,
      losses: round.defender_losses,
      morale_after: round.morale_defender_after,
    };
  return null;
}

function roundSide(report, round, side) {
  const data = roundSideData(round, side);
  if (!data) return '';
  const die = Number(data.die);
  const luck = Number(data.luck);
  const power = Number(data.power);
  const losses = Number(data.losses);
  const morale = Number(data.morale_after);
  const label = `${SIDE[side]}, раунд ${round.round_no}: кубик ${die}, множитель ${fmt(luck, 2)}`;
  return (
    `<div class="battle-round-side battle-round-${side}" role="group" aria-label="${escape(label)}">` +
    `<span class="battle-round-role">${SIDE[side]}</span>` +
    `<span class="battle-roll">${dieMarkup(die, label)}` +
    `<span class="battle-roll-mult" aria-hidden="true">×${fmt(luck, 2)}</span></span>` +
    `<span class="battle-round-stat">Силы: <b>${fmt(power, 1)}</b></span>` +
    `<span class="battle-round-stat">Потери: <b>−${fmt(losses)}</b></span>` +
    `<span class="battle-round-stat">Мораль: <b>${fmt(morale, 1)}</b></span>` +
    `</div>`
  );
}

function roundsMarkup(report) {
  if (!report.rounds?.length) {
    if (report.status === 'pending')
      return '<p class="hint">Раунды и броски появятся после автоматического расчёта в конце хода.</p>';
    if (report.status === 'needs_admin')
      return '<p class="hint">Раунды появятся после определения сторон и расчёта.</p>';
    return '<p class="hint">Раундов нет: у одной из сторон не было боеспособных частей к расчёту.</p>';
  }
  return (
    `<div class="battle-rounds">` +
    report.rounds
      .map(
        round => {
          const sides = SIDE_KEYS.filter(side => roundSideData(round, side));
          return (
            `<details class="battle-round" open><summary>Раунд ${fmt(round.round_no)}</summary>` +
            `<div class="battle-round-sides" style="--battle-side-count:${sides.length}">` +
            `${sides.map(side => roundSide(report, round, side)).join('')}</div></details>`
          );
        },
      )
      .join('') +
    `</div>` +
    `<p class="hint battle-dice-help">Кубик умножает вклад всей стороны в одном раунде на значение ` +
    `от 0.95 до 1.05. Он не меняет постоянные характеристики и не переносится на следующий раунд.</p>`
  );
}

function lossesMarkup(report) {
  const rows = [];
  for (const participant of report.participants) {
    for (const unit of participant.losses?.unit_losses || []) {
      if (Number(unit.lost) <= 0) continue;
      rows.push({participant, unit});
    }
  }
  if (!rows.length)
    return report.status === 'pending'
      ? '<p class="hint">Потери появятся после расчёта.</p>'
      : '<p class="hint">Потерь в частях нет.</p>';
  return (
    `<div class="table-scroll"><table class="state-data-table battle-losses-table">` +
    `<thead><tr><th>Сторона</th><th>Формирование</th><th>Часть</th><th>Потеряно</th></tr></thead><tbody>` +
    rows
      .map(
        row =>
          `<tr><td data-label="Сторона">${SIDE[row.participant.side]}</td>` +
          `<td data-label="Формирование">${escape(row.participant.formation_name)}</td>` +
          `<td data-label="Часть">${escape(row.unit.name)}</td>` +
          `<td data-label="Потеряно"><strong>${fmt(row.unit.lost)}</strong></td></tr>`,
      )
      .join('') +
    `</tbody></table></div>`
  );
}

function coefficientInputValue(value) {
  const number = Number(value);
  return Number.isFinite(number) ? String(number) : '1';
}

function adminSideAssignmentsMarkup(report, id) {
  const groups = Array.isArray(report.admin_groups) ? report.admin_groups : [];
  if (!groups.length) return '';
  const rows = groups
    .map(group => {
      const stateId = group.state_id == null ? '' : Number(group.state_id);
      const key = stateId === '' ? 'neutral' : String(stateId);
      const options = SIDE_KEYS.map(
        side =>
          `<option value="${side}"${group.side === side ? ' selected' : ''}>${SIDE[side]}</option>`,
      ).join('');
      const names = (group.formations || [])
        .map(f => escape(f.formation_name || '—'))
        .join(', ');
      return (
        `<label for="battle-side-${key}-${id}">${escape(group.state_name || '—')}` +
        `<span class="hint"> ${names}</span></label>` +
        `<select id="battle-side-${key}-${id}" name="battle-side-${key}" data-battle-group-side ` +
        `data-state-id="${stateId}"><option value="">— выберите сторону —</option>${options}</select>`
      );
    })
    .join('');
  return (
    `<div class="battle-admin-sides" data-battle-sides><h4>Стороны сражения</h4>` +
    `<p class="hint">Укажите сторону каждому государству и нейтральным силам. ` +
    `«Третья сторона» воюет отдельно против всех; нужны минимум атакующий и защитник.</p>` +
    `<form class="battle-admin-side-form" data-battle-side-form>${rows}` +
    `<button type="submit">Применить стороны</button></form></div>`
  );
}

export function battleAdminMarkup(report) {
  if (!isAdminView()) return '';
  if (report.status !== 'pending' && report.status !== 'needs_admin') return '';
  const id = Number(report.id);
  const sides = reportSideKeys(report);
  const coefficientFields = sides
    .map(side => {
      const title = `${SIDE[side]} · ${escape(report[`${side}_state_name`] || '—')}`;
      const value = escape(coefficientInputValue(report[`${side}_power_coefficient`]));
      return (
        `<label for="battle-coeff-${side}-${id}">${title}</label>` +
        `<input id="battle-coeff-${side}-${id}" name="${side}_power_coefficient" type="number" ` +
        `min="0.1" max="2" step="0.01" inputmode="decimal" value="${value}">`
      );
    })
    .join('');
  const resolveBlock =
    report.status === 'pending'
      ? `<div class="battle-admin-resolve"><button type="button" class="danger-button" data-battle-resolve>` +
        `Завершить расчёт сейчас</button><p class="hint">Штатный расчёт выполнится сразу, до конца хода: ` +
        `раунды, потери, отступление, судьба командиров и списание людей в население.</p></div>`
      : `<p class="hint">Назначьте стороны всем контингентам и нажмите «Применить стороны» — ` +
        `бой станет ожидающим расчёта.</p>`;
  return (
    `<section class="battle-admin-panel" data-battle-admin><h4>Управление расчётом</h4>` +
    `${adminSideAssignmentsMarkup(report, id)}` +
    `<p class="hint">Доп. коэффициент перевеса — от 0,1 до 2. Он умножает боевой вклад стороны ` +
    `в каждом раунде; 1 или пустое поле — без изменений.</p>` +
    `<form class="battle-admin-coefficients" data-battle-coefficients>${coefficientFields}` +
    `<button type="submit">Сохранить коэффициенты</button></form>${resolveBlock}</section>`
  );
}

function bindBattleAdminActions(scope, report, onChange) {
  const sideForm = scope.querySelector('[data-battle-side-form]');
  if (sideForm) {
    sideForm.addEventListener('submit', async event => {
      event.preventDefault();
      const submit = sideForm.querySelector('button[type="submit"]');
      const assignments = [...sideForm.querySelectorAll('[data-battle-group-side]')].map(select => ({
        state_id: select.dataset.stateId === '' ? null : Number(select.dataset.stateId),
        side: select.value,
      }));
      if (submit) submit.disabled = true;
      try {
        await militaryBattleAdminApi('assign_sides', Number(report.id), {assignments});
        showStatus('Стороны сражения назначены', 4000);
        emit('map:refresh');
        await onChange?.();
      } catch (error) {
        if (submit) submit.disabled = false;
        showStatus(error.message, 5000);
      }
    });
  }
  const form = scope.querySelector('[data-battle-coefficients]');
  if (form) {
    form.addEventListener('submit', async event => {
      event.preventDefault();
      const submit = form.querySelector('button[type="submit"]');
      const payload = {};
      for (const input of form.querySelectorAll('[name$="_power_coefficient"]'))
        payload[input.name] = input.value ?? '';
      if (submit) submit.disabled = true;
      try {
        await militaryBattleAdminApi('set_coefficients', Number(report.id), payload);
        showStatus('Доп. коэффициенты перевеса сохранены', 4000);
        await onChange?.();
      } catch (error) {
        if (submit) submit.disabled = false;
        showStatus(error.message, 5000);
      }
    });
  }
  const resolveButton = scope.querySelector('[data-battle-resolve]');
  if (resolveButton) {
    resolveButton.addEventListener('click', async () => {
      if (
        !confirm(
          `Завершить расчёт боя за «${report.province_name || '—'}» сейчас, до конца хода? ` +
            'Будут применены раунды, потери, отступление и судьба командиров. Отменить нельзя.',
        )
      )
        return;
      resolveButton.disabled = true;
      try {
        await militaryBattleAdminApi('resolve', Number(report.id));
        showStatus('Сражение рассчитано досрочно', 4000);
        emit('map:refresh');
        emit('state:resources-changed');
        await onChange?.();
      } catch (error) {
        resolveButton.disabled = false;
        showStatus(error.message, 5000);
      }
    });
  }
}

export function mapPopoverMarkup(report, stateId) {
  const participants = report.participants || [];
  const resolved = report.status === 'resolved';
  const ownWon = stateWon(report, stateId);
  const sides = reportSideKeys(report);
  let result = '';
  if (resolved) {
    const winner = report.winner_state_name || '—';
    result =
      `<p class="battle-map-result"><strong>${ownWon ? 'Победа' : 'Поражение'}</strong>` +
      ` · победитель: ${escape(winner)}</p>` +
      `<p class="hint">Прямые людские потери сторон: ${fmt(peopleLost(participants))} чел. ` +
      `${retreatText(report)}</p>`;
  }
  const notice =
    report.status === 'pending'
      ? 'Расчёт произойдёт при завершении хода. До этого участники не могут двигаться и менять состав.'
      : report.status === 'needs_admin'
        ? 'Автоматический расчёт приостановлен: администратор должен определить стороны.'
        : '';
  return (
    `<header><h2>Бой за ${escape(report.province_name || '—')}</h2>${statusBadge(report.status)}` +
    `<button type="button" class="icon-button" data-battle-close aria-label="Закрыть">×</button></header>` +
    `<div class="military-map-popover-content battle-map-card">` +
    `<p class="hint">${escape(terrainText(report))}</p>` +
    `<div class="battle-map-sides" style="--battle-side-count:${sides.length}">` +
    `${sides.map(side => sideMarkup(report, side, {compact: true})).join('')}</div>` +
    `${result}${notice ? `<p class="battle-map-notice">${escape(notice)}</p>` : ''}` +
    `${battleAdminMarkup(report)}` +
    `<div class="military-map-actions"><button type="button" data-battle-open class="primary">` +
    `${resolved ? 'Открыть отчёт' : 'Открыть бой'}</button></div></div>`
  );
}

let battlePopoverReturnFocus = null;

function closeBattlePopover() {
  if (ui.militaryMapPopover?.classList.contains('battle-map-popover')) {
    const returnTo = battlePopoverReturnFocus;
    ui.militaryMapPopover.remove();
    ui.militaryMapPopover = null;
    battlePopoverReturnFocus = null;
    if (returnTo?.isConnected) returnTo.focus?.({preventScroll: true});
  }
}

function paintBattleMapCard(box, report, screenX, screenY) {
  box.innerHTML = mapPopoverMarkup(report, battleStateForUser(report));
  box.querySelector('[data-battle-close]').onclick = closeBattlePopover;
  box.querySelector('[data-battle-open]').onclick = () => {
    const stateId = battleStateForUser(report);
    closeBattlePopover();
    void openBattleReport(report.id, {stateId});
  };
  bindBattleAdminActions(box, report, async () => {
    let fresh;
    try {
      fresh = await militaryBattleReportApi('report', Number(report.id));
    } catch (error) {
      showStatus(error.message, 5000);
      return;
    }
    if (fresh && box.isConnected) paintBattleMapCard(box, fresh, screenX, screenY);
  });
}

async function openBattleMapCard(battle, screenX, screenY) {
  let report;
  try {
    report = await militaryBattleReportApi('report', Number(battle.id));
  } catch (error) {
    showStatus(error.message, 5000);
    return;
  }
  if (!report) return;
  const opener = document.activeElement?.isConnected ? document.activeElement : null;
  window.dispatchEvent(new Event('map:close-military-popup'));
  battlePopoverReturnFocus = opener;
  const box = document.createElement('section');
  box.className = 'surface military-map-popover battle-map-popover';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', 'Сражение');
  document.body.append(box);
  paintBattleMapCard(box, report, screenX, screenY);
  if (matchMedia('(max-width:767px)').matches) {
    box.style.left = '8px';
    box.style.right = '8px';
    box.style.bottom = '8px';
    box.style.top = 'auto';
  } else {
    const rect = box.getBoundingClientRect(),
      gap = 12,
      margin = 8;
    let left = Number(screenX) + gap,
      top = Number(screenY) + gap;
    if (left + rect.width > innerWidth - margin) left = Number(screenX) - rect.width - gap;
    if (top + rect.height > innerHeight - margin) top = innerHeight - rect.height - margin;
    box.style.left = `${Math.max(margin, Math.min(innerWidth - rect.width - margin, left))}px`;
    box.style.top = `${Math.max(margin, Math.min(innerHeight - rect.height - margin, top))}px`;
  }
  ui.militaryMapPopover = box;
  box.querySelector('[data-battle-close]')?.focus({preventScroll: true});
}

function battleStateForUser(report, preferred = null) {
  const ids = [...new Set([
    ...SIDE_KEYS.map(side => Number(report[`${side}_state_id`])),
    ...(report.participants || []).map(p => Number(p.state_id)),
  ])].filter(id => Number.isInteger(id) && id > 0);
  if (preferred && ids.includes(Number(preferred))) return Number(preferred);
  const own = ownStateIds().find(id => ids.includes(id));
  if (own) return own;
  if (ui.user?.role === 'admin') return ids[0] || null;
  return null;
}

function isAdminView() {
  return ui.user?.role === 'admin';
}

function battleHash(battleId, stateId) {
  const state = `&state=${Number(stateId)}`;
  if (isAdminView())
    return `#view=${encodeURIComponent('Государства')}${state}` +
      `&tab=${encodeURIComponent('Военное дело')}&battle=${Number(battleId)}`;
  return `#view=${encodeURIComponent('Военное дело')}${state}&battle=${Number(battleId)}`;
}

function listHash(stateId) {
  if (isAdminView())
    return `#view=${encodeURIComponent('Государства')}&state=${Number(stateId)}` +
      `&tab=${encodeURIComponent('Военное дело')}`;
  return `#view=${encodeURIComponent('Военное дело')}&state=${Number(stateId)}`;
}

export async function openBattleReport(battleId, {stateId = null} = {}) {
  const id = Number(battleId);
  if (!Number.isFinite(id) || id < 1) return;
  let report;
  try {
    report = await militaryBattleReportApi('report', id);
  } catch (error) {
    showStatus(error.message, 5000);
    return;
  }
  if (!report) return;
  const sid = battleStateForUser(report, stateId);
  if (!sid) {
    showStatus('Не удалось определить государство для отчёта о сражении', 4000);
    return;
  }
  ui.pendingBattleId = id;
  ui.pendingBattleStateId = sid;
  ui.pendingStateNavigation = {stateId: sid, tab: 'Военное дело'};
  history.pushState({section: isAdminView() ? 'Государства' : 'Военное дело', battleId: id}, '', battleHash(id, sid));
  if (isAdminView()) {
    ui.lastAdminStateId = sid;
    uiActions.renderMenu('Государства', true);
  } else uiActions.renderMenu('Военное дело', true);
}

function listOutcome(report) {
  return report.outcome || report.status;
}

export function renderBattleListMarkup(data, stateId) {
  const battles = (data.battles || []).slice().sort((a, b) => {
    const weight = s => (s === 'pending' || s === 'needs_admin' ? 0 : 1);
    return weight(a.outcome) - weight(b.outcome) || Number(b.id) - Number(a.id);
  });
  if (!battles.length) {
    return '<section class="application-panel"><h4>Сражения</h4>' +
      '<p class="hint">Сражений этого государства пока нет.</p></section>';
  }
  return (
    `<section class="application-panel battle-list-panel"><div class="battle-list-head"><div><h4>Сражения</h4>` +
    `<p class="hint">Бои государства и их отчёты. Активные бои — сверху.</p></div>` +
    `<div class="battle-filters" role="group" aria-label="Фильтр сражений">` +
    `<button type="button" class="active" data-battle-filter="all" aria-pressed="true">Все</button>` +
    `<button type="button" data-battle-filter="victory" aria-pressed="false">Победы</button>` +
    `<button type="button" data-battle-filter="defeat" aria-pressed="false">Поражения</button></div></div>` +
    `<div class="table-scroll"><table class="state-data-table battle-list-table"><thead><tr>` +
    `<th>Когда</th><th>Провинция</th><th>Противник</th><th>Результат</th><th>Людские потери</th>` +
    `<th>Командир</th><th></th></tr></thead><tbody>` +
    battles
      .map(
        item =>
          `<tr data-battle-row data-outcome="${escape(listOutcome(item))}" data-battle-id="${Number(item.id)}">` +
          `<td data-label="Когда"><strong>${fmt(item.resolved_year ?? item.year)}</strong><br>` +
          `<span class="hint">ход ${fmt(item.resolved_turn ?? item.turn)}</span></td>` +
          `<td data-label="Провинция"><strong>${escape(item.province_name || '—')}</strong><br>` +
          `<span class="hint">${item.domain === 'naval' ? 'Море' : 'Суша'}</span></td>` +
          `<td data-label="Противник">${escape(item.opponent_name || '—')}</td>` +
          `<td data-label="Результат">${statusBadge(listOutcome(item))}</td>` +
          `<td data-label="Людские потери">` +
          `${Number(item.people_lost) > 0 ? `${fmt(item.people_lost)} чел.` : '—'}</td>` +
          `<td data-label="Командир">${item.commander_dead ? '<strong>погиб</strong>' : '—'}</td>` +
          `<td data-label="Отчёт"><button type="button" data-open-battle="${Number(item.id)}">` +
          `Открыть</button></td></tr>`,
      )
      .join('') +
    `</tbody></table></div>` +
    `<p class="hint battle-filter-empty" hidden>По этому фильтру сражений нет.</p>` +
    `<p class="hint battle-list-note">В отчёте — только прямые боевые потери. Небоевые потери от истощения ` +
    `учитываются отдельной строкой в «Истории потерь».</p></section>`
  );
}

export function renderBattleReportMarkup(report, stateId) {
  const resolved = report.status === 'resolved';
  const ownWon = stateWon(report, stateId);
  const sides = reportSideKeys(report);
  const title = resolved ? (ownWon ? 'Победа' : 'Поражение') : statusLabel(report.status);
  const winner =
    resolved && report.winner_state_name
      ? ` Победитель: ${escape(report.winner_state_name)}.`
      : '';
  return (
    `<section class="application-panel stack battle-report" data-battle-report="${Number(report.id)}">` +
    `<div class="battle-report-nav"><button type="button" data-battles-back>← К списку сражений</button>` +
    `<button type="button" data-battle-show-map>Показать на карте</button></div>` +
    `<header class="battle-report-head"><div><p class="hint">Бой за ${escape(report.province_name || '—')} · ` +
    `${escape(terrainText(report))}</p><h4>${escape(title)} · ${escape(period(report))}</h4>` +
    `<p>${statusBadge(report.status)}${winner}</p>` +
    `${resolved ? `<p class="hint">${retreatText(report)}</p>` : ''}</div></header>` +
    `${battleAdminMarkup(report)}` +
    `<div class="battle-report-sides" style="--battle-side-count:${sides.length}">` +
    `${sides.map(side => sideMarkup(report, side)).join('')}</div>` +
    `<p class="battle-report-note">В отчёте — только прямые боевые потери. ` +
    `В «Истории потерь» бой и истощение показаны вместе.</p>` +
    `<h4>Раунды</h4>${roundsMarkup(report)}` +
    `<h4>Потери по частям</h4>${lossesMarkup(report)}` +
    `<details class="battle-explainer"><summary>Почему такой исход</summary>` +
    `<p>Эффективная сила учитывает численность и типы частей, командиров, местность, готовность флота ` +
    `и матрицу взаимодействий. В каждом раунде кубик каждой стороны отдельно меняет её вклад; ` +
    `точные значения сил, потери и мораль сохранены в журнале выше.</p>` +
    `<p><strong>Командиры:</strong> ${escape(
      report.participants
        .filter(p => !p.passenger)
        .map(p =>
          `${p.formation_name}: ${p.commander_name || 'без командира'}` +
          `${p.commander_fate === 'dead' ? ' (погиб)' : ''}`,
        )
        .join('; ') || '—',
    )}</p></details>` +
    `</section>`
  );
}

export async function renderBattlesPanel(host, {stateId, notify, initialBattleId = null} = {}) {
  if (!host) return;
  const sid = Number(stateId);
  const renderListView = async () => {
    host.innerHTML = '<p class="hint" role="status">Загружаю сражения…</p>';
    let data;
    try {
      data = await militaryBattleReportApi('list', null, {state_id: sid});
    } catch (error) {
      host.innerHTML =
        `<p class="form-message">${escape(error.message)}</p>` +
        `<button type="button" data-battles-retry>Повторить</button>`;
      host.querySelector('[data-battles-retry]')?.addEventListener('click', () => void renderListView());
      return;
    }
    if (!host.isConnected) return;
    host.innerHTML = renderBattleListMarkup(data, sid);
    const empty = host.querySelector('.battle-filter-empty');
    const applyFilter = value => {
      let visible = 0;
      for (const row of host.querySelectorAll('[data-battle-row]')) {
        const outcome = row.dataset.outcome;
        row.hidden = value !== 'all' && outcome !== value;
        if (!row.hidden) visible += 1;
      }
      if (empty) empty.hidden = visible > 0;
    };
    host.querySelectorAll('[data-battle-filter]').forEach(button => {
      button.onclick = () => {
        host.querySelectorAll('[data-battle-filter]').forEach(other => {
          other.classList.toggle('active', other === button);
          other.setAttribute('aria-pressed', String(other === button));
        });
        applyFilter(button.dataset.battleFilter);
      };
    });
    host.querySelectorAll('[data-open-battle]').forEach(button => {
      button.onclick = () => {
        const id = Number(button.dataset.openBattle);
        history.pushState(
          {section: isAdminView() ? 'Государства' : 'Военное дело', battleId: id},
          '',
          battleHash(id, sid),
        );
        void renderDetailView(id);
      };
    });
  };

  const paintDetail = report => {
    if (!host.isConnected) return;
    host.innerHTML = renderBattleReportMarkup(report, sid);
    host.querySelector('[data-battles-back]')?.addEventListener('click', () => backToList());
    host.querySelector('[data-battle-show-map]')?.addEventListener('click', () => {
      uiActions.showMap();
      const focus = () => window.dispatchEvent(new CustomEvent('map:focus', {
        detail: {provinces: [Number(report.province_id)], layer: 'military'},
      }));
      focus();
      setTimeout(focus, 400);
    });
    bindBattleAdminActions(host, report, () => renderDetailView(Number(report.id)));
  };

  const renderDetailView = async id => {
    host.innerHTML = '<p class="hint" role="status">Загружаю отчёт…</p>';
    let report;
    try {
      report = await militaryBattleReportApi('report', id);
    } catch (error) {
      host.innerHTML =
        `<p class="form-message">${escape(error.message)}</p>` +
        `<button type="button" data-battles-retry>Повторить</button> ` +
        `<button type="button" data-battles-back>← К списку сражений</button>`;
      host.querySelector('[data-battles-retry]')?.addEventListener('click', () => void renderDetailView(id));
      host.querySelector('[data-battles-back]')?.addEventListener('click', () => backToList());
      return;
    }
    if (!host.isConnected) return;
    paintDetail(report);
  };

  const backToList = async () => {
    ui.pendingBattleId = null;
    history.replaceState({section: isAdminView() ? 'Государства' : 'Военное дело'}, '', listHash(sid));
    await renderListView();
  };

  if (initialBattleId) await renderDetailView(Number(initialBattleId));
  else await renderListView();
}

window.addEventListener('map:battle-selected', event => {
  const {screenX, screenY, ...battle} = event.detail || {};
  if (battle?.id) void openBattleMapCard(battle, screenX, screenY);
});
window.addEventListener('ui:open-battle', event => {
  const detail = event.detail || {};
  if (detail.battleId) void openBattleReport(detail.battleId, {stateId: detail.stateId || null});
});
window.addEventListener('keydown', event => {
  if (event.key === 'Escape' && ui.militaryMapPopover?.classList.contains('battle-map-popover')) {
    event.preventDefault();
    closeBattlePopover();
  }
});
window.addEventListener('map:close-military-popup', closeBattlePopover);

export {battleStateForUser, statusLabel, terrainText};
