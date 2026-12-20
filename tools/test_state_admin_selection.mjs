import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Администратор выбирает государство из бокового списка; отдельный список государств
// в разделе «Государство» не показывается, при входе открывается «Обзор» выбранного.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const ui = readUiSource();

assert.ok(!uiIncludes(ui, 'data-open-state'), 'Остался список государств с кнопками открытия');
assert.ok(!uiIncludes(ui, 'class="state-list-row"'), 'Остались строки списка государств');
assert.ok(!uiIncludes(ui, 'id="state-back"'), 'Осталась кнопка возврата к списку государств');
assert.ok(!uiIncludes(ui, 'id="state-create-toggle"'), 'Осталась кнопка переключения списка и формы');
assert.ok(!uiIncludes(ui, 'const stateList=stateRows.map('), 'Старый список государств всё ещё строится');
assert.ok(uiIncludes(ui, "renderMenu(user?.role==='admin'?'Статистика':lastStateSection)"), 'Переход в «Государство» у администратора не открывает «Статистику»');
assert.ok(uiIncludes(ui, "if(!stateId||!stateRows.some(row=>Number(row.id)===stateId))stateId=Number(stateRows[0]?.id)||null;"), 'Не выбирается первое государство из списка по умолчанию');
assert.ok(uiIncludes(ui, "if(!create&&!stateRows.some(row=>Number(row.id)===Number(selectedId))&&stateRows.length)selectedId=stateRows[0].id;"), 'Нет подстановки первого государства при открытии раздела');
assert.ok(uiIncludes(ui, 'id="state-create-open"') && uiIncludes(ui, 'id="state-create-cancel"'), 'Создание NPC государства стало недоступно');
assert.ok(uiIncludes(ui, "renderMenu(STATE_SECTIONS.includes(lastAdminStateTab)?lastAdminStateTab:'Статистика')"), 'Смена государства в боковом списке сбрасывает подраздел');
assert.ok(uiIncludes(ui, "renderStatesContent(host,stateId,tab);"), 'Государство из бокового списка не открывается в карточке');
assert.ok(uiIncludes(ui, "renderStatesContent(host,created.id,'Статистика',false)"), 'После создания NPC государство не открывается');
assert.ok(uiIncludes(ui, "void loadRetroShellStates();"), 'Боковой список не обновляется из основного меню');

console.log('PASS: выбор государства администратором только из бокового списка, «Обзор» по умолчанию');
