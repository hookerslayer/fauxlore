// Дополнительные панели государства: лимиты хода, журнал, колонии, эмблема и рейтинг.
import {
  colonizationApi,
  stateJournalApi,
  stateRankingsApi,
  turnLimitsApi,
  turnReportApi,
} from './supabase-api.js?v=population-losses-modular-20261220';
import {api, escape, readImageData, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export async function renderTurnLimits(host, stateId) {
  if (!host) return;
  host.dataset.stateId = String(stateId);
  try {
    const [data, report] = await Promise.all([turnLimitsApi(stateId), turnReportApi(stateId).catch(() => null)]);
    if (!host.isConnected) return;
    const cell = (label, item) =>
      `<div class="turn-limit"><small>` +
      `${label}` +
      `</small><strong>` +
      `${Number(item.used)}` +
      ` / ` +
      `${Number(item.limit)}` +
      `</strong></div>`;
    const current = report?.current || null,
      previous = report?.previous || null,
      history = Array.isArray(report?.history) ? report.history : [];
    const money = value => Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: 0});
    const delta = key => {
      const a = Number(current?.[key]),
        b = Number(previous?.[key]);
      return Number.isFinite(a) && Number.isFinite(b) ? a - b : null;
    };
    const deltaText = (value, unit = '') =>
      value == null ? '—' : `${value > 0 ? '+' : value < 0 ? '−' : ''}${money(Math.abs(value))}${unit}`;
    const spark = (key, label, unit = '') => {
      const values = history.map(row => Number(row[key] || 0));
      // Значение карточки — последний снимок хода, а не текущее состояние:
      // подпись с номером хода убирает путаницу с панелью государства.
      const lastTurn = Number(history[history.length - 1]?.turn);
      const caption = `${label}${Number.isFinite(lastTurn) ? ` · снимок хода ${lastTurn}` : ''}`;
      const fmt = value => Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: 2});
      if (values.length < 2)
        return (
          `<div class="turn-spark"><small>` +
          `${caption}` +
          `</small><strong>` +
          `${values.length ? fmt(values[0]) : '—'}` +
          `${unit}` +
          `</strong><span class="hint">мало данных для графика</span></div>`
        );
      const width = 140,
        height = 34,
        min = Math.min(...values),
        max = Math.max(...values),
        span = max - min || 1;
      const points = values
        .map(
          (value, index) =>
            `${((index / (values.length - 1)) * width).toFixed(1)}` +
            `,` +
            `${(height - ((value - min) / span) * height).toFixed(1)}`,
        )
        .join(' ');
      const first = values[0],
        last = values[values.length - 1],
        change = last - first;
      return (
        `<div class="turn-spark"><small>` +
        `${caption}` +
        `</small><svg viewBox="0 0 ` +
        `${width}` +
        ` ` +
        `${height}` +
        `" width="` +
        `${width}` +
        `" height="` +
        `${height}` +
        `" aria-hidden="true"><polyline points="` +
        `${points}` +
        `" fill="none" stroke="currentColor" stroke-width="1.6"/></svg><strong>` +
        `${fmt(last)}` +
        `${unit}` +
        `</strong><span class="hint">` +
        `${change > 0 ? '+' : change < 0 ? '−' : ''}` +
        `${fmt(Math.abs(change))}` +
        `${unit}` +
        ` за ` +
        `${values.length}` +
        ` ход.</span></div>`
      );
    };
    const events = report?.events || {};
    const list = (items, render) =>
      items.length
        ? `<ul class="turn-report-list">${items.map(render).join('')}</ul>`
        : '<p class="hint">Событий этого типа нет.</p>';
    const reportHtml =
      `<div class="turn-report-body"><div class="turn-report-deltas"><div><small>Казна</` +
      `small><strong>` +
      `${deltaText(delta('treasury'), ' G')}` +
      `</strong></div><div><small>Престиж</small><strong>` +
      `${deltaText(delta('prestige'), ' ОП')}` +
      `</strong></div><div><small>Население</small><strong>` +
      `${deltaText(delta('population'))}` +
      `</strong></div><div><small>Развитие</small><strong>` +
      `${deltaText(delta('development'))}` +
      `</strong></div></div><h5>Колонизация</h5>` +
      `${list(
        events.colonization || [],
        item =>
          `<li>` +
          `${escape(item.province)}` +
          `: ` +
          `${item.success ? 'успех' : 'провал'}` +
          ` (итог ` +
          `${Number(item.result)}` +
          `)</li>`,
      )}` +
      `<h5>Завоевание</h5>` +
      `${list(
        events.conquest || [],
        item =>
          `<li>` +
          `${escape(item.province)}` +
          `: ` +
          `${item.success ? 'успех' : 'провал'}` +
          ` (итог ` +
          `${Number(item.result)}` +
          `)</li>`,
      )}` +
      `<h5>Религия</h5>` +
      `${list(
        events.religion || [],
        item =>
          `<li>` +
          `${escape(item.effect)}` +
          `: ` +
          `${Number(item.delta) > 0 ? '+' : ''}` +
          `${Number(item.delta)}` +
          `${item.province ? ` · ` + `${escape(item.province)}` : ''}` +
          `</li>`,
      )}` +
      `<h5>Приказы</h5>` +
      `${list(
        events.orders || [],
        item => `<li>` + `${(item.route || []).join(' → ')}` + ` · ` + `${escape(item.status)}` + `</li>`,
      )}` +
      `</div>`;
    host.innerHTML =
      `<section class="application-panel turn-limits"><h4>Лимиты хода</h4><div class="turn-` +
      `limits-grid">` +
      `${cell('Колонизации', data.colonization)}` +
      `${cell('Завоевания', data.conquest)}` +
      `</div><p class="hint">Ход ` +
      `${Number(data.turn)}` +
      ` · ` +
      `${Number(data.year)}` +
      ` год. Приказы передвижения ограничены отдельно для каждого формирования.</p><div ` +
      `class="turn-dynamics">` +
      `${spark('treasury', 'Казна', ' G')}` +
      `${spark('prestige', 'Престиж', ' ОП')}` +
      `${spark('population', 'Население')}` +
      `${spark('development', 'Развитие')}` +
      `</div><button type="button" class="turn-report-toggle">Итоги хода</button><div ` +
      `class="turn-report" hidden>` +
      `${report ? reportHtml : '<p class="hint">Отчёт появится после первого перехода хода.</p>'}` +
      `</div></section>`;
    const toggle = host.querySelector('.turn-report-toggle'),
      box = host.querySelector('.turn-report');
    if (toggle && box)
      toggle.addEventListener('click', () => {
        box.hidden = !box.hidden;
        toggle.textContent = box.hidden ? 'Итоги хода' : 'Скрыть итоги';
      });
  } catch (error) {
    host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

window.addEventListener('state:resources-changed', () => {
  document
    .querySelectorAll('[data-turn-limits][data-state-id]')
    .forEach(element => void renderTurnLimits(element, Number(element.dataset.stateId)));
});

export async function renderStateJournal(host, stateId) {
  if (!host) return;
  try {
    const journal = await stateJournalApi('snapshot', stateId);
    if (!host.isConnected) return;
    const field = (kind, title, value, editable) =>
      `<section class="application-panel state-journal-card"><h4>` +
      `${title}` +
      `</h4><form data-journal-kind="` +
      `${kind}` +
      `"><textarea name="note" rows="16" maxlength="30000" ` +
      `${editable ? '' : 'readonly'}` +
      `>` +
      `${escape(value || '')}` +
      `</textarea>` +
      `${editable ? '<button type="submit">Сохранить</button>' : ''}` +
      `<p class="form-message" role="status"></p></form></section>`;
    host.innerHTML =
      `<div class="state-journal-grid">` +
      `${field('player', 'Заметки игрока', journal.player_note, journal.can_edit_player)}` +
      `${field('admin', 'Заметки администратора', journal.admin_note, journal.can_edit_admin)}` +
      `</div>`;
    host.querySelectorAll('form[data-journal-kind]').forEach(
      form =>
        (form.onsubmit = async event => {
          event.preventDefault();
          const button = form.querySelector('[type="submit"]');
          if (!button) return;
          button.disabled = true;
          const status = form.querySelector('[role="status"]');
          try {
            await stateJournalApi(
              form.dataset.journalKind === 'admin' ? 'save_admin' : 'save_player',
              stateId,
              form.elements.note.value,
            );
            status.textContent = 'Сохранено.';
          } catch (error) {
            status.textContent = error.message;
          } finally {
            button.disabled = false;
          }
        }),
    );
  } catch (error) {
    if (host.isConnected) host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderColonizationMissions(host, stateId) {
  if (!host) return;
  try {
    const data = await colonizationApi('snapshot', stateId);
    if (!host.isConnected) return;
    const missions = data.missions || [];
    const rows = missions
      .map(
        m =>
          `<tr><td>` +
          `${escape(m.province_name)}` +
          `</td><td>` +
          `${m.sea ? 'Морская' : 'Сухопутная'}` +
          `</td><td>` +
          `${Number(m.elapsed_turns)}` +
          `/` +
          `${Number(m.elapsed_turns) + Math.max(0, Number(m.turns_remaining))}` +
          `</td><td>` +
          `${Math.max(0, Number(m.turns_remaining))}` +
          `</td><td>` +
          `${Number(m.recruits_reserved).toLocaleString('ru-RU')}` +
          `</td><td>` +
          `${Number(m.upkeep_paid).toLocaleString('ru-RU')}` +
          ` G</td><td>` +
          `${
            m.sea
              ? (m.route || [])
                  .map(id => escape(ui.allProvinces.find(p => Number(p.id) === Number(id))?.name || id))
                  .join(' → ') || '—'
              : '—'
          }` +
          `</td></tr>`,
      )
      .join('');
    const panel = document.createElement('section');
    panel.className = 'application-panel colonization-missions';
    panel.innerHTML =
      `<h4>Колонизация</h4><p class="hint">Попыток в этом ходу: ` +
      `${Number(data.attempts_this_turn || 0)}` +
      `/2. При нехватке средств на очередное содержание миссия срывается и провинция ` +
      `остаётся нейтральной.</p><div class="table-scroll"><table class="state-data-table">` +
      `<thead><tr><th>Провинция</th><th>Тип миссии</th><th>Ход</th><th>Осталось ходов</th>` +
      `<th>Рекруты</th><th>Содержание уплачено</th><th>Морской маршрут</th></tr></thead>` +
      `<tbody>` +
      `${rows || '<tr><td colspan="7" class="hint">Активных колоний нет.</td></tr>'}` +
      `</tbody></table></div>`;
    host.append(panel);
  } catch (error) {
    if (host.isConnected) {
      const p = document.createElement('p');
      p.className = 'form-message';
      p.textContent = `Не удалось загрузить колонии: ${error.message}`;
      host.append(p);
    }
  }
}

export function bindStateEmblem(host, state, isAdmin) {
  const image = host.querySelector('[data-state-emblem]');
  const placeholder = host.querySelector('[data-emblem-placeholder]');
  const menu = host.querySelector('[data-emblem-menu]');
  const deleteButton = host.querySelector('[data-emblem-delete]');
  const toggle = host.querySelector('[data-emblem-toggle]');
  const fileInput = host.querySelector('[data-emblem-file]');
  const setImage = data => {
    if (!image) return;
    image.hidden = !data;
    image.src = data || '';
    placeholder.hidden = Boolean(data);
    if (deleteButton) deleteButton.hidden = !data;
  };
  image?.addEventListener('error', () => setImage(null));
  api(`state-emblem/${state.id}`)
    .then(result => {
      if (host.isConnected) setImage(result.emblem_url);
    })
    .catch(error => showStatus(`Не удалось загрузить символику: ${error.message}`, 4500));
  if (!isAdmin) return;
  toggle.addEventListener('click', () => {
    menu.hidden = !menu.hidden;
  });
  menu.querySelector('[data-emblem-change]').addEventListener('click', () => fileInput.click());
  fileInput.addEventListener('change', async event => {
    const file = event.target.files?.[0];
    if (!file) return;
    if (file.size > 2 * 1024 * 1024) {
      showStatus('Изображение символики должно быть не больше 2 МБ', 4000);
      fileInput.value = '';
      return;
    }
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) {
      showStatus('Допустимы только JPG, JPEG, PNG или WebP', 4000);
      fileInput.value = '';
      return;
    }
    try {
      const image_data = await readImageData(file);
      await api(`admin/state-emblem/${state.id}`, {method: 'POST', body: JSON.stringify({image_data})});
      setImage(image_data);
      menu.hidden = true;
      showStatus('Символика государства обновлена', 3000);
    } catch (error) {
      showStatus(error.message, 5000);
    } finally {
      fileInput.value = '';
    }
  });
  deleteButton.addEventListener('click', async () => {
    try {
      await api(`admin/state-emblem/${state.id}`, {method: 'POST', body: JSON.stringify({image_data: null})});
      setImage(null);
      menu.hidden = true;
      showStatus('Символика государства удалена', 3000);
    } catch (error) {
      showStatus(error.message, 5000);
    }
  });
}

export async function renderStateRatings(host) {
  if (!host) return;
  try {
    const data = await stateRankingsApi();
    const order = [
      'income',
      'prestige',
      'taxes',
      'production',
      'trade',
      'development',
      'recruits',
      'army',
      'population',
    ];
    const present = order.filter(key => data[key]);
    const tabs = present
      .map(
        (key, index) =>
          `<button type="button" role="tab" data-rating-tab="` +
          `${key}` +
          `" aria-selected="` +
          `${index === 0}` +
          `">` +
          `${escape(data[key].title || key)}` +
          `</button>`,
      )
      .join('');
    const panels = present
      .map((key, index) => {
        const rows = data[key].rows || [];
        return (
          `<section data-rating-panel="` +
          `${key}` +
          `" ` +
          `${index ? 'hidden' : ''}` +
          `><div class="table-scroll"><table class="state-data-table"><thead><tr><th>Место</th>` +
          `<th>Государство</th><th>Игрок</th></tr></thead><tbody>` +
          `${
            rows.length
              ? rows
                  .map(
                    row =>
                      `<tr><td>` +
                      `${Number(row.rank)}` +
                      `</td><td>` +
                      `${escape(row.state_name)}` +
                      `</td><td>` +
                      `${escape(row.player || '—')}` +
                      `</td></tr>`,
                  )
                  .join('')
              : '<tr><td colspan="3" class="hint">Нет данных.</td></tr>'
          }` +
          `</tbody></table></div></section>`
        );
      })
      .join('');
    host.innerHTML = `<div class="trade-subtabs" role="tablist" aria-label="Рейтинги">${tabs}</div>${panels}`;
    host.querySelectorAll('[data-rating-tab]').forEach(
      button =>
        (button.onclick = () => {
          host
            .querySelectorAll('[data-rating-tab]')
            .forEach(item => item.setAttribute('aria-selected', String(item === button)));
          host.querySelectorAll('[data-rating-panel]').forEach(panel => {
            panel.hidden = panel.dataset.ratingPanel !== button.dataset.ratingTab;
          });
        }),
    );
  } catch (error) {
    host.innerHTML = `<p class="hint">${escape(error.message)}</p>`;
  }
}
