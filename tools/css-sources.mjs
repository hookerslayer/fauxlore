// viewer.css разбит на составные части; entry-файл только подключает их через @import.
import fs from 'node:fs';

export const VIEWER_CSS_FILES = ['viewer-base.css', 'viewer-shell.css', 'viewer-sections.css'];

export function readViewerCss() {
  return VIEWER_CSS_FILES.map(name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8')).join('');
}
