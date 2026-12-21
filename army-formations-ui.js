// Армия на карте: выбор формирования, сведения о нём и построение маршрута движения.
import {militaryApi, militaryOrderApi, militarySplitApi} from './supabase-api.js?v=battle-icon-expiry-20261221';
import {emit, escape, showStatus, ui} from './ui-core.js?v=battle-icon-expiry-20261221';
import {openExhaustionHistory} from './army-exhaustion-ui.js?v=battle-icon-expiry-20261221';

export function closeMilitaryMapPopover() {
  ui.militaryMapPopover?.remove();
  ui.militaryMapPopover = null;
}

window.addEventListener('map:close-military-popup', closeMilitaryMapPopover);

window.addEventListener('map:military-choose', event => {
  closeMilitaryMapPopover();
  const {items = [], screenX, screenY} = event.detail || {};
  if (!items.length) return;
  const box = document.createElement('section');
  box.className = 'surface military-map-popover';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', 'Выберите формирование');
  const header = document.createElement('header'),
    heading = document.createElement('h2'),
    close = document.createElement('button');
  heading.textContent = 'Выберите формирование';
  close.type = 'button';
  close.className = 'icon-button';
  close.setAttribute('aria-label', 'Закрыть');
  close.textContent = '×';
  close.onclick = closeMilitaryMapPopover;
  header.append(heading, close);
  box.append(header);
  const body = document.createElement('div');
  body.className = 'military-map-popover-content';
  for (const item of items) {
    const button = document.createElement('button');
    button.type = 'button';
    const name = String(item.name || item.province_name || 'Без названия');
    button.textContent =
      `${item.token_type === 'fleet' ? '⚓' : item.token_type === 'garrison' ? '◆' : '⚔'}` +
      ` ` +
      `${name.length > 20 ? name.slice(0, 20) + '…' : name}` +
      ` · ` +
      `${item.state_name || 'Государство не указано'}`;
    button.onclick = () =>
      window.dispatchEvent(new CustomEvent('map:military-selected', {detail: {...item, screenX, screenY}}));
    body.append(button);
  }
  box.append(body);
  document.body.append(box);
  if (matchMedia('(max-width:767px)').matches) {
    box.style.left = '8px';
    box.style.right = '8px';
    box.style.bottom = '8px';
  } else {
    const rect = box.getBoundingClientRect();
    box.style.left = `${Math.max(8, Math.min(innerWidth - rect.width - 8, Number(screenX) + 12))}px`;
    box.style.top = `${Math.max(8, Math.min(innerHeight - rect.height - 8, Number(screenY) + 12))}px`;
  }
  ui.militaryMapPopover = box;
});

window.addEventListener('map:military-selected', event => {
  closeMilitaryMapPopover();
  const item = event.detail;
  if (!item) return;
  const battle = !['construction','garrison'].includes(item.token_type)
    ? (ui.visibleBattles || []).find(
        entry =>
          ['pending','needs_admin'].includes(entry.status) &&
          (entry.participant_formation_ids || []).map(Number).includes(Number(item.id)),
      )
    : null;
  const construction = item.token_type === 'construction',
    garrison = item.token_type === 'garrison',
    fleet = item.token_type === 'fleet',
    title = construction
      ? `${item.name} строится · ${item.province_name}`
      : garrison
        ? `Гарнизон · ${item.province_name}`
        : `${fleet ? 'Флотилия' : 'Армия'} · ${item.name || 'Без названия'}`;
  const box = document.createElement('section');
  box.className = 'surface military-map-popover';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', construction ? 'Строительство объекта' : 'Сведения о военном формировании');
  const header = document.createElement('header'),
    heading = document.createElement('h2');
  heading.textContent = title;
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'icon-button';
  close.setAttribute('aria-label', 'Закрыть');
  close.textContent = '×';
  close.onclick = closeMilitaryMapPopover;
  header.append(heading, close);
  box.append(header);
  const body = document.createElement('div');
  body.className = 'military-map-popover-content';
  const owner = document.createElement('p');
  owner.className = 'military-map-owner';
  const swatch = document.createElement('i');
  swatch.className = 'legend-swatch';
  swatch.style.background = /^#[0-9a-f]{6}$/i.test(item.state_color) ? item.state_color : '#78806f';
  const stateName = document.createElement('strong');
  stateName.textContent = item.state_name || 'Государство не указано';
  owner.append(swatch, stateName);
  body.append(owner);
  if (battle) {
    const notice = document.createElement('p');
    notice.className = 'battle-freeze-notice';
    notice.innerHTML =
      `Формирование участвует в бою за ${escape(battle.province_name || 'провинцию')}. ` +
      `Приказы недоступны до расчёта в конце хода.`;
    const open = document.createElement('button');
    open.type = 'button';
    open.textContent = 'Открыть бой';
    open.onclick = () => {
      closeMilitaryMapPopover();
      window.dispatchEvent(
        new CustomEvent('ui:open-battle', {detail: {battleId: Number(battle.id), stateId: Number(item.state_id)}}),
      );
    };
    notice.append(' ', open);
    body.append(notice);
  }
  if (construction) {
    const status = document.createElement('p');
    status.textContent =
      `Объект находится в стадии строительства. Осталось ходов: ` + `${Number(item.turns_remaining || 0)}` + `.`;
    body.append(status);
  } else {
    if (garrison) {
      const fort =
        ['Нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'][Number(item.fort_level) || 0] || 'Укрепление';
      const wall = ['Нет', 'Стены I', 'Стены II', 'Стены III'][Number(item.wall_level) || 0] || 'Стены';
      const structures = document.createElement('p');
      structures.textContent = `Укрепления: ${fort}${wall === 'Нет' ? '' : ` · ${wall}`}`;
      body.append(structures);
    } else if (item.leader_name) {
      const commander = document.createElement('p');
      commander.textContent = `${fleet ? 'Адмирал' : 'Генерал'}: ${item.leader_name}`;
      body.append(commander);
    }
    const units = item.units || [];
    if (units.length) {
      const list = document.createElement('ul');
      for (const unit of units) {
        const row = document.createElement('li');
        row.textContent = `${unit.name} × ${Number(unit.quantity || 0).toLocaleString('ru-RU')}`;
        list.append(row);
      }
      body.append(list);
    } else {
      const empty = document.createElement('p');
      empty.className = 'hint';
      empty.textContent = 'Состав не указан.';
      body.append(empty);
    }
    const total = document.createElement('p');
    total.className = 'military-map-total';
    total.textContent =
      `Всего: ` +
      `${Number(item.total_quantity || units.reduce((sum, unit) => sum + Number(unit.quantity || 0), 0)).toLocaleString(
        'ru-RU',
      )}`;
    body.append(total);
    if (
      !garrison &&
      ui.user &&
      (ui.user.role === 'admin' || ui.user.state_ids?.map(Number).includes(Number(item.state_id)))
    ) {
      const actions = document.createElement('div');
      actions.className = 'military-map-actions';
      const history = document.createElement('button');
      history.type = 'button';
      history.textContent = 'История потерь';
      history.onclick = () => { void openExhaustionHistory(Number(item.id), item.name || ''); };
      actions.append(history);
      const move = document.createElement('button');
      move.type = 'button';
      move.textContent = fleet ? 'Задать морской маршрут' : 'Задать движение';
      move.onclick = () => {
        emit('map:movement-start', item);
        closeMilitaryMapPopover();
      };
      actions.append(move);
      if (item.pending_order) {
        move.disabled = true;
        const pending = document.createElement('p');
        pending.className = 'hint';
        pending.textContent = 'Приказ ожидает решения администратора.';
        actions.append(pending);
        const cancel = document.createElement('button');
        cancel.type = 'button';
        cancel.textContent = 'Отменить приказ';
        cancel.onclick = async () => {
          cancel.disabled = true;
          try {
            await militaryOrderApi('cancel', null, {order_id: Number(item.pending_order.id)});
            closeMilitaryMapPopover();
            emit('map:refresh');
          } catch (error) {
            cancel.disabled = false;
            showStatus(error.message, 5000);
          }
        };
        actions.append(cancel);
      }
      const place = document.createElement('button');
      place.type = 'button';
      place.textContent = 'Переместить фишку';
      place.onclick = () => {
        emit('map:chip-place', item);
        closeMilitaryMapPopover();
      };
      actions.append(place);
      const peers = ui.visibleFormations.filter(
        other =>
          Number(other.id) !== Number(item.id) &&
          Number(other.state_id) === Number(item.state_id) &&
          other.domain === item.domain &&
          Number(other.province_id) === Number(item.province_id),
      );
      if ((item.units || []).some(unit => Number(unit.quantity) > 1)) {
        const split = document.createElement('button');
        split.type = 'button';
        split.textContent = 'Разделить формирование';
        split.onclick = () => {
          const form = document.createElement('form');
          form.className = 'stack';
          form.innerHTML =
            `<label class="field"><span>Название нового формирования</span><input name="name" ` +
            `maxlength="100" required value="` +
            `${escape(item.name)}` +
            ` — отделение"></label>` +
            `${(item.units || [])
              .map(
                unit =>
                  `<label class="field"><span>` +
                  `${escape(unit.name)}` +
                  ` (из ` +
                  `${Number(unit.quantity)}` +
                  `)</span><input type="number" min="0" max="` +
                  `${Math.max(0, Number(unit.quantity) - 1)}` +
                  `" step="1" value="0" data-split-unit="` +
                  `${Number(unit.unit_id)}` +
                  `"></label>`,
              )
              .join('')}` +
            `<button type="submit">Отделить</button>`;
          form.onsubmit = async event => {
            event.preventDefault();
            const button = form.querySelector('[type="submit"]');
            button.disabled = true;
            try {
              const units = [...form.querySelectorAll('[data-split-unit]')]
                .filter(input => Number(input.value) > 0)
                .map(input => ({unit_id: Number(input.dataset.splitUnit), quantity: Number(input.value)}));
              await militarySplitApi(Number(item.id), {name: form.elements.name.value, units});
              closeMilitaryMapPopover();
              emit('map:refresh');
              showStatus('Формирование разделено.', 2500);
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          };
          actions.replaceWith(form);
        };
        actions.append(split);
      }
      for (const peer of peers) {
        const merge = document.createElement('button');
        merge.type = 'button';
        merge.textContent = `Объединить с «${peer.name}»`;
        merge.onclick = async () => {
          merge.disabled = true;
          try {
            await militaryOrderApi('merge', Number(item.id), {source_id: Number(peer.id)});
            closeMilitaryMapPopover();
            emit('map:refresh');
            showStatus('Формирования объединены.', 2500);
          } catch (error) {
            merge.disabled = false;
            showStatus(error.message, 5000);
          }
        };
        actions.append(merge);
      }
      if (ui.user.role === 'admin') {
        const edit = document.createElement('button');
        edit.type = 'button';
        edit.textContent = 'Численность частей';
        edit.onclick = async () => {
          edit.disabled = true;
          let catalog = [];
          try {
            catalog = (await militaryApi('snapshot', Number(item.state_id))).catalog || [];
          } catch (error) {
            edit.disabled = false;
            showStatus(error.message, 5000);
            return;
          }
          const available = catalog.filter(
            unit =>
              (unit.domain === item.domain || (item.domain === 'land' && unit.domain === 'siege')) &&
              !(item.units || []).some(owned => Number(owned.unit_id) === Number(unit.id)),
          );
          const form = document.createElement('form');
          form.className = 'stack';
          form.innerHTML =
            `<strong>Численность</strong>` +
            `${(item.units || [])
              .map(
                unit =>
                  `<label class="field"><span>` +
                  `${escape(unit.name)}` +
                  `</span><input type="number" min="0" max="1000000" step="1" value="` +
                  `${Number(unit.quantity)}` +
                  `" data-unit-id="` +
                  `${Number(unit.unit_id)}` +
                  `"></label>`,
              )
              .join('')}` +
            `${
              available.length
                ? `<label class="field"><span>Добавить часть</span><select name="new_unit"><option ` +
                  `value="">Выберите</option>` +
                  `${available
                    .map(unit => `<option value="` + `${Number(unit.id)}` + `">` + `${escape(unit.name)}` + `</option>`)
                    .join('')}` +
                  `</select></label><label class="field"><span>Количество</span><input ` +
                  `name="new_quantity" type="number" min="1" max="1000000" step="1"></label>`
                : ''
            }` +
            `<button type="submit">Сохранить</button>`;
          form.onsubmit = async event => {
            event.preventDefault();
            const button = form.querySelector('[type="submit"]');
            button.disabled = true;
            try {
              const units = [...form.querySelectorAll('[data-unit-id]')].map(input => ({
                unit_id: Number(input.dataset.unitId),
                quantity: Number(input.value),
              }));
              if (form.elements.new_unit?.value)
                units.push({
                  unit_id: Number(form.elements.new_unit.value),
                  quantity: Number(form.elements.new_quantity.value),
                });
              await militaryOrderApi('admin_units', Number(item.id), {units});
              closeMilitaryMapPopover();
              emit('map:refresh');
              showStatus('Численность сохранена.', 2500);
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          };
          actions.replaceWith(form);
        };
        actions.append(edit);
      }
      if (battle) {
        actions.querySelectorAll('button').forEach(button => {
          if (button !== history) button.disabled = true;
        });
      }
      body.append(actions);
    }
  }
  box.append(body);
  document.body.append(box);
  if (matchMedia('(max-width:767px)').matches) {
    box.style.left = '8px';
    box.style.right = '8px';
    box.style.bottom = '8px';
    box.style.top = 'auto';
  } else {
    const rect = box.getBoundingClientRect(),
      gap = 12,
      margin = 8;
    let left = Number(item.screenX) + gap,
      top = Number(item.screenY) + gap;
    if (left + rect.width > innerWidth - margin) left = Number(item.screenX) - rect.width - gap;
    if (top + rect.height > innerHeight - margin) top = innerHeight - rect.height - margin;
    box.style.left = `${Math.max(margin, Math.min(innerWidth - rect.width - margin, left))}px`;
    box.style.top = `${Math.max(margin, Math.min(innerHeight - rect.height - margin, top))}px`;
  }
  ui.militaryMapPopover = box;
});

window.addEventListener('map:movement-progress', event => {
  const {route = [], formation, forecast} = event.detail || {};
  let panel = document.getElementById('military-movement-panel');
  if (!route.length) {
    panel?.remove();
    return;
  }
  if (!panel) {
    panel = document.createElement('section');
    panel.id = 'military-movement-panel';
    panel.className = 'surface military-movement-panel';
    document.body.append(panel);
  }
  const naval = formation?.domain === 'naval',
    unit = naval ? 'флотилии' : 'армии',
    forecastLines = [];
  panel.setAttribute('aria-label', `Маршрут ${unit}`);
  if (forecast?.error) {
    forecastLines.push(`Маршрут недоступен: ${forecast.error}`);
  } else if (forecast) {
    forecastLines.push(`Стоимость маршрута: ${Number(forecast.cost)} / ${Number(forecast.limit)} провинций за ход.`);
    if (forecast.exhaustion) {
      const loss = Number(forecast.exhaustion.loss_percent || 0)
        .toLocaleString('ru-RU', {maximumFractionDigits: 2});
      forecastLines.push(
        `Потери при марше: ${loss}% состава.`,
      );
    }
    if (naval) forecastLines.push('Конечная точка маршрута — доступный порт.');
    forecastLines.push(
      naval
        ? 'Приказ флотилии ожидает решения администратора.'
        : forecast.auto_approve
          ? 'Приказ будет подтверждён автоматически и исполнен сразу.'
          : 'Потребуется подтверждение администратора.',
    );
  }
  const forecastOpen =
    panel.querySelector('.military-movement-details')?.open ?? !matchMedia('(max-width:760px)').matches;
  panel.innerHTML =
    `<strong>Маршрут ` +
    `${unit}` +
    `</strong><span>Точек: ` +
    `${route.length}` +
    `</span><details class="military-movement-details" ` +
    `${forecastOpen ? 'open' : ''}` +
    `><summary>Прогноз движения</summary><div class="military-movement-forecast">` +
    `${
      forecastLines.length
        ? forecastLines.map(line => `<span>` + `${escape(line)}` + `</span>`).join('')
        : `<span>` + `${route.length < 2 ? 'Добавьте точку маршрута.' : 'Проверяю маршрут на сервере…'}` + `</span>`
    }` +
    `</div></details><div><button type="button" data-move-submit ` +
    `${route.length < 2 || !forecast || forecast.error ? 'disabled' : ''}` +
    `>Отправить приказ</button><button type="button" data-move-cancel>Отмена</button></` +
    `div>`;
  panel.querySelector('[data-move-submit]').onclick = () => emit('map:movement-submit');
  panel.querySelector('[data-move-cancel]').onclick = () => emit('map:movement-clear');
});

window.addEventListener('map:movement-cancelled', () => {
  document.getElementById('military-movement-panel')?.remove();
  showStatus('Построение маршрута отменено', 2500);
});

window.addEventListener('map:movement-ready', async event => {
  const button = document.querySelector('[data-move-submit]');
  if (button) button.disabled = true;
  try {
    const {formation, route} = event.detail;
    const result = await militaryOrderApi('submit', Number(formation.id), {
      route: route.map(point => point.province_id),
      x: route.at(-1).x,
      y: route.at(-1).y,
    });
    emit('map:movement-clear');
    emit('map:refresh');
    showStatus(
      result?.status === 'approved'
        ? 'Приказ подтверждён автоматически: армия перемещена.'
        : 'Приказ отправлен администратору на рассмотрение.',
      4500,
    );
  } catch (error) {
    if (button) button.disabled = false;
    emit('map:movement-submit-failed');
    showStatus(error.message, 6000);
  }
});
