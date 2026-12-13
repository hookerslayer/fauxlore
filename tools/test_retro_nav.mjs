// Навигация ретро-каркаса: порядок разделов не должен отличаться от шапки карты,
// боковое меню не дублирует навигацию на Стене и в Правилах, вкладки Мастерской
// живут в этом меню, а кот со Стены удалён из кода.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const index = read('vps/production-index.html');
const ui = read('ui.js');
const wall = read('wall.js');
const viewerCss = read('viewer.css');
const shellCss = read('retro-shell.css');
const build = read('tools/build_supabase_site.py');

// 1. Один порядок разделов: шапка карты — источник, каркас не дублирует свою полосу.
const headerOrder = [...index.matchAll(/data-top-view="([a-z]+)"/g)].map(match => match[1]);
assert.deepEqual(headerOrder, ['map', 'wall', 'state', 'rules'], 'Порядок разделов в шапке карты изменился');
assert.ok(!ui.includes('retro-appbar') && !ui.includes('retro-navbar'), 'У ретро-каркаса снова своя верхняя полоса');
assert.ok(!shellCss.includes('.retro-appbar'), 'Стили отдельной полосы каркаса остались');
assert.ok(!shellCss.includes('body.retro-shell-on .app-header{display:none}'), 'Шапка снова скрывается в ретро-режиме');
assert.ok(shellCss.includes('inset:var(--app-header-height) 0 0'), 'Каркас не начинается под общей шапкой');

// 2. Боковое меню: государство, Мастерская или ничего.
assert.ok(/function retroSidebarMode\(\)/.test(ui), 'Нет выбора режима бокового меню');
assert.ok(/activeMenuSection==='Мастерская'\)return 'master'/.test(ui), 'Мастерская не переводит меню в режим вкладок');
assert.ok(/activeMenuSection==='Стена'\|\|activeMenuSection==='Правила и механики'\)return 'none'/.test(ui),
  'На Стене и в Правилах боковое меню не отключается');
assert.ok(ui.includes("classList.toggle('retro-no-sidebar'"), 'Каркас не сообщает об отсутствии бокового меню');
assert.ok(shellCss.includes('#retro-shell.retro-no-sidebar .retro-sidebar{display:none}'),
  'Боковое меню не скрывается');
assert.ok(shellCss.includes('#retro-shell.retro-no-sidebar .retro-body{grid-template-columns:minmax(0,1fr)}'),
  'Рабочая область не занимает всю ширину без меню');

// 3. Вкладки Мастерской переехали в боковое меню и не дублируются в странице.
assert.ok(ui.includes('MASTER_TABS_ADMIN') && ui.includes('data-retro-master='), 'Вкладки Мастерской не попали в меню');
assert.ok(ui.includes(".master-tabs [data-master-tab=\"${button.dataset.retroMaster}\"]"),
  'Кнопка меню не переключает вкладку Мастерской');
assert.ok(shellCss.includes('body.retro-shell-on .master-tabs,') && shellCss.includes('display:none'),
  'Вкладки Мастерской остались в самой странице');

// 4. Лента Стены шире: предел читаемой колонки 800–900 px.
const wallPage = viewerCss.match(/\.wall-page\{[^}]*\}/);
assert.ok(wallPage, 'Нет правил страницы Стены');
assert.ok(wallPage[0].includes('max-width:1200px'), 'Страница Стены не рассчитана на колонку тем и ленту');
assert.ok(/\.wall-layout\{display:grid;grid-template-columns:240px minmax\(0,1fr\)/.test(viewerCss), 'Темы Стены не вынесены в левое меню');

// 5. Кот со Стены удалён полностью.
assert.ok(!fs.existsSync(new URL('../wall-cat.js', import.meta.url)), 'Файл wall-cat.js остался');
for (const [name, text] of Object.entries({ 'ui.js': ui, 'wall.js': wall, 'viewer.css': viewerCss, 'build': build })) {
  assert.ok(!/wall-cat\.js|mountWallCat|'wall:cat'|\.wall-cat/.test(text), `В ${name} остались следы кота`);
}

console.log('PASS: порядок разделов, боковое меню и лента Стены согласованы');
