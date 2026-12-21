// Единая история потерь: истощение и сражения. Общий диалог для таблицы армий и карточки на карте.
import {militaryLossHistoryApi} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {escape} from './ui-core.js?v=battle-icon-expiry-20261221';

const number = value => Number(value || 0).toLocaleString('ru-RU');
const percent = value => Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: 3});

function lossDetails(row) {
  const parts = [];
  if (Number(row.eligible_lost) > 0) parts.push(`бойцов: ${number(row.eligible_lost)}`);
  if (Number(row.sailors_lost) > 0) parts.push(`матросов: ${number(row.sailors_lost)}`);
  if (Number(row.ships_lost) > 0) parts.push(`кораблей: ${number(row.ships_lost)}`);
  const units = Array.isArray(row.unit_losses) ? row.unit_losses : [];
  const hulls = Array.isArray(row.hull_losses) ? row.hull_losses : [];
  const breakdown = [...units, ...hulls]
    .filter(unit => Number(unit.quantity) > 0)
    .map(unit => `${escape(unit.name)} × ${number(unit.quantity)}`);
  return {parts: parts.join(' · '), breakdown: breakdown.join(', ')};
}

export async function openExhaustionHistory(formationId, fallbackName = '') {
  document.querySelector('.exhaustion-history-dialog')?.remove();
  const dialog = document.createElement('dialog');
  dialog.className = 'exhaustion-history-dialog';
  dialog.innerHTML =
    `<div class="modal-shell"><header><div><p class="hint">Военное дело · все потери</p>` +
    `<h3>История потерь${fallbackName ? ` · ${escape(fallbackName)}` : ''}</h3></div>` +
    `<button type="button" class="icon-button" data-exhaustion-close aria-label="Закрыть">×</button></header>` +
    `<div class="exhaustion-history-content" aria-live="polite"><p class="hint">Загружаю историю…</p></div></div>`;
  document.body.append(dialog);
  dialog.querySelector('[data-exhaustion-close]').onclick = () => dialog.close();
  dialog.addEventListener('click', event => { if (event.target === dialog) dialog.close(); });
  dialog.addEventListener('close', () => dialog.remove());
  dialog.showModal();
  const content = dialog.querySelector('.exhaustion-history-content');
  try {
    const data = await militaryLossHistoryApi(Number(formationId));
    if (!dialog.isConnected) return;
    if (data.formation_name) dialog.querySelector('header h3').textContent = `История потерь · ${data.formation_name}`;
    const rows = data.rows || [];
    if (!rows.length) {
      content.innerHTML = '<p class="hint">Потерь у этого формирования пока не было.</p>';
      return;
    }
    content.innerHTML =
      `<div class="table-scroll"><table class="state-data-table exhaustion-history-table"><thead><tr>` +
      `<th>Когда</th><th>Размер потерь</th><th>Причина</th></tr></thead><tbody>` +
      rows.map(row => {
        const detail = lossDetails(row),
          battle = row.source === 'battle' || row.kind === 'battle',
          manual = row.source === 'manual' || row.kind === 'manual';
        const percentText = battle
          ? 'Прямые боевые потери.'
          : manual
            ? 'Ручное списание администратором.'
          : row.kind === 'march'
            ? `Расчётная убыль за марш: ${percent(row.loss_percent)}%.`
            : `Ставка истощения: ${percent(row.loss_percent)}%.`;
        const reason = battle
          ? `<strong>${escape(row.cause || 'Сражение')}</strong><br>` +
            `<button type="button" data-loss-battle="${Number(row.battle_id)}">Открыть отчёт</button>`
          : escape(row.cause);
        const when = battle
          ? 'Сражение'
          : manual
            ? 'Ручное списание'
            : row.kind === 'march'
              ? 'При утверждении приказа'
              : 'При смене хода';
        return `<tr><td><strong>${number(row.year)} год · ход ${number(row.turn)}</strong><br>` +
          `<span class="hint">${when}</span></td>` +
          `<td><strong>${number(row.total_loss)} чел.</strong>` +
          `${detail.parts ? `<br><span class="hint">${detail.parts}</span>` : ''}` +
          `${detail.breakdown ? `<br><span class="hint">${detail.breakdown}</span>` : ''}` +
          `<br><span class="hint">${escape(percentText)}</span></td>` +
          `<td>${reason}</td></tr>`;
      }).join('') +
      `</tbody></table></div><p class="hint exhaustion-history-note">Записи ведутся автоматически сервером. ` +
      `Потери от Истощения и прямые боевые людские потери уже списаны из состава и из населения государства.</p>`;
    content.querySelectorAll('[data-loss-battle]').forEach(button => {
      button.onclick = () => {
        const battleId = Number(button.dataset.lossBattle);
        dialog.close();
        window.dispatchEvent(new CustomEvent('ui:open-battle', {detail: {battleId}}));
      };
    });
  } catch (error) {
    if (dialog.isConnected) content.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}
