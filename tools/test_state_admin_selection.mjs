// Администратор выбирает государство из бокового списка; отдельный список государств
// в разделе «Государство» не показывается, при входе открывается «Обзор» выбранного.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const ui = fs.readFileSync(new URL('../ui.js', import.meta.url), 'utf8');

assert.ok(!ui.includes('data-open-state'), 'Остался список государств с кнопками открытия');
assert.ok(!ui.includes('class="state-list-row"'), 'Остались строки списка государств');
assert.ok(!ui.includes('id="state-back"'), 'Осталась кнопка возврата к списку государств');
assert.ok(!ui.includes('id="state-create-toggle"'), 'Осталась кнопка переключения списка и формы');
assert.ok(!ui.includes('const stateList=stateRows.map('), 'Старый список государств всё ещё строится');
assert.ok(ui.includes("renderMenu(user?.role==='admin'?'Статистика':lastStateSection)"), 'Переход в «Государство» у администратора не открывает «Статистику»');
assert.ok(ui.includes("if(!stateId||!stateRows.some(row=>Number(row.id)===stateId))stateId=Number(stateRows[0]?.id)||null;"), 'Не выбирается первое государство из списка по умолчанию');
assert.ok(ui.includes("if(!create&&!stateRows.some(row=>Number(row.id)===Number(selectedId))&&stateRows.length)selectedId=stateRows[0].id;"), 'Нет подстановки первого государства при открытии раздела');
assert.ok(ui.includes('id="state-create-open"') && ui.includes('id="state-create-cancel"'), 'Создание NPC государства стало недоступно');
assert.ok(ui.includes("renderMenu(STATE_SECTIONS.includes(lastAdminStateTab)?lastAdminStateTab:'Статистика')"), 'Смена государства в боковом списке сбрасывает подраздел');
assert.ok(ui.includes("renderStatesContent(host,stateId,tab);"), 'Государство из бокового списка не открывается в карточке');
assert.ok(ui.includes("renderStatesContent(host,created.id,'Статистика',false)"), 'После создания NPC государство не открывается');
assert.ok(ui.includes("void loadRetroShellStates();"), 'Боковой список не обновляется из основного меню');

console.log('PASS: выбор государства администратором только из бокового списка, «Обзор» по умолчанию');
