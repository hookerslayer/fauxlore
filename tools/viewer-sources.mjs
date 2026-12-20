// viewer.js разбит на модули карты; статические проверки читают их вместе.
import fs from 'node:fs';
import {compactSource, mergeSplitLiterals} from './ui-sources.mjs';

export const VIEWER_MODULE_FILES = [
  'viewer-core.js',
  'viewer-gl-ui.js',
  'viewer-labels-ui.js',
  'viewer-overlays-ui.js',
  'viewer-draw-ui.js',
  'viewer-military-ui.js',
  'viewer-input-ui.js',
  'viewer-data-ui.js',
  'viewer.js',
];

export function readViewerSource() {
  return VIEWER_MODULE_FILES.map(name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8')).join('\n');
}

export function viewerIncludes(source, needle) {
  const compactNeedle = compactSource(needle);
  const merged = mergeSplitLiterals(source);
  // В тестах состояние карты ещё записано без префикса viewerState.
  const legacy = merged.replace(/\b(viewerState|viewerActions)\./g, '');
  return compactSource(merged).includes(compactNeedle) || compactSource(legacy).includes(compactNeedle);
}
