// Карточка маркера: сведения, переименование и предпросмотр перемещения.
import {
  closeMarkerPopover,
  openFortDialog,
  positionMarkerPopover,
} from './army-ui.js?v=population-losses-modular-20261220';
import {mountSiegePanel} from './army-siege-ui.js?v=population-losses-modular-20261220';
import {updateMarkerAdminList} from './admin-map-ui.js?v=population-losses-modular-20261220';
import {garrisonApi} from './supabase-api.js?v=population-losses-modular-20261220';
import {
  $,
  MARKERS,
  api,
  emit,
  escape,
  isAdmin,
  showStatus,
  ui,
} from './ui-core.js?v=population-losses-modular-20261220';

window.addEventListener('map:marker-selected', event => {
  closeMarkerPopover();
  const marker = event.detail,
    box = document.createElement('section');
  box.className = 'surface marker-popover';
  box.setAttribute('role', 'dialog');
  box.setAttribute('aria-label', 'Информация о маркере');
  const header = document.createElement('header'),
    title = document.createElement('h2');
  title.textContent = `${MARKERS[marker.type] || marker.type}: ${marker.name}`;
  const close = document.createElement('button');
  close.type = 'button';
  close.className = 'icon-button';
  close.textContent = '×';
  close.setAttribute('aria-label', 'Закрыть');
  close.onclick = closeMarkerPopover;
  header.append(title, close);
  box.append(header);
  const content = document.createElement('div');
  content.className = 'marker-popover-content';
  for (const [label, value] of [
    ['Название', marker.name],
    ['Тип', MARKERS[marker.type] || marker.type],
    ['Государство', marker.state_name || '—'],
    ['ID провинции', marker.province_id],
    ['Координаты', `${Number(marker.x).toFixed(1)}, ${Number(marker.y).toFixed(1)}`],
  ]) {
    const row = document.createElement('p');
    row.textContent = `${label}: ${value}`;
    content.append(row);
  }
  const markerGarrison = ui.visibleGarrisonsByProvince.get(Number(marker.province_id));
  if (markerGarrison) {
    const fortNames = ['Нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'],
      wallNames = ['Нет', 'Городские стены I', 'Городские стены II', 'Городские стены III'];
    const section = document.createElement('section');
    section.className = 'province-garrison-summary';
    const heading = document.createElement('h3');
    heading.textContent = 'Гарнизон';
    section.append(heading);
    const levels = document.createElement('p');
    levels.textContent =
      `Укрепления: ` +
      `${fortNames[Number(markerGarrison.fort_level) || 0] || 'Укрепление'}` +
      `${
        Number(markerGarrison.wall_level) > 0
          ? ` · ` + `${wallNames[Number(markerGarrison.wall_level)] || 'Стены'}`
          : ''
      }`;
    section.append(levels);
    const units = markerGarrison.units || [];
    if (units.length) {
      const list = document.createElement('ul');
      for (const unit of units) {
        const row = document.createElement('li');
        row.textContent = `${unit.name} × ${Number(unit.quantity || 0).toLocaleString('ru-RU')}`;
        list.append(row);
      }
      section.append(list);
    }
    const total = document.createElement('p');
    total.className = 'province-garrison-total';
    total.textContent = `Всего: ${Number(markerGarrison.total_quantity || 0).toLocaleString('ru-RU')}`;
    section.append(total);
    content.append(section);
  }
  if (isAdmin() && marker.type === 'fortress' && !marker.state_id) {
    const admin = document.createElement('section');
    admin.className = 'neutral-fortress-admin';
    admin.innerHTML =
      '<h3>Нейтральная крепость</h3><p class="hint">Уровень и гарнизон. Содержание ' +
      'нейтральной крепости и гарнизона не начисляется.</p><p class="hint" data-neutral-' +
      'fort-load>Загружаю…</p>';
    content.append(admin);
    void api(`admin/provinces/${Number(marker.province_id)}/neutral-fortress`)
      .then(info => {
        if (!box.isConnected || !info) return;
        const levels = document.createElement('label');
        levels.className = 'field';
        levels.innerHTML = '<span>Уровень крепости</span>';
        const levelSelect = document.createElement('select');
        levelSelect.dataset.neutralFortLevel = '';
        ['Нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'].forEach((name, index) => {
          const option = document.createElement('option');
          option.value = String(index);
          option.textContent = name;
          if (index === Number(info.fort_level || 0)) option.selected = true;
          levelSelect.append(option);
        });
        levels.append(levelSelect);
        admin.append(levels);
        const capacity = document.createElement('p');
        capacity.dataset.neutralFortCapacity = '';
        capacity.textContent = `Лимит гарнизона: ${Number(info.capacity || 0).toLocaleString('ru-RU')}`;
        admin.append(capacity);
        const existing = new Map((info.units || []).map(row => [Number(row.unit_id), Number(row.quantity) || 0]));
        const list = document.createElement('div');
        list.className = 'neutral-fort-units';
        for (const unit of info.available_units || []) {
          const row = document.createElement('label');
          row.className = 'neutral-fort-unit';
          row.innerHTML = `<span>${escape(unit.name)}</span>`;
          const input = document.createElement('input');
          input.type = 'number';
          input.min = '0';
          input.step = '1';
          input.value = String(existing.get(Number(unit.unit_id)) || 0);
          input.dataset.neutralFortUnit = String(unit.unit_id);
          row.append(input);
          list.append(row);
        }
        admin.append(list);
        const total = document.createElement('p');
        total.dataset.neutralFortTotal = '';
        const updateTotal = () => {
          const sum = [...list.querySelectorAll('[data-neutral-fort-unit]')].reduce(
            (value, input) => value + Math.max(0, Number(input.value) || 0),
            0,
          );
          total.textContent =
            `Всего: ` +
            `${sum.toLocaleString('ru-RU')}` +
            ` / ` +
            `${Number(info.capacity || 0).toLocaleString('ru-RU')}`;
        };
        list.addEventListener('input', updateTotal);
        admin.append(total);
        const save = document.createElement('button');
        save.type = 'button';
        save.textContent = 'Сохранить крепость';
        save.onclick = async () => {
          save.disabled = true;
          const units = [...list.querySelectorAll('[data-neutral-fort-unit]')]
            .map(input => ({
              unit_id: Number(input.dataset.neutralFortUnit),
              quantity: Math.max(0, Number(input.value) || 0),
            }))
            .filter(row => row.quantity > 0);
          try {
            const updated = await api(`admin/provinces/${Number(marker.province_id)}/neutral-fortress`, {
              method: 'POST',
              body: JSON.stringify({fort_level: Number(levelSelect.value), units}),
            });
            showStatus(
              `Крепость сохранена: ` +
                `${Number(updated.fort_level)}` +
                ` ур., гарнизон ` +
                `${(updated.units || []).reduce((sum, row) => sum + Number(row.quantity || 0), 0)}`,
              4000,
            );
            levelSelect.value = String(Number(updated.fort_level) || 0);
            capacity.textContent = `Лимит гарнизона: ${Number(updated.capacity || 0).toLocaleString('ru-RU')}`;
            updateTotal();
          } catch (error) {
            showStatus(error.message, 6000);
          } finally {
            save.disabled = false;
          }
        };
        admin.append(save);
        updateTotal();
        admin.querySelector('[data-neutral-fort-load]')?.remove();
      })
      .catch(error => {
        const note = admin.querySelector('[data-neutral-fort-load]');
        if (note) note.textContent = error.message;
      });
  }
  void mountSiegePanel(content, marker);
  if (['capital', 'city', 'fortress'].includes(marker.type)) {
    const levels = document.createElement('p');
    levels.textContent = 'Укрепления: загружаю…';
    content.append(levels);
    void garrisonApi('info', null, Number(marker.province_id))
      .then(info => {
        if (!box.isConnected || !info) return;
        const forts = ['нет', 'Форт', 'Крепость I', 'Крепость II', 'Крепость III'];
        const walls = ['нет', 'Городские стены I', 'Городские стены II', 'Городские стены III'];
        levels.textContent =
          `Крепость: ` +
          `${forts[Number(info.fort_level)] || 'нет'}` +
          ` · Стены: ` +
          `${walls[Number(info.wall_level)] || 'нет'}` +
          ` · Лимит гарнизона: ` +
          `${Number(info.capacity || 0).toLocaleString('ru-RU')}`;
        if (info.building?.length) {
          const build = document.createElement('p');
          build.textContent =
            `Строится: ` +
            `${info.building
              .map(
                item =>
                  `${item.kind === 'fort' ? forts[item.target_level] : walls[item.target_level]}` +
                  ` (` +
                  `${item.turns_remaining}` +
                  ` ход.)`,
              )
              .join(', ')}`;
          content.append(build);
        }
        const stateId = Number(ui.user?.role === 'admin' ? ui.lastAdminStateId : ui.user?.state_ids?.[0]);
        if (!stateId) return;
        void garrisonApi('snapshot', stateId)
          .then(snapshot => {
            if (!box.isConnected) return;
            const site = (snapshot.provinces || []).find(item => Number(item.id) === Number(marker.province_id));
            const province = ui.allProvinces.find(item => Number(item.id) === Number(marker.province_id));
            if (!site || !province || site.projects?.length) return;
            const actions = document.createElement('div');
            actions.className = 'marker-fort-actions';
            if (Number(site.fort_level) > 0 && Number(site.fort_level) < 4 && site.owned) {
              const button = document.createElement('button');
              button.type = 'button';
              button.textContent = 'Улучшить Крепость';
              button.onclick = () => openFortDialog(province, stateId, site, 'fort');
              actions.append(button);
            }
            if (site.owned && ['capital', 'city'].includes(marker.type) && Number(site.wall_level) < 3) {
              const button = document.createElement('button');
              button.type = 'button';
              button.textContent = Number(site.wall_level) > 0 ? 'Улучшить Стены' : 'Построить Стены';
              button.onclick = () => openFortDialog(province, stateId, site, 'wall');
              actions.append(button);
            }
            if (actions.childElementCount) box.append(actions);
          })
          .catch(() => {});
      })
      .catch(() => {
        if (box.isConnected) levels.textContent = 'Уровни укреплений недоступны';
      });
  }
  box.append(content);
  const renameForm = document.createElement('form');
  renameForm.className = 'marker-rename-form';
  const nameInput = document.createElement('input');
  nameInput.type = 'text';
  nameInput.maxLength = 120;
  nameInput.required = true;
  nameInput.value = marker.name;
  nameInput.setAttribute('aria-label', 'Название маркера');
  const save = document.createElement('button');
  save.type = 'submit';
  save.textContent = 'Сохранить название';
  renameForm.append(nameInput, save);
  renameForm.onsubmit = async event => {
    event.preventDefault();
    const name = nameInput.value.trim();
    if (!name) {
      nameInput.focus();
      return;
    }
    save.disabled = true;
    try {
      const updated = await api(`markers/${marker.id}/name`, {method: 'PATCH', body: JSON.stringify({name})});
      emit('map:marker-renamed', updated);
      showStatus('Название маркера сохранено', 2000);
    } catch (error) {
      save.disabled = false;
      showStatus(error.message, 5000);
    }
  };
  box.append(renameForm);
  if (isAdmin()) {
    const moveActions = document.createElement('div');
    moveActions.className = 'marker-move-actions';
    const move = document.createElement('button');
    move.type = 'button';
    move.textContent = 'Переместить';
    const savePosition = document.createElement('button');
    savePosition.type = 'button';
    savePosition.textContent = 'Сохранить';
    savePosition.hidden = true;
    savePosition.disabled = true;
    const cancelPosition = document.createElement('button');
    cancelPosition.type = 'button';
    cancelPosition.textContent = 'Отмена';
    cancelPosition.hidden = true;
    const moveHint = document.createElement('p');
    moveHint.className = 'hint';
    moveHint.textContent = 'Зажмите маркер и перетащите внутри той же провинции.';
    moveHint.hidden = true;
    const coordinates = [...content.querySelectorAll('p')].find(row => row.textContent.startsWith('Координаты:'));
    const resetMove = () => {
      move.hidden = false;
      savePosition.hidden = true;
      cancelPosition.hidden = true;
      moveHint.hidden = true;
      coordinates.textContent = `Координаты: ${Number(marker.x).toFixed(1)}, ${Number(marker.y).toFixed(1)}`;
    };
    move.onclick = () => {
      ui.markerMoveState = {
        id: Number(marker.id),
        x: Number(marker.x),
        y: Number(marker.y),
        originalX: Number(marker.x),
        originalY: Number(marker.y),
      };
      move.hidden = true;
      savePosition.hidden = false;
      cancelPosition.hidden = false;
      moveHint.hidden = false;
      savePosition.disabled = true;
      emit('map:marker-move-start', marker);
    };
    cancelPosition.onclick = () => {
      emit('map:marker-move-cancel');
      ui.markerMoveState = null;
      resetMove();
    };
    savePosition.onclick = async () => {
      if (!ui.markerMoveState) return;
      savePosition.disabled = true;
      try {
        const updated = await api(`admin/markers/${marker.id}/position`, {
          method: 'PATCH',
          body: JSON.stringify({x: ui.markerMoveState.x, y: ui.markerMoveState.y}),
        });
        ui.markerMoveState = null;
        emit('map:marker-move-saved', updated);
        emit('map:refresh');
        closeMarkerPopover();
        showStatus('Положение маркера сохранено', 3000);
      } catch (error) {
        savePosition.disabled = false;
        showStatus(error.message, 5000);
      }
    };
    moveActions.append(move, savePosition, cancelPosition);
    box.append(moveHint, moveActions);
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.className = 'marker-popover-delete';
    remove.textContent = 'Удалить маркер';
    remove.onclick = async () => {
      if (!window.confirm(`Удалить маркер «${marker.name}»?`)) return;
      remove.disabled = true;
      try {
        await api(`admin/markers/${marker.id}`, {method: 'DELETE'});
        emit('map:marker-deleted', Number(marker.id));
        closeMarkerPopover();
        showStatus('Маркер удалён', 2000);
      } catch (error) {
        remove.disabled = false;
        showStatus(error.message, 5000);
      }
    };
    box.append(remove);
  }
  box.dataset.markerId = String(marker.id);
  document.body.append(box);
  ui.markerPopover = box;
  positionMarkerPopover({x: event.detail.screenX, y: event.detail.screenY, visible: true});
});

window.addEventListener('map:marker-renamed', event => {
  const marker = event.detail;
  if (!marker) return;
  ui.mapMarkers = ui.mapMarkers.map(item => (Number(item.id) === Number(marker.id) ? {...item, ...marker} : item));
  if (ui.current === 'admin') updateMarkerAdminList($('marker-create-form')?.closest('.panel-group'));
  if (ui.markerPopover?.dataset.markerId === String(marker.id)) {
    const title = ui.markerPopover.querySelector('header h2'),
      input = ui.markerPopover.querySelector('.marker-rename-form input');
    if (title) title.textContent = `${MARKERS[marker.type] || marker.type}: ${marker.name}`;
    if (input) input.value = marker.name;
  }
});

window.addEventListener('map:marker-move-preview', event => {
  const point = event.detail;
  if (!ui.markerMoveState || Number(point?.id) !== ui.markerMoveState.id || !ui.markerPopover) return;
  ui.markerMoveState.x = Number(point.x);
  ui.markerMoveState.y = Number(point.y);
  const coordinates = [...ui.markerPopover.querySelectorAll('.marker-popover-content p')].find(row =>
    row.textContent.startsWith('Координаты:'),
  );
  if (coordinates)
    coordinates.textContent = `Координаты: ${ui.markerMoveState.x.toFixed(1)}, ${ui.markerMoveState.y.toFixed(1)}`;
  const save = ui.markerPopover.querySelector('.marker-move-actions button:nth-child(2)');
  if (save)
    save.disabled =
      ui.markerMoveState.x === ui.markerMoveState.originalX && ui.markerMoveState.y === ui.markerMoveState.originalY;
});
