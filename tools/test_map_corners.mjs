import {readViewerCss} from './css-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Ретро-режим: знак Fauxlore, светлые иконки панелей, угол для легенды,
// плашка хода без вложенной рамки и шапка, сжатая по высоте.
// Тест держит связку разметки (production-index), стилей (retro.css, viewer.css)
// и поведения карты (ui.js), чтобы правки не разошлись по файлам.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const index = read('vps/production-index.html');
const retro = read('retro.css');
const viewerCss = readViewerCss();
const favicon = read('assets/favicon.svg');
const ui = readUiSource();

// 1. Знак проекта: инлайновый SVG в цвете акцента, а не картинка favicon.
const brand = index.match(/<span class="brand-mark"[^>]*>([\s\S]*?)<\/span><span class="brand-name">/);
assert.ok(brand, 'Нет знака Fauxlore в шапке');
const mark = brand[1];
assert.ok(mark.includes('<svg'), 'Знак шапки не инлайновый SVG — акцент темы к нему не применится');
assert.ok(mark.includes('currentColor'), 'Знак шапки не использует currentColor');
assert.ok(!mark.includes('<img'), 'Знак шапки всё ещё картинка');
assert.ok(viewerCss.includes('.brand-mark{') && viewerCss.includes('color:var(--ui-accent)'), 'Знак не получает акцентный цвет');

// Полоса с ромбами залита акцентом, ромбы — вырезы, континент залит, а не обводка.
assert.ok(/fill="currentColor" fill-rule="evenodd"/.test(mark), 'Полоса с ромбами не залита вырезами (evenodd)');
const continent = mark.match(/<path d="M37\.5 130\.208[^>]*>/);
assert.ok(continent, 'В знаке нет контура континента');
assert.ok(continent[0].includes('fill="currentColor"'), 'Континент остался только обводкой, без заливки');

// Favicon повторяет знак, без чёрной подложки, и несёт акцент проекта.
assert.ok(favicon.includes('#e7c667'), 'В favicon нет акцентного цвета проекта');
assert.ok(favicon.includes('M10 10H349.542V214.301'), 'Favicon не построен на знаке-щите');
assert.ok(/fill="#e7c667" fill-rule="evenodd"/.test(favicon), 'В favicon полоса с ромбами не залита вырезами');
assert.ok(!/<rect/.test(favicon), 'У favicon осталась чёрная подложка за знаком');

// Знак стал крупнее: 34 px в обычной теме, 28 px в ретро.
assert.ok(/\.brand-mark\{[^}]*width:34px/.test(viewerCss), 'Знак в шапке не увеличен');
assert.ok(/body\.retro-ui \.brand-mark\{width:28px/.test(retro), 'Знак в ретро-режиме не увеличен');

// 2. Иконки панелей карты светлее фона: чёрный stroke внутри <img> осветляется фильтром.
assert.ok(/body\.retro-ui \.dock-button:not\(\.active\) img\{filter:invert\(/.test(retro),
  'Иконки панелей в ретро-режиме не осветляются');

// 3. Плашка хода без вложенной «выпирающей» плашки на тексте.
const calendar = retro.match(/body\.retro-ui #calendar-toggle\{[^}]*\}/);
assert.ok(calendar, 'Нет правил кнопки календаря в ретро-режиме');
assert.ok(calendar[0].includes('box-shadow:none'), 'Кнопка календаря сохраняет вложенную тень');

// 4. Карточка объекта без надзаголовка: название стоит в строке заголовка.
assert.ok(/<section id="selection"[^>]*><header><h2 id="selection-title">/.test(index),
  'Название объекта не перенесено в строку заголовка карточки');
assert.ok(!index.includes('ВЫБРАННЫЙ ОБЪЕКТ'), 'Надзаголовок «Выбранный объект» остался');
assert.ok(viewerCss.includes('.selection header h2{flex:1'), 'Название объекта не занимает строку заголовка');

// 5. Легенда и карточка делят левый нижний угол и растут вверх под содержимое.
const legend = retro.match(/body\.retro-ui #legend-drawer\{[^}]*\}/);
assert.ok(legend, 'Нет ретро-положения легенды');
assert.ok(legend[0].includes('left:12px') && legend[0].includes('bottom:12px'), 'Легенда не прижата к левому нижнему углу');
assert.ok(legend[0].includes('top:auto'), 'Легенда осталась привязанной к верхнему краю');
assert.ok(legend[0].includes('max-height:calc(100dvh - var(--app-header-height) - 24px)'),
  'Легенда ограничена по высоте вместо свободного места над ней');
const card = retro.match(/body\.retro-ui \.selection\{[^}]*\}/);
assert.ok(card, 'Нет ретро-размера карточки объекта');
assert.ok(card[0].includes('max-height:calc(100dvh - var(--app-header-height) - 24px)'),
  'Карточка объекта прокручивается вместо роста вверх');
assert.ok(uiIncludes(ui, 'function syncLegendWithSelection()'), 'Нет согласования легенды с карточкой объекта');
assert.ok(!uiIncludes(ui, "classList.contains('retro-ui'))return"),
  'Согласование легенды снова ограничено переключателем темы');
assert.ok(uiIncludes(ui, 'syncLegendWithSelection();}'), 'Карта не вызывает согласование легенды при смене выделения');
assert.ok(uiIncludes(ui, "legendButton.style.display=cardOpen?'none':''"), 'Кнопка легенды не скрывается под карточкой провинции');

// 6. Шапка на всю ширину, но по высоте — под содержимое.
assert.ok(/body\.retro-ui \.header-resource img\{[^}]*invert\(72%\)/.test(retro), 'Иконки ресурсов не окрашены акцентным цветом');
const header = retro.match(/body\.retro-ui \.app-header\{[^}]*\}/);
assert.ok(header, 'Нет ретро-правил шапки');
assert.ok(header[0].includes('height:auto'), 'Шапка осталась фиксированной высоты');
assert.ok(!header[0].includes('width:max-content'), 'Шапка сужена по длине вместо высоты');
assert.ok(!header[0].includes('right:auto'), 'Шапку сдвинули по горизонтали');
assert.ok(uiIncludes(ui, 'function syncHeaderHeight()'), 'Нет передачи реальной высоты шапки раскладке');
assert.ok(uiIncludes(ui, 'const height=Math.ceil(header.getBoundingClientRect().height)'),
  'Высота шапки не измеряется по содержимому');
assert.ok(uiIncludes(ui, 'for(const node of [root,body])'),
  'Высота шапки не применяется к body — каркас и страница съезжают');

console.log('PASS: ретро-шапка, знак, иконки, легенда и карточка согласованы');
