// Счётчик Яндекс Метрики должен подключаться на входе приложения до его разметки.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const html = read('vps/production-index.html');
const counterStart = html.indexOf('<!-- Yandex.Metrika counter -->');
const counterEnd = html.indexOf('<!-- /Yandex.Metrika counter -->');

assert.ok(counterStart > html.indexOf('<body'), 'Счётчик Метрики должен быть внутри body');
assert.ok(counterEnd > counterStart, 'Нет закрывающего маркера счётчика Метрики');
assert.ok(counterStart < html.indexOf('<canvas id="map"'), 'Счётчик Метрики должен загружаться до разметки приложения');
assert.ok(counterStart < html.indexOf('<script src="app-config.js'), 'Счётчик Метрики должен загружаться до скриптов приложения');

const counter = html.slice(counterStart, counterEnd);
assert.equal((html.match(/<!-- Yandex\.Metrika counter -->/g) || []).length, 1, 'Счётчик Метрики должен быть подключён один раз');
assert.ok(counter.includes("'https://mc.yandex.ru/metrika/tag.js?id=115267559', 'ym'"), 'Неверный адрес или имя счётчика Метрики');
assert.ok(counter.includes("ym(115267559, 'init', {ssr:true, webvisor:true, clickmap:true, ecommerce:\"dataLayer\", referrer: document.referrer, url: location.href, accurateTrackBounce:true, trackLinks:true});"), 'Параметры инициализации счётчика Метрики изменились');
assert.ok(counter.includes('<noscript><div><img src="https://mc.yandex.ru/watch/115267559" style="position:absolute; left:-9999px;" alt="" /></div></noscript>'), 'Нет резервного пикселя счётчика Метрики для браузеров без JavaScript');

console.log('PASS: счётчик Яндекс Метрики подключён в production-index');
