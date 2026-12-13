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
const sidebarMode = ui.split('function retroSidebarMode')[1]?.split('\n}')[0] || '';
assert.ok(/Стена/.test(sidebarMode) && /Правила и механики/.test(sidebarMode) && /'none'/.test(sidebarMode),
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

// 6. Телефон: меню — горизонтальная полоса, прокрутка сбрасывается, у карты нет чёрных полей.
const viewer = read('viewer.js');
assert.ok(shellCss.includes('@media(max-width:760px)'), 'Нет мобильных правил ретро-каркаса');
assert.ok(/\.retro-sidebar\{[\s\S]{0,160}display:flex/.test(shellCss), 'Боковое меню не становится полосой на телефоне');
assert.ok(shellCss.includes('overflow-x:auto;overflow-y:hidden'), 'Полоса разделов не прокручивается вбок');
assert.ok(ui.includes('retro-nav-sections') && ui.includes('retro-nav-site'), 'Полоса не различает разделы и пункты сайта');
assert.ok(ui.includes("document.querySelector('#retro-main')?.scrollTo"), 'Прокрутка не сбрасывается при смене раздела');
assert.ok(ui.includes('retro-nav button.active') && ui.includes('scrollIntoView'), 'Активный раздел не прокручивается в полосе');
assert.ok(viewer.includes('vec4(.282353,.388235,.439216,1.)'), 'За границей карты снова чёрный фон');

// 7. Телефон: разделы и вкладки Мастерской — выпадающий список, а не полоса кнопок.
assert.ok(ui.includes('retro-section-select'), 'Нет выпадающего списка разделов для телефона');
assert.ok(ui.includes("host.querySelector('.retro-section-select')?.addEventListener('change'"),
  'Список разделов не переключает вкладку');
assert.ok(shellCss.includes('.retro-nav-sections,') && shellCss.includes('.retro-nav-master{display:none}'),
  'Полоса кнопок не скрывается на телефоне');
assert.ok(/\.retro-section-select\{display:none\}/.test(shellCss), 'Список разделов виден и на широком экране');

// 8. Шапка телефона: все утилиты расставлены, высота применяется к body.
assert.ok(viewerCss.includes('#header-changelog{grid-column:3'), '«История» не расставлена в шапке телефона');
assert.ok(viewerCss.includes('#header-master{grid-column:5'), '«Мастерская» не расставлена в шапке телефона');
assert.ok(ui.includes('for(const node of [root,body])'), 'Высота шапки не применяется к body — каркас съезжает');

// 9. Вкладки военного дела не скрываются вместе с разделами государства.
assert.ok(ui.includes('state-subtabs state-section-tabs'), 'Навигация разделов государства без своего класса');
assert.ok(shellCss.includes('.retro-main .state-section-tabs'), 'Ретро не скрывает навигацию разделов государства');
assert.ok(!shellCss.includes('.retro-main .state-subtabs'), 'Ретро скрывает все подвкладки, включая военное дело');

// 10. Широкие таблицы прокручиваются внутри себя, шрифт един, матрица убрана.
assert.ok(viewerCss.includes('.table-scroll{max-width:100%;min-width:0;'), 'Таблица снова растягивает страницу');
assert.ok(viewerCss.includes('.state-detail>*{min-width:0}'), 'Сетка раздела не даёт таблицам сжиматься');
assert.ok(viewerCss.includes('white-space:normal;line-height:1.25'), 'Шапка «Название провинции» снова вылезает за плашку');
assert.ok(!ui.includes('renderDiplomacyMatrix') && !ui.includes('data-diplomacy-tab="matrix"'), 'Матрица отношений вернулась');
assert.ok(read('retro.css').includes('font-family:"Fauxlore Mono"') && read('retro.css').includes('@font-face'),
  'Нет локального шрифта для латиницы и кириллицы');
assert.ok(fs.existsSync(new URL('../assets/fonts/ibm-plex-mono-400-cyrillic.woff2', import.meta.url)),
  'Файл шрифта с кириллицей не собран');

// 11. Оформление одно: класс стоит в разметке, переключателя и обычной темы нет.
assert.ok(index.includes('<body class="retro-ui"'), 'Класс оформления не выставлен в разметке');
assert.ok(!ui.includes('fauxlore_retro'), 'Остался ключ переключателя темы');
assert.ok(!ui.includes('data-retro-toggle'), 'Остался переключатель темы');
assert.ok(!ui.includes("['appearance'"), 'Вкладка «Интерфейс» с переключателем осталась');
assert.ok(!ui.includes('applyRetroTheme'), 'Осталась функция переключения темы');

console.log('PASS: порядок разделов, боковое меню и лента Стены согласованы');
