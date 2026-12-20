// Мастерская: игроки, судьи, назначения, анкеты и настройки регистрации.
import {judgeAssignmentsApi, judgeStateStatisticsApi} from './supabase-api.js?v=population-losses-modular-20261220';
import {api, emit, escape, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export async function renderJudgeStatistics(panel) {
  const number = value => Number(value || 0).toLocaleString('ru-RU', {maximumFractionDigits: 2});
  try {
    const states = await judgeStateStatisticsApi();
    if (!panel.isConnected) return;
    panel.innerHTML =
      `<h3>Государства назначенных игроков</h3>` +
      `${
        states
          .map(
            s =>
              `<details><summary>` +
              `${escape(s.name)}` +
              `</summary><p>Казна: ` +
              `${number(s.treasury)}` +
              ` G · Престиж: ` +
              `${number(s.prestige)}` +
              ` ОП · Рекруты: ` +
              `${number(s.recruits)}` +
              `</p><p>Коррупция: ` +
              `${number(Number(s.corruption) * 100)}` +
              `% · Преступность: ` +
              `${number(Number(s.crime) * 100)}` +
              `% · Стабильность: ` +
              `${number(Number(s.indicators?.stability || 0) * 100)}` +
              `%</p><p>Население: ` +
              `${number(s.indicators?.population)}` +
              ` · Прирост населения: ` +
              `${number(s.indicators?.population_growth)}` +
              ` / ход · Развитие: ` +
              `${number(s.indicators?.total_development)}` +
              ` / ` +
              `${number(s.indicators?.development_limit)}` +
              `</p><p>Прирост рекрутов: ` +
              `${number(s.indicators?.recruit_growth)}` +
              ` / ход · Лимит рекрутов: ` +
              `${number(s.indicators?.recruit_limit)}` +
              ` · Урбанизация: ` +
              `${number(Number(s.indicators?.urbanization || 0) * 100)}` +
              `%</p><div class="table-scroll"><table class="state-data-table"><thead><tr><th>` +
              `Провинция</th><th>Тип</th><th>Население</th><th>Развитие</th></tr></thead><tbody>` +
              `${s.provinces
                .map(
                  p =>
                    `<tr><td>` +
                    `${escape(p.name)}` +
                    `</td><td>` +
                    `${escape(p.type)}` +
                    `</td><td>` +
                    `${number(p.population)}` +
                    `</td><td>` +
                    `${number(p.development)}` +
                    `</td></tr>`,
                )
                .join('')}` +
              `</tbody></table></div></details>`,
          )
          .join('') || '<p class="hint">Нет назначенных государств.</p>'
      }`;
  } catch (error) {
    if (panel.isConnected) panel.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}

// Единственное место удаления государства: Мастерская → Игроки. Подтверждение
// и последствия те же, что были у кнопки в разделе «Государства».
export function masterDeleteStateButton(state) {
  return (
    `<button type="button" class="master-delete-state" data-master-delete-state="` +
    `${Number(state.id)}` +
    `" data-state-name="` +
    `${escape(state.name)}` +
    `" aria-label="Удалить государство «` +
    `${escape(state.name)}` +
    `»">Удалить государство</button>`
  );
}

export async function deleteStateFromMaster(button, refresh) {
  const stateId = Number(button.dataset.masterDeleteState),
    stateName = button.dataset.stateName || '';
  if (!stateId) return false;
  if (
    !confirm(
      `Удалить государство «` +
        `${stateName}` +
        `»? Его провинции станут нейтральными, назначения игрокам удалятся, маркеры ` +
        `останутся без государства.`,
    )
  )
    return false;
  button.disabled = true;
  try {
    await api(`admin/states/${stateId}`, {method: 'DELETE', body: '{}'});
    ui.stateRows = ui.stateRows.filter(row => Number(row.id) !== stateId);
    ui.categories = ui.categories.filter(c => !(c.layer === 'states' && Number(c.id) === stateId));
    if (Number(ui.lastAdminStateId) === stateId) ui.lastAdminStateId = null;
    ui.retroShellStateRows = null;
    emit('map:refresh');
    showStatus(`Государство «${stateName}» удалено`, 3500);
    refresh?.();
    return true;
  } catch (error) {
    button.disabled = false;
    showStatus(error.message, 5000);
    return false;
  }
}

export async function renderAdminUsers(panel, snapshot, refresh) {
  try {
    const data = await (snapshot || judgeAssignmentsApi('snapshot'));
    if (!panel.isConnected) return;
    const rows = data.users || [];
    const body = rows
      .map(user => {
        const states = user.states || [],
          role = user.role === 'admin' ? 'Администратор' : 'Игрок';
        if (!states.length)
          return (
            `<tr><td>` +
            `${escape(user.nickname)}` +
            `</td><td>` +
            `${role}` +
            `</td><td class="hint">Не закреплено</td><td class="hint">—</td></tr>`
          );
        return states
          .map(
            (state, index) =>
              `<tr>` +
              `${
                index
                  ? ''
                  : `<td rowspan="` +
                    `${states.length}` +
                    `">` +
                    `${escape(user.nickname)}` +
                    `</td><td rowspan="` +
                    `${states.length}` +
                    `">` +
                    `${role}` +
                    `</td>`
              }` +
              `<td>` +
              `${escape(state.name)}` +
              `</td><td>` +
              `${masterDeleteStateButton(state)}` +
              `</td></tr>`,
          )
          .join('');
      })
      .join('');
    panel.innerHTML =
      `<h3>Пользователи и государства</h3><p class="hint">Удаление государства освобождает ` +
      `его провинции и снимает назначения игроков.</p><div class="table-scroll"><table ` +
      `class="state-data-table"><thead><tr><th>Пользователь</th><th>Роль</th><th>` +
      `Государство</th><th>Действие</th></tr></thead><tbody>` +
      `${body || '<tr><td colspan="4">Пользователей пока нет.</td></tr>'}` +
      `</tbody></table></div>`;
    panel
      .querySelectorAll('[data-master-delete-state]')
      .forEach(button => (button.onclick = () => void deleteStateFromMaster(button, refresh)));
  } catch (error) {
    if (panel.isConnected)
      panel.innerHTML = `<h3>Пользователи и государства</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderUnownedStates(panel, refresh) {
  if (!panel) return;
  try {
    const rows = ((await api('admin/states')) || []).filter(row => !(row.players || []).length);
    if (!panel.isConnected) return;
    if (!rows.length) {
      panel.innerHTML =
        '<h3>Государства без игрока</h3><p class="hint">Все государства распределены между игроками.</p>';
      return;
    }
    panel.innerHTML =
      `<h3>Государства без игрока</h3><p class="hint">NPC и государства без владельца. ` +
      `Государства игроков удаляются в таблице выше.</p><div class="table-scroll"><table ` +
      `class="state-data-table"><thead><tr><th>Государство</th><th>Тип</th><th>Провинций</` +
      `th><th>Действие</th></tr></thead><tbody>` +
      `${rows
        .map(
          row =>
            `<tr><td>` +
            `${escape(row.name)}` +
            `</td><td>` +
            `${row.is_npc ? 'NPC' : 'Без владельца'}` +
            `</td><td>` +
            `${Number(row.province_count || 0).toLocaleString('ru-RU')}` +
            `</td><td>` +
            `${masterDeleteStateButton(row)}` +
            `</td></tr>`,
        )
        .join('')}` +
      `</tbody></table></div>`;
    panel
      .querySelectorAll('[data-master-delete-state]')
      .forEach(button => (button.onclick = () => void deleteStateFromMaster(button, refresh)));
  } catch (error) {
    if (panel.isConnected)
      panel.innerHTML = `<h3>Государства без игрока</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderJudgeAssignments(panel, snapshot = null) {
  try {
    const data = await (snapshot || judgeAssignmentsApi('snapshot'));
    if (!panel.isConnected) return;
    const choices = (data.players || [])
      .map(p => `<option value="${Number(p.id)}">${escape(p.nickname)}</option>`)
      .join('');
    panel.innerHTML =
      `<h3>Судьи</h3><p class="hint">Назначение сохраняется за игроком при смене ` +
      `государства. Судья может работать только с назначенными игроками.</p><form ` +
      `class="inline-actions"><label>Судья <select name="judge_id" required>` +
      `${choices}` +
      `</select></label><label>Игрок <select name="player_id" required>` +
      `${choices}` +
      `</select></label><button type="submit">Назначить</button><span class="form-message" ` +
      `role="status"></span></form><div class="table-scroll"><table class="state-data-` +
      `table"><thead><tr><th>Судья</th><th>Игрок</th><th></th></tr></thead><tbody>` +
      `${
        (data.assignments || [])
          .map(
            a =>
              `<tr><td>` +
              `${escape(a.judge)}` +
              `</td><td>` +
              `${escape(a.player)}` +
              `</td><td><button type="button" data-judge="` +
              `${Number(a.judge_id)}` +
              `" data-player="` +
              `${Number(a.player_id)}` +
              `">Убрать</button></td></tr>`,
          )
          .join('') || '<tr><td colspan="3">Назначений нет.</td></tr>'
      }` +
      `</tbody></table></div>`;
    const form = panel.querySelector('form');
    form.onsubmit = async event => {
      event.preventDefault();
      const button = form.querySelector('button');
      button.disabled = true;
      try {
        await judgeAssignmentsApi('assign', {
          judge_id: Number(form.elements.judge_id.value),
          player_id: Number(form.elements.player_id.value),
        });
        await renderJudgeAssignments(panel);
      } catch (error) {
        form.querySelector('[role=status]').textContent = error.message;
        button.disabled = false;
      }
    };
    panel.querySelectorAll('[data-judge]').forEach(
      button =>
        (button.onclick = async () => {
          button.disabled = true;
          try {
            await judgeAssignmentsApi('remove', {
              judge_id: Number(button.dataset.judge),
              player_id: Number(button.dataset.player),
            });
            await renderJudgeAssignments(panel);
          } catch (error) {
            form.querySelector('[role=status]').textContent = error.message;
            button.disabled = false;
          }
        }),
    );
  } catch (error) {
    if (panel.isConnected) panel.innerHTML = `<h3>Судьи</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderRegistrationSettings(host) {
  if (!host) return;
  host.innerHTML = '<h3>Регистрация государства</h3><p class="hint">Загружаю настройки…</p>';
  try {
    const settings = await api('admin/registration/settings');
    if (!host.isConnected) return;
    host.innerHTML =
      `<h3>Регистрация государства</h3><p class="hint">Сколько провинций выбирает игрок ` +
      `при создании анкеты и с какими казной и престижем создаётся государство.</p><form ` +
      `id="registration-settings-form" class="stack"><div class="economy-config-grid">` +
      `<label class="field"><span>Провинций на старте</span><input name="province_limit" ` +
      `type="number" min="1" max="100" step="1" required value="` +
      `${Number(settings.province_limit)}` +
      `"></label><label class="field"><span>Стартовая казна, G</span><input ` +
      `name="treasury" type="number" min="0" step="1000" required value="` +
      `${Number(settings.treasury)}` +
      `"></label><label class="field"><span>Стартовый престиж, ОП</span><input ` +
      `name="prestige" type="number" min="0" step="1" required value="` +
      `${Number(settings.prestige)}` +
      `"></label></div><button class="primary" type="submit">Сохранить настройки</button>` +
      `<p class="form-message" role="status"></p></form>`;
    const form = host.querySelector('#registration-settings-form');
    form.onsubmit = async event => {
      event.preventDefault();
      const message = form.querySelector('[role="status"]'),
        button = form.querySelector('[type="submit"]');
      const province_limit = Number(form.elements.province_limit.value),
        treasury = Number(form.elements.treasury.value),
        prestige = Number(form.elements.prestige.value);
      button.disabled = true;
      message.textContent = '';
      try {
        const result = await api('admin/registration/settings', {
          method: 'PATCH',
          body: JSON.stringify({province_limit, treasury, prestige}),
        });
        ui.applicationSettings = {...ui.applicationSettings, ...result};
        ui.applicationSettingsLoaded = true;
        message.textContent = 'Настройки сохранены';
      } catch (error) {
        message.textContent = error.message;
      } finally {
        button.disabled = false;
      }
    };
  } catch (error) {
    host.innerHTML = `<h3>Регистрация государства</h3><p class="form-message">${escape(error.message)}</p>`;
  }
}

export async function renderAdminApplications(host) {
  host.innerHTML = '<p class="hint">Загружаю анкеты…</p>';
  try {
    const rows = await api('admin/applications');
    if (!host.isConnected) return;
    host.innerHTML =
      `<div class="application-review stack"><h3>Анкеты игроков</h3>` +
      `${
        rows.length
          ? rows
              .map(
                x =>
                  `<article class="application-panel"><h3>` +
                  `${escape(x.state_name)}` +
                  `</h3><p>Автор: ` +
                  `${escape(x.applicant_nickname)}` +
                  ` · ` +
                  `${escape(x.applicant_email)}` +
                  `</p><p>` +
                  `${escape(x.ruler_title)}` +
                  ` ` +
                  `${escape(x.ruler_name)}` +
                  ` · ` +
                  `${x.ruler_gender}` +
                  `, ` +
                  `${x.ruler_age}` +
                  ` лет</p><p>` +
                  `${Object.values(x.principles).map(escape).join(' · ')}` +
                  `</p><p>Столица: ` +
                  `${escape(x.capital_name)}` +
                  ` · провинция ` +
                  `${x.capital_province_id}` +
                  `</p><p>Территории: ` +
                  `${x.province_ids
                    .map(id => escape(ui.allProvinces.find(p => p.id === Number(id))?.name || `ID ` + `${id}`))
                    .join(', ')}` +
                  `</p><img class="application-emblem-preview" src="data:` +
                  `${x.emblem_type}` +
                  `;base64,` +
                  `${x.emblem_base64}` +
                  `" alt="Символика"><details><summary>История (` +
                  `${x.history.length}` +
                  ` символов)</summary><p>` +
                  `${escape(x.history)}` +
                  `</p></details><textarea data-reason="` +
                  `${x.id}` +
                  `" maxlength="1000" placeholder="Причина отказа" rows="2"></textarea><div ` +
                  `class="application-actions"><button class="primary" data-accept="` +
                  `${x.id}` +
                  `">Принять</button><button class="danger-button" data-reject="` +
                  `${x.id}` +
                  `">Отклонить</button></div></article>`,
              )
              .join('')
          : '<p class="hint">Нет заявок на рассмотрении.</p>'
      }` +
      `</div>`;
    host.querySelectorAll('[data-accept]').forEach(
      b =>
        (b.onclick = async () => {
          if (!confirm('Принять анкету и создать государство?')) return;
          b.disabled = true;
          try {
            await api(`admin/applications/${b.dataset.accept}`, {
              method: 'PATCH',
              body: JSON.stringify({status: 'Принято'}),
            });
            emit('map:refresh');
            showStatus('Государство создано', 3000);
            renderAdminApplications(host);
          } catch (e) {
            b.disabled = false;
            showStatus(e.message, 5000);
          }
        }),
    );
    host.querySelectorAll('[data-reject]').forEach(
      b =>
        (b.onclick = async () => {
          b.disabled = true;
          try {
            await api(`admin/applications/${b.dataset.reject}`, {
              method: 'PATCH',
              body: JSON.stringify({
                status: 'Отклонено',
                rejection_reason: host.querySelector(`[data-reason="${b.dataset.reject}"]`).value,
              }),
            });
            emit('map:refresh');
            showStatus('Анкета отклонена', 2500);
            renderAdminApplications(host);
          } catch (e) {
            b.disabled = false;
            showStatus(e.message, 5000);
          }
        }),
    );
  } catch (error) {
    host.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
  }
}
