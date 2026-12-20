import {readViewerSource, viewerIncludes} from './viewer-sources.mjs';
import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Конструктор событий выбирает провинцию кликом по карте, а не списком.
// Тест держит связку трёх файлов: local-events (кнопка и черновик),
// viewer (режим выбора и событие о выбранной провинции) и ui (переходы).
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const events = read('local-events.js');
const viewer = readViewerSource();
const ui = readUiSource();

assert.ok(events.includes('data-pick-province'), 'Нет кнопки выбора провинции на карте');
assert.ok(!/<select name="province_id"/.test(events), 'Провинция всё ещё выбирается из списка');
assert.ok(events.includes('type="hidden" name="province_id"'), 'Нет скрытого поля провинции');
assert.ok(events.includes("'local-event:pick'"), 'Форма не включает режим выбора на карте');
assert.ok(events.includes("'local-event:province-picked'"), 'Форма не принимает выбранную провинцию');
assert.ok(events.includes('eventDraft'), 'Нет черновика, переживающего переход на карту');

assert.ok(viewerIncludes(viewer, "addEventListener('local-event:pick'"), 'Карта не включает режим выбора');
assert.ok(viewerIncludes(viewer, "'local-event:province-picked'"), 'Карта не сообщает выбранную провинцию');
assert.ok(viewerIncludes(viewer, 'eventProvincePick'), 'Нет состояния режима выбора');

assert.ok(uiIncludes(ui, "addEventListener('ui:show-map'"), 'Нет перехода на карту из панели');
assert.ok(uiIncludes(ui, "addEventListener('ui:open-profile'"), 'Нет возврата к форме после выбора');
console.log('PASS: провинция для события выбирается кликом по карте');
