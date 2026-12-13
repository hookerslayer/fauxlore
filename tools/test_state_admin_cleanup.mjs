// Ретро-интерфейс: обзор государства без «Формул и источников» и без правки
// базового лимита, удаление государства — только в «Мастерская → Игроки»,
// базовый лимит правится в «Мастерская → Экономика». Тест статический: он
// сверяет исходники, а не поднятое приложение.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const ui = read('ui.js');
const viewerCss = read('viewer.css');
const retroCss = read('retro.css');

// 1. Панели «Формулы и источники» и базового лимита убраны из «Обзора».
for (const marker of ['state-formulas', 'state-formula-list', 'data-development-limit-form', 'data-development-limit-effect']) {
  assert.ok(!ui.includes(marker), `В ui.js остался след панели «Обзор»: ${marker}`);
  assert.ok(!viewerCss.includes(marker), `В viewer.css остался стиль панели: ${marker}`);
}
assert.ok(!/Формулы и источники/.test(ui), 'Подпись «Формулы и источники» осталась в коде');
assert.ok(!/Показать формулы и источники/.test(ui), 'Значения показателей всё ещё обещают раскрыть формулы');

// 2. «Обзор» сохранил сами показатели: удаляем панели, а не данные.
for (const marker of ['data-indicator="development_limit"', 'data-management-overload', 'data-state-stability', 'data-indicator-warning']) {
  assert.ok(ui.includes(marker), `В «Обзоре» пропал показатель: ${marker}`);
}

// 3. Кнопки удаления государства в разделе «Государства» больше нет, и DELETE
// вызывается ровно из одного места — обработчика Мастерской.
assert.ok(!ui.includes('id="state-delete"'), 'Кнопка «Удалить государство» осталась в карточке государства');
assert.ok(!/host\.querySelector\('#state-delete'\)/.test(ui), 'Обработчик кнопки из карточки государства остался');
const deleteCalls = [...ui.matchAll(/api\(`admin\/states\/\$\{[^}]+\}`,{method:'DELETE'/g)];
assert.equal(deleteCalls.length, 1, 'DELETE admin/states вызывается не ровно из одного места');

// 4. Удаление живёт в «Мастерская → Игроки»: колонка действий и подтверждение.
assert.ok(/async function renderAdminUsers\(panel,snapshot,refresh\)/.test(ui), 'Таблица игроков не принимает обновление после удаления');
assert.ok(ui.includes('data-master-delete-state'), 'В таблице игроков нет кнопки удаления государства');
assert.ok(/<th>Государство<\/th><th>Действие<\/th>/.test(ui), 'В таблице игроков нет колонки действия напротив государства');
assert.ok(/aria-label="Удалить государство «/.test(ui), 'У кнопки удаления нет доступного имени с названием государства');
assert.ok(/await api\(`admin\/states\/\$\{stateId\}`,{method:'DELETE'/.test(ui), 'Удаление не вызывает DELETE admin/states/{id}');
assert.ok(/Его провинции станут нейтральными, назначения игрокам удалятся, маркеры останутся без государства/.test(ui),
  'Потеряно подтверждение с последствиями удаления');
assert.ok(/emit\('map:refresh'\);\s*\n?\s*showStatus\(`Государство «\$\{stateName\}» удалено`/.test(ui),
  'После удаления не обновляется карта и нет сообщения');

// 5. Государства без игрока тоже удаляются — отдельный блок во вкладке «Игроки».
assert.ok(/async function renderUnownedStates\(panel,refresh\)/.test(ui), 'Нет блока «Государства без игрока»');
assert.ok(/filter\(row=>!\(row\.players\|\|\[\]\)\.length\)/.test(ui), 'Блок «Государства без игрока» не отбирает государства без владельца');
assert.ok(ui.includes('data-master-unowned'), 'Вкладка «Игроки» не выводит блок государств без игрока');

// 6. Базовый лимит развития перенесён в «Мастерская → Экономика».
assert.ok(/async function renderAdminDevelopmentLimit\(panel\)/.test(ui), 'Нет редактора базового лимита развития');
assert.ok(/data-master-development-limit/.test(ui), 'Редактор не подключён к вкладке «Экономика»');
const economyTab = ui.split("if(tab==='economy'){")[1]?.split('return;')[0] || '';
assert.ok(economyTab.includes('renderAdminDevelopmentLimit'), 'Экономика не вызывает редактор базового лимита');
assert.ok(/await api\(`admin\/states\/\$\{Number\(select\.value\)\}\/indicators`,{method:'PATCH',body:JSON\.stringify\(\{development_limit:Number\(input\.value\)\}\)\}\)/.test(ui),
  'Сохранение лимита не идёт через PATCH indicators');
assert.ok(!/function.*development_limit.*=.*totalDevelopment|computeDevelopmentLimit/.test(ui),
  'Клиент дублирует расчёт лимита развития');

// 7. Слежение за несохранённым полем лимита убрано из confirmLeaveEdits.
assert.ok(!/confirmLeaveEdits[\s\S]{0,400}data-development-limit-form/.test(ui),
  'confirmLeaveEdits всё ещё ищет удалённое поле лимита');

// 8. Ретро-кнопка опасного действия оформляется темой, отдельный стиль не нужен.
assert.ok(retroCss.includes('body.retro-ui .danger-button'), 'В ретро-теме пропало оформление опасной кнопки');

console.log('PASS: обзор без формул, удаление государства в «Мастерской», лимит развития в «Экономике»');
