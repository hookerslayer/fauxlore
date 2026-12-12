// Ретро-режим: знак Fauxlore, светлые иконки панелей, угол для легенды,
// плашка хода без вложенной рамки и узкая шапка.
// Тест держит связку разметки (production-index), стилей (retro.css, viewer.css)
// и поведения карты (ui.js), чтобы правки не разошлись по файлам.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const index = read('vps/production-index.html');
const retro = read('retro.css');
const viewerCss = read('viewer.css');
const favicon = read('assets/favicon.svg');
const ui = read('ui.js');

// 1. Знак проекта: инлайновый SVG в цвете акцента, а не картинка favicon.
const brand = index.match(/<span class="brand-mark"[^>]*>([\s\S]*?)<\/span><span class="brand-name">/);
assert.ok(brand, 'Нет знака Fauxlore в шапке');
assert.ok(brand[1].includes('<svg'), 'Знак шапки не инлайновый SVG — акцент темы к нему не применится');
assert.ok(brand[1].includes('currentColor'), 'Знак шапки не использует currentColor');
assert.ok(!brand[1].includes('<img'), 'Знак шапки всё ещё картинка');
assert.ok(viewerCss.includes('.brand-mark{') && viewerCss.includes('color:var(--ui-accent)'), 'Знак не получает акцентный цвет');

// Favicon повторяет знак и несёт акцент проекта.
assert.ok(favicon.includes('#e7c667'), 'В favicon нет акцентного цвета проекта');
assert.ok(favicon.includes('M10 10H349.542V214.301'), 'Favicon не построен на знаке-щите');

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

// 5. Легенда и карточка делят левый нижний угол, одновременно видна одна.
const legend = retro.match(/body\.retro-ui #legend-drawer\{[^}]*\}/);
assert.ok(legend, 'Нет ретро-положения легенды');
assert.ok(legend[0].includes('left:12px') && legend[0].includes('bottom:12px'), 'Легенда не прижата к левому нижнему углу');
assert.ok(legend[0].includes('top:auto'), 'Легенда осталась привязанной к верхнему краю');
assert.ok(ui.includes('function syncLegendWithSelection()'), 'Нет согласования легенды с карточкой объекта');
assert.ok(/if\(!document\.body\.classList\.contains\('retro-ui'\)\)return/.test(ui),
  'Скрытие легенды при выделении не ограничено ретро-режимом');
assert.ok(ui.includes('syncLegendWithSelection();}'), 'Карта не вызывает согласование легенды при смене выделения');

// 6. Шапка по содержимому, но не шире окна: внутренние элементы не должны вылазить.
const header = retro.match(/body\.retro-ui \.app-header\{[^}]*\}/);
assert.ok(header, 'Нет ретро-правил шапки');
assert.ok(header[0].includes('width:max-content'), 'Шапка по-прежнему растянута на всю ширину');
assert.ok(header[0].includes('max-width:calc(100vw - 16px)'), 'Шапка не ограничена шириной окна');
assert.ok(header[0].includes('right:auto'), 'Шапка осталась растянутой между краями');

console.log('PASS: ретро-шапка, знак, иконки, легенда и карточка согласованы');
