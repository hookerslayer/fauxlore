// Вкладка «Власть и династия»: правитель, семья, браки, наследование и отречение.
import {api, escape, showStatus, ui} from './ui-core.js?v=population-losses-modular-20261220';

export function renderStateDynastyTab(host, state, isAdmin, provinces, tab, redraw) {
  const principles = state.principles || {};

  const familyHost = host.querySelector('[data-family-table]');
  const route = `${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/characters`;
  const marriagesRoute = `${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/marriages`;
  const successionRoute = `${isAdmin ? 'admin' : 'my'}/states/${Number(state.id)}/succession`;
  const familyRequests = [api(route), api(marriagesRoute)];
  // Поиск местного супруга может быть недоступен (например, нет подходящей
  // провинции). Это не должно скрывать правителя, браки и передачу власти.
  if (!isAdmin)
    familyRequests.push(
      api(`my/states/${Number(state.id)}/birth-events`),
      api(`my/states/${Number(state.id)}/marriage-candidates`).catch(error => ({
        candidates: [],
        message: error.message,
      })),
    );
  familyRequests.push(api(successionRoute));
  Promise.all(familyRequests)
    .then(results => {
      const characters = results[0],
        activeMarriages = results[1],
        birthEvents = isAdmin ? [] : results[2],
        marriageInfo = isAdmin ? null : results[3],
        successionInfo = isAdmin ? results[2] : results[4];
      if (!familyHost?.isConnected) return;
      const characterRows = (list, emptyText) =>
        list.length
          ? `<div class="table-scroll"><table class="state-data-table family-character-table">` +
            `<thead><tr><th>Имя</th><th>Фамилия</th><th>Родство</th><th>Возраст</th><th>Раса</th>` +
            `<th>Религия</th><th>Трейты</th><th>Наследование</th><th>Статус</th></tr></thead>` +
            `<tbody>` +
            `${list
              .map(
                person =>
                  `<tr data-character-id="` +
                  `${Number(person.id)}` +
                  `" class="` +
                  `${person.alive ? '' : 'family-character-dead'}` +
                  `"><td>` +
                  `${escape(person.title ? `${person.title}` + ` ` : '')}` +
                  `${escape(person.name || '—')}` +
                  `${person.is_current_ruler ? ' <small>(правитель)</small>' : ''}` +
                  `${person.is_regent ? ' <small>(регент)</small>' : ''}` +
                  `</td><td>` +
                  `${escape(person.surname || '—')}` +
                  `</td><td>` +
                  `${escape(person.relationship || 'Родственник')}` +
                  `${
                    person.state_name && person.state_name !== state.name ? ` · ` + `${escape(person.state_name)}` : ''
                  }` +
                  `</td><td>` +
                  `${Number(person.age)}` +
                  ` лет</td><td>` +
                  `${escape(person.race || '—')}` +
                  `</td><td>` +
                  `${escape(person.religion || '—')}` +
                  `</td><td>` +
                  `${
                    (person.traits || [])
                      .map(
                        t =>
                          `<span class="trait-badge` +
                          `${t.is_dangerous ? ' danger' : ''}` +
                          `" title="` +
                          `${escape(t.description || '')}` +
                          `">` +
                          `${escape(t.name)}` +
                          `</span>`,
                      )
                      .join(' ') || '—'
                  }` +
                  `</td><td>` +
                  `${escape(person.legitimacy || 'Неприменимо')}` +
                  `</td><td>` +
                  `${person.alive ? 'Жив' : 'Мёртв'}` +
                  `</td></tr>`,
              )
              .join('')}` +
            `</tbody></table></div>`
          : `<p class="hint">${emptyText}</p>`;
      const relatedCharacters = characters.filter(person => person.related_to_ruler);
      const otherCharacters = characters.filter(person => !person.related_to_ruler);
      const familyTable = characterRows(relatedCharacters, 'Профиль правителя ещё не заполнен.');
      const otherCharactersTable = otherCharacters.length
        ? `<section class="family-registry"><h4>Связанные с государством</h4><p class="hint">` +
          `Не являются родственниками текущего правителя.</p>` +
          `${characterRows(otherCharacters, '')}` +
          `</section>`
        : '';
      const marriagePanel = activeMarriages?.length
        ? `<section class="application-panel"><h4>Браки</h4><div class="marriage-candidates">` +
          `${activeMarriages
            .map(
              marriage =>
                `<article class="application-panel marriage-candidate"><strong>` +
                `${marriage.type === 'dynastic' ? 'Династический' : 'Местный'}` +
                ` брак</strong><span>` +
                `${escape(marriage.character_a)}` +
                ` — ` +
                `${escape(marriage.character_b)}` +
                `</span><span class="hint">` +
                `${escape(marriage.state_a)}` +
                ` — ` +
                `${escape(marriage.state_b)}` +
                `${marriage.type === 'dynastic' ? ' · расторжение стоит 5 ОП' : ''}` +
                `</span><button type="button" class="danger-button" data-dissolve-marriage="` +
                `${Number(marriage.id)}` +
                `" data-marriage-type="` +
                `${escape(marriage.type)}` +
                `">Расторгнуть брак` +
                `${marriage.type === 'dynastic' ? ' · 5 ОП' : ''}` +
                `</button></article>`,
            )
            .join('')}` +
          `</div></section>`
        : '';
      const birthForms = birthEvents
        .map(
          event =>
            `<form class="application-panel birth-naming-form" data-birth-event="` +
            `${event.id}` +
            `"><strong>Рождение · ` +
            `${event.children.length}` +
            ` ` +
            `${event.children.length === 1 ? 'ребёнок' : 'ребёнка'}` +
            `</strong>` +
            `${event.children
              .map(
                (child, index) =>
                  `<label class="field"><span>` +
                  `${child.gender}` +
                  `, ` +
                  `${escape(
                    ui.categories.find(item => item.layer === 'races' && item.id === Number(child.race_id))?.name ||
                      'раса не указана',
                  )}` +
                  ` · имя ` +
                  `${index + 1}` +
                  `</span><input name="child-name" maxlength="120" required></label>`,
              )
              .join('')}` +
            `<button class="primary" type="submit">Сохранить имена</button></form>`,
        )
        .join('');
      const marriageCandidates = marriageInfo?.candidates?.length
        ? `<section class="application-panel"><h4>Поиск местного супруга</h4><p class="hint">` +
          `Заключение брака стоит 10 ОП. Поддержка кандидатов сословиями отображается отдельно.` +
          `</p><div class="marriage-candidates">` +
          `${marriageInfo.candidates
            .map(
              candidate =>
                `<article class="application-panel marriage-candidate"><strong>` +
                `${escape(candidate.name)}` +
                ` ` +
                `${escape(candidate.surname)}` +
                `</strong><span>` +
                `${Number(candidate.age)}` +
                ` лет · ` +
                `${escape(candidate.race)}` +
                ` · ` +
                `${escape(candidate.religion)}` +
                `</span><span class="hint">Поддерживают: ` +
                `${escape(candidate.supported_by?.join(', ') || 'пока никто')}` +
                `</span><button type="button" data-marry-candidate="` +
                `${candidate.id}` +
                `">Заключить брак · 10 ОП</button></article>`,
            )
            .join('')}` +
          `</div></section>`
        : !characters.some(person => person.relationship === 'Супруга' || person.relationship === 'Супруг') &&
            marriageInfo?.message
          ? `<p class="hint">${escape(marriageInfo.message)}</p>`
          : '';
      const successionCandidates = successionInfo?.candidates || [];
      const successionPanel =
        `${
          successionInfo?.pending
            ? `<section class="application-panel succession-panel"><h4>` +
              `${successionInfo.event_type === 'election' ? 'Выборы правителя' : 'Выбор наследника'}` +
              `</h4><p>` +
              `${escape(successionInfo.reason)}` +
              `. После выбора кандидат вступит в должность при смене хода ` +
              `${Number(successionInfo.resolves_turn)}` +
              `. Престиж будет установлен на 10 ОП. Раса и религия избранного кандидата станут ` +
              `официальными, прежние официальные группы получат статус «Признание». Если не ` +
              `выбрать кандидата до этой смены хода, решение будет принято автоматически: победит ` +
              `кандидат с наибольшей поддержкой, престиж упадёт до 0 ОП, ключевые сословия ` +
              `потеряют 5 п.п. лояльности.</p>` +
              `${
                successionInfo.chosen
                  ? '<p class="hint">Кандидат выбран; ожидается смена хода.</p>'
                  : `<div class="marriage-candidates">` +
                    `${successionCandidates
                      .map(
                        (candidate, index) =>
                          `<article class="application-panel marriage-candidate"><strong>` +
                          `${escape(candidate.name)}` +
                          ` ` +
                          `${escape(candidate.surname)}` +
                          `</strong><span>` +
                          `${Number(candidate.age)}` +
                          ` лет · ` +
                          `${escape(candidate.gender)}` +
                          ` · ` +
                          `${escape(candidate.race || '—')}` +
                          ` · ` +
                          `${escape(candidate.religion || '—')}` +
                          `</span>` +
                          `${
                            candidate.support
                              ? `<span class="hint">Поддерживают: ${escape(
                                  Object.entries(candidate.support)
                                    .filter(([, supported]) => supported)
                                    .map(([group]) => group)
                                    .join(', ') || 'нет сословий',
                                )}</span>`
                              : ''
                          }` +
                          `${
                            candidate.support_votes !== undefined
                              ? `<span class="hint">Поддержка провинций: ` +
                                `${Number(candidate.support_votes)}` +
                                `</span>`
                              : ''
                          }` +
                          `<button type="button" data-succession-choice="` +
                          `${index + 1}` +
                          `">Выбрать кандидата</button></article>`,
                      )
                      .join('')}` +
                    `</div>`
              }` +
              `</section>`
            : ''
        }` +
        `${
          !isAdmin
            ? `<section class="application-panel succession-panel"><h4>Передача власти</h4>` +
              `${
                principles.authority === 'Династия'
                  ? `<label class="field"><span>Назначить законного наследника · 15 ОП и −15 п.п. ` +
                    `ключевым сословиям</span><select data-designated-heir><option value="">Выберите ` +
                    `живого законного ребёнка</option>` +
                    `${characters
                      .filter(
                        person =>
                          person.in_state &&
                          person.alive &&
                          person.relationship === 'Ребёнок' &&
                          person.legitimacy === 'Законный',
                      )
                      .map(
                        person =>
                          `<option value="` +
                          `${person.id}` +
                          `" ` +
                          `${Number(successionInfo?.designated_heir_id) === Number(person.id) ? 'selected' : ''}` +
                          `>` +
                          `${escape(person.name)}` +
                          ` ` +
                          `${escape(person.surname)}` +
                          ` · ` +
                          `${person.age}` +
                          `</option>`,
                      )
                      .join('')}` +
                    `</select></label><button type="button" data-designate-heir ` +
                    `${
                      characters.some(
                        person =>
                          person.in_state &&
                          person.alive &&
                          person.relationship === 'Ребёнок' &&
                          person.legitimacy === 'Законный',
                      )
                        ? ''
                        : 'disabled'
                    }` +
                    `>Назначить наследника</button>`
                  : ''
              }` +
              `${
                principles.authority === 'Диктат'
                  ? `<label class="field"><span>Назначенный преемник</span><select data-designated-` +
                    `successor><option value="">Выберите персонажа</option>` +
                    `${characters
                      .filter(person => person.alive && Number(person.age) >= 16)
                      .map(
                        person =>
                          `<option value="` +
                          `${person.id}` +
                          `" ` +
                          `${Number(successionInfo?.designated_successor_id) === Number(person.id) ? 'selected' : ''}` +
                          `>` +
                          `${escape(person.name)}` +
                          ` ` +
                          `${escape(person.surname)}` +
                          ` · ` +
                          `${person.age}` +
                          `</option>`,
                      )
                      .join('')}` +
                    `</select></label><button type="button" data-designate-successor>Назначить преемника` +
                    `</button>`
                  : ''
              }` +
              `<button type="button" class="danger-button" data-abdicate>Отречься от власти</` +
              `button></section>`
            : ''
        }`;
      const successionHost = host.querySelector('[data-succession-panel]');
      if (successionHost)
        successionHost.innerHTML =
          successionPanel ||
          (!isAdmin
            ? '<section class="application-panel succession-panel"><h4>Передача власти</h4><button ' +
              'type="button" class="danger-button" data-abdicate>Отречься от власти</button></' +
              'section>'
            : '');
      familyHost.innerHTML =
        `${birthForms}` +
        `${!isAdmin ? marriageCandidates : ''}` +
        `${marriagePanel}` +
        `<section class="family-registry"><h4>Правитель и семья</h4>` +
        `${familyTable}` +
        `</section>` +
        `${otherCharactersTable}`;
      if (isAdmin && characters.length) {
        const registries = [...familyHost.querySelectorAll('.family-registry')];
        registries.forEach(registry => {
          const table = registry.querySelector('table');
          if (!table) return;
          const heading = document.createElement('th');
          heading.textContent = 'Правка';
          table.querySelector('thead tr').append(heading);
          [...table.querySelectorAll('tbody tr')].forEach(row => {
            const characterId = Number(row.dataset.characterId);
            if (!characterId) return;
            const cell = document.createElement('td'),
              button = document.createElement('button');
            button.type = 'button';
            button.textContent = 'Изменить';
            button.dataset.editCharacter = String(characterId);
            cell.append(button);
            row.append(cell);
          });
        });
        const registry = registries[0];
        const editor = document.createElement('form');
        editor.className = 'application-panel character-name-editor';
        editor.hidden = true;
        editor.innerHTML =
          '<h4>Редактирование персонажа</h4><div class="editor-grid"><label class="field">' +
          '<span>Имя</span><input name="name" maxlength="100" required></label><label ' +
          'class="field"><span>Фамилия</span><input name="surname" maxlength="120"></label>' +
          '<label class="field"><span>Титул</span><input name="title" maxlength="100"></label>' +
          '</div><div class="inline-actions"><button type="submit" class="primary">Сохранить</' +
          'button><button type="button" data-cancel-character>Отмена</button></div>';
        registry.append(editor);
        let editingCharacterId = null;
        familyHost.querySelectorAll('[data-edit-character]').forEach(
          button =>
            (button.onclick = () => {
              const person = characters.find(item => Number(item.id) === Number(button.dataset.editCharacter));
              if (!person) return;
              editingCharacterId = Number(person.id);
              editor.elements.name.value = person.name || '';
              editor.elements.surname.value = person.surname || '';
              editor.elements.title.value = person.title || '';
              editor.hidden = false;
              editor.scrollIntoView({block: 'nearest'});
              editor.elements.name.focus();
            }),
        );
        editor.querySelector('[data-cancel-character]').onclick = () => {
          editor.hidden = true;
          editingCharacterId = null;
        };
        editor.onsubmit = async event => {
          event.preventDefault();
          if (!editingCharacterId) return;
          const submit = editor.querySelector('[type="submit"]');
          submit.disabled = true;
          try {
            await api(`admin/characters/${editingCharacterId}`, {
              method: 'PATCH',
              body: JSON.stringify({
                name: editor.elements.name.value.trim(),
                surname: editor.elements.surname.value.trim(),
                title: editor.elements.title.value.trim(),
              }),
            });
            showStatus('Данные персонажа сохранены', 3000);
            redraw();
          } catch (error) {
            submit.disabled = false;
            showStatus(error.message, 5000);
          }
        };
      }

      const spousePanel = [...familyHost.querySelectorAll(':scope > section.application-panel')].find(
        panel => panel.querySelector('h4')?.textContent === 'Поиск местного супруга',
      );
      if (spousePanel) {
        const details = document.createElement('details');
        details.className = 'application-panel local-spouse-search';
        const summary = document.createElement('summary');
        summary.textContent = 'Поиск местного супруга';
        details.append(summary);
        spousePanel.querySelector('h4').remove();
        while (spousePanel.firstChild) details.append(spousePanel.firstChild);
        spousePanel.replaceWith(details);
      }
      familyHost.querySelectorAll('.birth-naming-form').forEach(
        form =>
          (form.onsubmit = async event => {
            event.preventDefault();
            const names = [...form.querySelectorAll('[name="child-name"]')].map(input => input.value.trim());
            const button = form.querySelector('[type="submit"]');
            button.disabled = true;
            try {
              await api(`my/states/${Number(state.id)}/birth-events/${form.dataset.birthEvent}/name`, {
                method: 'POST',
                body: JSON.stringify({names}),
              });
              showStatus('Имена детей сохранены', 3000);
              redraw();
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          }),
      );
      familyHost.querySelectorAll('[data-marry-candidate]').forEach(
        button =>
          (button.onclick = async () => {
            if (!confirm('Заключить местный брак и потратить 10 ОП?')) return;
            button.disabled = true;
            try {
              await api(`my/states/${Number(state.id)}/marriages/local`, {
                method: 'POST',
                body: JSON.stringify({candidate_id: Number(button.dataset.marryCandidate)}),
              });
              showStatus('Брак заключён', 3000);
              redraw();
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          }),
      );
      familyHost.querySelectorAll('[data-dissolve-marriage]').forEach(
        button =>
          (button.onclick = async () => {
            const dynastic = button.dataset.marriageType === 'dynastic';
            if (!confirm(`Расторгнуть брак?${dynastic ? ' С государства будет списано 5 ОП.' : ''}`)) return;
            button.disabled = true;
            try {
              await api(`${marriagesRoute}/${Number(button.dataset.dissolveMarriage)}/dissolve`, {
                method: 'POST',
                body: '{}',
              });
              showStatus(dynastic ? 'Брак расторгнут; списано 5 ОП' : 'Брак расторгнут', 4000);
              redraw();
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          }),
      );
      successionHost?.querySelectorAll('[data-succession-choice]').forEach(
        button =>
          (button.onclick = async () => {
            button.disabled = true;
            try {
              await api(`${successionRoute}/events/${Number(successionInfo.id)}/choose`, {
                method: 'POST',
                body: JSON.stringify({candidate: Number(button.dataset.successionChoice)}),
              });
              showStatus('Преемник выбран; вступление состоится при указанной смене хода', 5000);
              redraw();
            } catch (error) {
              button.disabled = false;
              showStatus(error.message, 5000);
            }
          }),
      );
      successionHost?.querySelector('[data-abdicate]')?.addEventListener('click', async event => {
        const button = event.currentTarget;
        if (!confirm('Отречение необратимо и немедленно запустит передачу власти. Продолжить?')) return;
        button.disabled = true;
        try {
          await api(`my/states/${Number(state.id)}/abdicate`, {
            method: 'POST',
            body: JSON.stringify({confirmed: true}),
          });
          showStatus('Отречение принято; начата передача власти', 5000);
          redraw();
        } catch (error) {
          button.disabled = false;
          showStatus(error.message, 5000);
        }
      });
      for (const [kind, selector] of [
        ['heir', '[data-designate-heir]'],
        ['successor', '[data-designate-successor]'],
      ])
        successionHost?.querySelector(selector)?.addEventListener('click', async event => {
          const button = event.currentTarget;
          const select = successionHost.querySelector(
            kind === 'heir' ? '[data-designated-heir]' : '[data-designated-successor]',
          );
          if (!select?.value) {
            showStatus('Сначала выберите персонажа', 3500);
            return;
          }
          if (
            kind === 'heir' &&
            !confirm('Назначение стоит 15 ОП и снизит лояльность ключевых сословий на 15 п.п. Подтвердить?')
          )
            return;
          button.disabled = true;
          try {
            await api(`my/states/${Number(state.id)}/designate`, {
              method: 'POST',
              body: JSON.stringify({kind, character_id: Number(select.value)}),
            });
            showStatus(kind === 'heir' ? 'Наследник назначен' : 'Преемник назначен', 4000);
            redraw();
          } catch (error) {
            button.disabled = false;
            showStatus(error.message, 5000);
          }
        });
    })
    .catch(error => {
      if (familyHost?.isConnected) familyHost.innerHTML = `<p class="form-message">${escape(error.message)}</p>`;
      const successionFallback = host.querySelector('[data-succession-panel]');
      if (successionFallback && /Загружаю сведения/.test(successionFallback.textContent))
        successionFallback.innerHTML =
          `<p class="form-message">Не удалось загрузить передачу власти: ` + `${escape(error.message)}` + `</p>`;
    });
}
