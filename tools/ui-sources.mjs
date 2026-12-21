// Общие исходники клиентского интерфейса для статических проверок.
// ui.js разбит по разделам, поэтому проверки ищут код по всем модулям интерфейса.
import fs from 'node:fs';

export const UI_MODULE_FILES = [
  'ui-core.js',
  'economy-ui.js',
  'economy-config-ui.js',
  'trade-ui.js',
  'trade-proposal-ui.js',
  'diplomacy-ui.js',
  'army-ui.js',
  'army-formations-ui.js',
  'army-exhaustion-ui.js',
  'army-battles-ui.js',
  'army-siege-ui.js',
  'army-marker-ui.js',
  'admin-map-ui.js',
  'admin-ui.js',
  'admin-modifiers-ui.js',
  'admin-users-ui.js',
  'state-ui.js',
  'state-dynasty-ui.js',
  'state-panels-ui.js',
  'state-modifiers-ui.js',
  'state-list-ui.js',
  'state-province-names-ui.js',
  'map-ui.js',
  'map-actions-ui.js',
  'account-ui.js',
  'ui.js',
];

export function readUiModule(name) {
  return fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
}

export function readUiFiles() {
  return Object.fromEntries(UI_MODULE_FILES.map(name => [name, readUiModule(name)]));
}

export function readUiSource() {
  return UI_MODULE_FILES.map(readUiModule).join('\n');
}

// Форматирование меняет пробелы и переносы, но не токены кода. Для проверок
// «есть ли такая конструкция» пробелы между токенами несущественны.
export function compactSource(source) {
  return String(source).replace(/\s+/g, '');
}

// Длинные строки после форматирования разбиты на склеенные литералы:
// 'часть1' + 'часть2'. Для поиска исходной строки склеиваем их обратно.
export function mergeSplitLiterals(source) {
  let previous;
  let text = String(source);
  do {
    previous = text;
    text = text.replace(/'((?:\\.|[^'\\])*)'\s*\+\s*'((?:\\.|[^'\\])*)'/g, (_, a, b) => `'${a}${b}'`);
    text = text.replace(/"((?:\\.|[^"\\])*)"\s*\+\s*"((?:\\.|[^"\\])*)"/g, (_, a, b) => `"${a}${b}"`);
    text = text.replace(/`((?:\\.|[^`\\])*)`\s*\+\s*`((?:\\.|[^`\\])*)`/g, (match, a, b) =>
      a.includes('${') || b.includes('${') ? match : `\`${a}${b}\``,
    );
  } while (text !== previous);
  return text;
}

export function uiIncludes(source, needle) {
  const compactNeedle = compactSource(needle);
  const merged = mergeSplitLiterals(source);
  // В старых проверках обращения к состоянию записаны без общего объекта ui,
  // а вызовы оболочки — без uiActions. Оставляем обе формы читаемыми.
  const legacy = merged.replace(/\buiActions\./g, '').replace(/\bui\.(?=[A-Za-z_$])/g, '');
  return compactSource(merged).includes(compactNeedle) || compactSource(legacy).includes(compactNeedle);
}
