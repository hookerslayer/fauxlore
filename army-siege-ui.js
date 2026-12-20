// Осада: панель активной осады и запуск новой из карточки маркера.
import {closeMarkerPopover} from './army-ui.js?v=population-losses-modular-20261220';
import {militaryApi} from './supabase-api.js?v=population-losses-modular-20261220';
import {api, escape, isAdmin, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export async function mountSiegePanel(content, marker) {
  if (!['fortress', 'capital', 'city'].includes(marker.type)) return;
  try {
    const list = await api('my/sieges');
    const siege = (list || []).find(
      row => Number(row.province_id) === Number(marker.province_id) && ['active', 'assault'].includes(row.status),
    );
    if (!siege) {
      if (lock?.locked && !isAdmin()) {
        const section = document.createElement('section');
        section.className = 'siege-panel';
        section.innerHTML = '<h3>Осада</h3><p class="hint">Осады временно отключены администратором.</p>';
        content.append(section);
        return;
      }
      const stateId = Number(isAdmin() ? ui.lastAdminStateId : ui.user?.state_ids?.[0]);
      if (!stateId) return;
      let availableFormations = (ui.visibleFormations || []).filter(
        f => Number(f.state_id) === stateId && f.active && f.domain === 'land',
      );
      if (!availableFormations.length) {
        try {
          const snapshot = await militaryApi('snapshot', stateId);
          availableFormations = (snapshot?.formations || []).filter(f => f.active && f.domain === 'land');
        } catch {}
      }
      const section = document.createElement('section');
      section.className = 'siege-panel';
      section.innerHTML =
        '<h3>Осада</h3><p class="hint">Активной осады нет.</p><label class="field"><span>' +
        'Месяц начала</span><select data-siege-month>' +
        Array.from(
          {length: 12},
          (_, i) =>
            `<option value="` +
            `${i + 1}` +
            `">` +
            `${
              [
                'Январь',
                'Февраль',
                'Март',
                'Апрель',
                'Май',
                'Июнь',
                'Июль',
                'Август',
                'Сентябрь',
                'Октябрь',
                'Ноябрь',
                'Декабрь',
              ][i]
            }` +
            `</option>`,
        ).join('') +
        ('</select></label><label class="field"><span>Выделить ОП</span><input data-siege-' +
          'prestige type="number" min="0" step="1" value="0"></label><label class="field">' +
          '<span>Выделить золото, G</span><input data-siege-gold type="number" min="0" ' +
          'step="1" value="0"></label>');
      const formationLabel = document.createElement('label');
      formationLabel.className = 'field';
      formationLabel.innerHTML = '<span>Формирования</span>';
      const formationSelect = document.createElement('select');
      formationSelect.multiple = true;
      formationSelect.dataset.siegeFormations = '';
      formationSelect.size = Math.min(5, Math.max(2, availableFormations.length));
      if (availableFormations.length) {
        for (const formation of availableFormations) {
          const option = document.createElement('option');
          option.value = String(Number(formation.id));
          option.textContent = `${formation.name} · ${formation.province_id}`;
          formationSelect.append(option);
        }
      } else {
        const option = document.createElement('option');
        option.disabled = true;
        option.textContent = 'Нет доступных сухопутных формирований';
        formationSelect.append(option);
        const hint = document.createElement('p');
        hint.className = 'hint';
        hint.textContent = 'Сформируйте сухопутную армию в своей провинции, затем обновите карточку.';
        formationLabel.append(hint);
      }
      formationLabel.append(formationSelect);
      section.insertBefore(formationLabel, section.querySelector('[data-siege-prestige]').closest('label'));
      const start = document.createElement('button');
      start.type = 'button';
      start.textContent = 'Начать осаду';
      start.onclick = async () => {
        start.disabled = true;
        try {
          const formation_ids = [...formationSelect.selectedOptions].map(option => Number(option.value));
          if (!formation_ids.length) {
            showStatus('Выберите хотя бы одно формирование', 4000);
            start.disabled = false;
            return;
          }
          const created = await api('my/sieges', {
            method: 'POST',
            body: JSON.stringify({
              province_id: Number(marker.province_id),
              marker_id: Number(marker.id),
              attacker_state_id: stateId,
              start_month: Number(section.querySelector('[data-siege-month]')?.value) || 1,
              formation_ids,
            }),
          });
          const prestige = Number(section.querySelector('[data-siege-prestige]')?.value) || 0,
            gold = Number(section.querySelector('[data-siege-gold]')?.value) || 0;
          if (prestige > 0 || gold > 0)
            await api(`my/sieges/${Number(created.id)}/fund`, {method: 'POST', body: JSON.stringify({prestige, gold})});
          showStatus('Осада начата', 3000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 5000);
          start.disabled = false;
        }
      };
      section.append(start);
      content.append(section);
      return;
    }
    const side = ui.user?.state_ids?.includes(Number(siege.attacker_state_id)) ? 'attacker' : 'defender';
    const section = document.createElement('section');
    section.className = 'siege-panel';
    section.innerHTML =
      `<h3>Осада · год ` +
      `${Number(siege.siege_year || 1)}` +
      `, месяц ` +
      `${Number(siege.month_index)}` +
      `/12</h3><p>БД: ` +
      `${Number(siege.attack_morale).toFixed(1)}` +
      `% атака / ` +
      `${Number(siege.defense_morale).toFixed(1)}` +
      `% защита</p><p>Снабжение: ` +
      `${Number(siege.attack_supply).toFixed(1)}` +
      `% / ` +
      `${Number(siege.defense_supply).toFixed(1)}` +
      `%</p><p>Бреши: ` +
      `${Number(siege.breaches)}` +
      ` · Ворота: ` +
      `${siege.gates_broken ? 'пробиты' : 'целы'}` +
      `</p><p>Действия: атака ` +
      `${Number(siege.attacker_actions_left ?? 1)}` +
      ` / защита ` +
      `${Number(siege.defender_actions_left ?? 1)}` +
      `</p><p>Резерв: ` +
      `${Number(siege.reserved_prestige || 0)}` +
      ` ОП, ` +
      `${Number(siege.reserved_gold || 0)}` +
      ` G · израсходовано ` +
      `${Number(siege.spent_prestige || 0)}` +
      ` ОП / ` +
      `${Number(siege.spent_gold || 0)}` +
      ` G</p><p>Климат: ` +
      `${escape(siege.climate || '—')}` +
      ` · старт: месяц ` +
      `${Number(siege.start_month || 1)}` +
      `</p><p>Снаряжение: ` +
      `${
        (siege.equipment || [])
          .map(
            row =>
              `${
                {
                  ladders: 'лестницы',
                  mantlets: 'мантелеты',
                  ram: 'таран',
                  trebuchet: 'требушет',
                  culverin: 'кулеврина',
                  bombard: 'бомбарда',
                }[row.kind] || row.kind
              }` +
              ` × ` +
              `${Number(row.quantity)}`,
          )
          .join(', ') || 'нет'
      }` +
      `</p>`;
    if (siege.status === 'active') {
      const select = document.createElement('select');
      select.dataset.siegeAction = '';
      const actions =
        side === 'attacker'
          ? [
              'Укрепить лагерь',
              'Закопать ров',
              'Пробить брешь',
              'Выбить ворота',
              'Начать подкоп',
              'Зажечь стены',
              'Отравить источники воды',
              'Ограбить местных',
              'Выжигание окрестностей',
              'Децимация',
              'Заразить крепость',
              'Санитарные меры',
              'Починить осадные орудия',
              'Расплавить стену фаерболами',
            ]
          : ['Совершить вылазку', 'Ночная вылазка', 'Контрподкоп', 'Усилить оборону'];
      for (const action of actions) {
        const option = document.createElement('option');
        option.value = action;
        option.textContent = action;
        select.append(option);
      }
      const send = document.createElement('button');
      send.type = 'button';
      send.textContent = 'Сохранить действие';
      send.onclick = async () => {
        send.disabled = true;
        try {
          await api(`my/sieges/${Number(siege.id)}/action`, {
            method: 'POST',
            body: JSON.stringify({side, action: select.value}),
          });
          showStatus('Действие сохранено', 3000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 5000);
          send.disabled = false;
        }
      };
      section.append(select, send);
    }
    if (isAdmin() && siege.status === 'active') {
      const approve = document.createElement('button');
      approve.type = 'button';
      approve.textContent = 'Утвердить месяц';
      approve.onclick = async () => {
        approve.disabled = true;
        try {
          const updated = await api(`admin/sieges/${Number(siege.id)}/approve`, {method: 'POST', body: '{}'});
          showStatus(`Ход утверждён: ${updated.status || ''}`, 4000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 6000);
          approve.disabled = false;
        }
      };
      section.append(approve);
    }
    if (siege.status === 'active' && (isAdmin() || side === 'attacker') && Number(siege.assault_stage || 0) < 3) {
      const step = Number(siege.assault_stage || 0) + 1;
      const stage = document.createElement('button');
      stage.type = 'button';
      stage.textContent = `Штурм: этап ${step}`;
      stage.onclick = async () => {
        stage.disabled = true;
        try {
          const updated = await api(`my/sieges/${Number(siege.id)}/assault-step`, {
            method: 'POST',
            body: JSON.stringify({stage: step}),
          });
          showStatus(updated.status === 'captured' ? 'Крепость взята' : `Этап ${step} завершён`, 4000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 6000);
          stage.disabled = false;
        }
      };
      section.append(stage);
    }
    if (siege.status === 'active' && (isAdmin() || side === 'attacker')) {
      const buy = document.createElement('div');
      buy.className = 'siege-buy';
      buy.innerHTML =
        '<select data-siege-equip><option value="ladders">Лестницы — 800 G</option><option ' +
        'value="mantlets">Мантелеты — 800 G</option><option value="ram">Таран — 1500 G</' +
        'option><option value="trebuchet">Требушет — 2500 G</option><option value="culverin">' +
        'Кулеврина — 1500 G</option><option value="bombard">Бомбарда — 3000 G</option></' +
        'select><input data-siege-equip-qty type="number" min="1" step="1" value="1"><button ' +
        'type="button">Купить снаряжение</button>';
      buy.querySelector('button').onclick = async () => {
        const button = buy.querySelector('button');
        button.disabled = true;
        try {
          await api(`my/sieges/${Number(siege.id)}/equipment`, {
            method: 'POST',
            body: JSON.stringify({
              kind: buy.querySelector('[data-siege-equip]').value,
              quantity: Number(buy.querySelector('[data-siege-equip-qty]').value) || 1,
            }),
          });
          showStatus('Снаряжение куплено', 3000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 5000);
          button.disabled = false;
        }
      };
      section.append(buy);
    }
    if (isAdmin()) {
      const eng = document.createElement('div');
      eng.className = 'siege-buy';
      eng.innerHTML =
        `<label>Орудия защиты <input data-siege-def-eng type="number" min="0" step="1" ` +
        `value="` +
        `${Number(siege.defender_engines || 0)}` +
        `"></label><button type="button">Сохранить орудия</button>`;
      eng.querySelector('button').onclick = async () => {
        const button = eng.querySelector('button');
        button.disabled = true;
        try {
          await api(`admin/sieges/${Number(siege.id)}/engines`, {
            method: 'POST',
            body: JSON.stringify({quantity: Number(eng.querySelector('[data-siege-def-eng]').value) || 0}),
          });
          showStatus('Орудия защиты сохранены', 3000);
          closeMarkerPopover();
        } catch (error) {
          showStatus(error.message, 5000);
          button.disabled = false;
        }
      };
      section.append(eng);
    }
    const log = document.createElement('div');
    log.className = 'siege-log';
    for (const entry of (siege.log || []).slice(-8)) {
      const row = document.createElement('p');
      row.textContent = `М${entry.month_index}: ${entry.message}`;
      log.append(row);
    }
    section.append(log);
    if (siege.casualties?.length) {
      const losses = document.createElement('div');
      losses.className = 'siege-log';
      const heading = document.createElement('strong');
      heading.textContent = 'Потери';
      losses.append(heading);
      for (const row of siege.casualties) {
        const item = document.createElement('p');
        item.textContent =
          `${row.side === 'attacker' ? 'Атака' : 'Защита'}` +
          `${row.stage ? ` · этап ` + `${row.stage}` : ''}` +
          `: ` +
          `${row.unit_name}` +
          ` — ` +
          `${Number(row.lost)}` +
          ` из ` +
          `${Number(row.quantity)}`;
        losses.append(item);
      }
      section.append(losses);
    }
    content.append(section);
  } catch {}
}
