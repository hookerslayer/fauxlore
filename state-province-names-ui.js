// Переименование провинций прямо в таблице государства.
import {api, canRenameProvince, emit, escape, showStatus} from './ui-core.js?v=population-losses-modular-20261220';

export function bindProvinceNameEditor(host, state, provinces, isAdmin) {
  const scroll = host.querySelector('.provinces-table-scroll'),
    table = scroll?.querySelector('.provinces-data-table');
  if (table) {
    table.querySelectorAll('tbody tr').forEach(row => {
      const id = Number(row.cells[1]?.textContent),
        province = provinces.find(item => Number(item.id) === id);
      const editable =
        province &&
        (isAdmin || canRenameProvince(Number(state.id))) &&
        (isAdmin || Number(province.layers?.states?.id) === Number(state.id));
      if (!editable) return;
      const cell = row.cells[0],
        name = province.name || '';
      cell.innerHTML =
        `<input type="text" maxlength="120" required data-province-name="` +
        `${id}` +
        `" data-original-value="` +
        `${escape(name)}` +
        `" value="` +
        `${escape(name)}` +
        `" aria-label="Название провинции ` +
        `${id}` +
        `">`;
    });
    if (table.querySelector('[data-province-name]')) {
      const actions = document.createElement('div');
      actions.className = 'inline-actions province-name-actions';
      actions.innerHTML =
        '<button type="button" data-province-name-save disabled>Сохранить названия</button>' +
        '<p class="form-message" data-province-name-message role="status"></p>';
      scroll.after(actions);
      const inputs = [...table.querySelectorAll('[data-province-name]')],
        save = actions.querySelector('[data-province-name-save]');
      // Кнопка сохранения появляется только когда есть изменённые названия.
      const refreshSave = () => {
        const changed = inputs.some(input => input.value.trim() !== input.dataset.originalValue);
        save.disabled = !changed;
        save.hidden = !changed;
      };
      refreshSave();
      inputs.forEach(input => input.addEventListener('input', refreshSave));
      save.onclick = async () => {
        const changed = inputs.filter(input => input.value.trim() !== input.dataset.originalValue);
        if (changed.some(input => !input.value.trim())) {
          showStatus('Название провинции не может быть пустым', 3500);
          return;
        }
        save.disabled = true;
        try {
          for (const input of changed) {
            const id = Number(input.dataset.provinceName),
              path = isAdmin ? `admin/provinces/${id}` : `provinces/${id}/name`;
            await api(path, {method: 'PATCH', body: JSON.stringify({name: input.value.trim()})});
            input.dataset.originalValue = input.value.trim();
          }
          showStatus('Названия провинций сохранены', 3500);
          if (changed.length) emit('map:refresh');
        } catch (error) {
          showStatus(error.message, 5000);
        } finally {
          refreshSave();
        }
      };
    }
  }
}
