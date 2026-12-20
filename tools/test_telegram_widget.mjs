import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Плавающее окно Telegram-чата на карте: раскрыто на широком экране, свёрнуто
// в кнопку на телефоне, сворачивается крестиком и запоминает выбор.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const html = read('vps/production-index.html');
const css = read('retro.css');
const ui = readUiSource();

// 1. Разметка окна с нужной ссылкой и иконкой Telegram.
assert.ok(html.includes('id="telegram-widget"'), 'Нет окна Telegram на карте');
assert.ok(html.includes('Telegram-чат для игроков'), 'Нет заголовка окна');
assert.ok(html.includes('https://t.me/+I01abVgXHTVjYTUy'), 'Ссылка на чат не совпадает');
assert.ok(html.includes('class="telegram-widget-toggle"'), 'Нет свёрнутой кнопки');
assert.ok(html.includes('data-telegram-close'), 'Нет кнопки сворачивания');
assert.ok((html.match(/class="telegram-widget-icon"/g) || []).length >= 1, 'Нет иконки Telegram');
assert.ok(html.includes('target="_blank"') && html.includes('rel="noopener noreferrer"'), 'Ссылка открывается небезопасно');
// Окно по умолчанию свёрнуто в разметке, чтобы на телефоне не мелькало раскрытым.
assert.ok(/class="telegram-widget-panel"[^>]*\bhidden\b/.test(html), 'Панель по умолчанию не скрыта');
assert.ok(/class="telegram-widget-toggle"[^>]*>\s*<svg/.test(html), 'Кнопка-иконка не свёрнута в разметке');

// 2. Поведение: ширина экрана, крестик, кнопка, запоминание выбора.
const init = ui.slice(ui.indexOf('function initTelegramWidget()'), ui.indexOf('export function initUI'));
assert.ok(uiIncludes(init, "matchMedia('(max-width:760px)')"), 'Не определяется телефонная ширина');
assert.ok(uiIncludes(init, "stored==='1'||stored==='0'"), 'Не читается сохранённый выбор');
assert.ok(uiIncludes(init, "let open=explicit?stored==='1':!phone.matches;"), 'По умолчанию окно не зависит от ширины экрана');
assert.ok(uiIncludes(init, "localStorage.setItem(key,value?'1':'0')"), 'Выбор не запоминается');
assert.ok(uiIncludes(init, '[data-telegram-close]') && uiIncludes(init, 'setOpen(false)'), 'Крестик не сворачивает окно');
assert.ok(uiIncludes(init, "toggle.addEventListener('click',()=>setOpen(true))"), 'Кнопка не разворачивает окно');
assert.ok(uiIncludes(ui, 'initTelegramWidget();'), 'Окно не инициализируется');

// 3. Стили: только карта, нижний правый угол, телефонная кнопка.
assert.ok(css.includes('.telegram-widget{position:fixed;right:12px;bottom:12px'), 'Окно не в правом нижнем углу');
assert.ok(css.includes('body:not([data-view="map"]) .telegram-widget{display:none}'), 'Окно не скрыто вне карты');
assert.ok(css.includes('.telegram-widget-toggle svg{width:26px;height:26px;fill:currentColor}'), 'Иконка кнопки не задана');
assert.ok(css.includes('.telegram-widget-panel[hidden],.telegram-widget-toggle[hidden]{display:none}'), 'Скрытые состояния не работают');

console.log('PASS: окно Telegram-чата на карте');
