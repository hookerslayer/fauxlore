import {readViewerCss} from './css-sources.mjs';
import {compactSource, readUiSource, uiIncludes} from './ui-sources.mjs';
// Ретро-интерфейс: обзор государства без «Формул и источников» и без правки
// базового лимита, удаление государства — только в «Мастерская → Игроки»,
// базовый лимит правится в «Мастерская → Экономика». Тест статический: он
// сверяет исходники, а не поднятое приложение.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const ui = readUiSource();
const uiCode = compactSource(ui);
const viewerCss = readViewerCss();
const retroCss = read('retro.css');

// 1. Панели «Формулы и источники» и базового лимита убраны из «Обзора».
for (const marker of ['state-formulas', 'state-formula-list', 'data-development-limit-form', 'data-development-limit-effect']) {
  assert.ok(!uiIncludes(ui, marker), `В ui.js остался след панели «Обзор»: ${marker}`);
  assert.ok(!viewerCss.includes(marker), `В viewer.css остался стиль панели: ${marker}`);
}
assert.ok(!uiIncludes(ui, 'Формулы и источники'), 'Подпись «Формулы и источники» осталась в коде');
assert.ok(!uiIncludes(ui, 'Показать формулы и источники'), 'Значения показателей всё ещё обещают раскрыть формулы');

// 2. «Обзор» сохранил сами показатели: удаляем панели, а не данные.
for (const marker of ['data-indicator="development_limit"', 'data-management-overload', 'data-state-stability', 'data-indicator-warning']) {
  assert.ok(uiIncludes(ui, marker), `В «Обзоре» пропал показатель: ${marker}`);
}

// 3. Кнопки удаления государства в разделе «Государства» больше нет, и DELETE
// вызывается ровно из одного места — обработчика Мастерской.
assert.ok(!uiIncludes(ui, 'id="state-delete"'), 'Кнопка «Удалить государство» осталась в карточке государства');
assert.ok(!uiIncludes(ui, "host.querySelector('#state-delete')"), 'Обработчик кнопки из карточки государства остался');
const deleteCalls = [...uiCode.matchAll(/api\(`admin\/states\/\$\{[^}]+\}`,{method:'DELETE'/g)];
assert.equal(deleteCalls.length, 1, 'DELETE admin/states вызывается не ровно из одного места');

// 4. Удаление живёт в «Мастерская → Игроки»: колонка действий и подтверждение.
assert.ok(uiIncludes(ui, 'async function renderAdminUsers(panel,snapshot,refresh)'), 'Таблица игроков не принимает обновление после удаления');
assert.ok(uiIncludes(ui, 'data-master-delete-state'), 'В таблице игроков нет кнопки удаления государства');
assert.ok(uiIncludes(ui, '<th>Государство</th><th>Действие</th>'), 'В таблице игроков нет колонки действия напротив государства');
assert.ok(uiIncludes(ui, 'aria-label="Удалить государство «'), 'У кнопки удаления нет доступного имени с названием государства');
assert.ok(uiIncludes(ui, 'await api(`admin/states/${stateId}`,{method:\'DELETE\''), 'Удаление не вызывает DELETE admin/states/{id}');
assert.ok(uiIncludes(ui, 'Его провинции станут нейтральными, назначения игрокам удалятся, маркеры останутся без государства'),
  'Потеряно подтверждение с последствиями удаления');
assert.ok(uiIncludes(ui, 'emit(\'map:refresh\');showStatus(`Государство «${stateName}» удалено`'),
  'После удаления не обновляется карта и нет сообщения');

// 5. Государства без игрока тоже удаляются — отдельный блок во вкладке «Игроки».
assert.ok(uiIncludes(ui, 'async function renderUnownedStates(panel,refresh)'), 'Нет блока «Государства без игрока»');
assert.ok(uiIncludes(ui, 'filter(row=>!(row.players||[]).length)'), 'Блок «Государства без игрока» не отбирает государства без владельца');
assert.ok(uiIncludes(ui, 'data-master-unowned'), 'Вкладка «Игроки» не выводит блок государств без игрока');

// 6. Базовый лимит развития перенесён в «Мастерская → Экономика».
assert.ok(uiIncludes(ui, 'async function renderAdminDevelopmentLimit(panel)'), 'Нет редактора базового лимита развития');
assert.ok(uiIncludes(ui, 'data-master-development-limit'), 'Редактор не подключён к вкладке «Экономика»');
const economyTab = uiCode.split("if(tab==='economy'){")[1]?.split('return;')[0] || '';
assert.ok(economyTab.includes('renderAdminDevelopmentLimit'), 'Экономика не вызывает редактор базового лимита');
assert.ok(
  uiIncludes(ui, "await api(`admin/states/${Number(select.value)}/indicators`,{method:'PATCH',body:JSON.stringify({development_limit:Number(input.value)})"),
  'Сохранение лимита не идёт через PATCH indicators');
assert.ok(!/function[^\n]*development_limit[^\n]*=[^\n]*totalDevelopment|computeDevelopmentLimit/.test(ui),
  'Клиент дублирует расчёт лимита развития');

// 7. Слежение за несохранённым полем лимита убрано из confirmLeaveEdits.
assert.ok(!/confirmLeaveEdits[\s\S]{0,400}data-development-limit-form/.test(ui),
  'confirmLeaveEdits всё ещё ищет удалённое поле лимита');

// 8. Ретро-кнопка опасного действия оформляется темой, отдельный стиль не нужен.
assert.ok(retroCss.includes('body.retro-ui .danger-button'), 'В ретро-теме пропало оформление опасной кнопки');

console.log('PASS: обзор без формул, удаление государства в «Мастерской», лимит развития в «Экономике»');
