// Проверяет целостность статического релиза перед выкладкой.
import fs from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const dir=process.argv[2];
if(!dir) throw new Error('Usage: node tools/validate_release.mjs <release-dir>');
const root=path.resolve(dir);
const tag=path.basename(root);
const fail=message=>{throw new Error(message)};
const files=new Set();
for(const entry of fs.readdirSync(root,{recursive:true,withFileTypes:true})){
  if(entry.isFile()) files.add(path.relative(root,entry.parentPath?path.join(entry.parentPath,entry.name):entry.name).replaceAll('\\','/'));
}
const js=[...files].filter(name=>name.endsWith('.js'));
for(const name of js){
  const text=fs.readFileSync(path.join(root,name),'utf8');
  for(const match of text.matchAll(/(?:from|import)\s*\(?\s*['"]\.\/([^'"?]+\.js)/g)){
    const imported=match[1];
    const resolved=path.posix.normalize(path.posix.join(path.posix.dirname(name),imported));
    if(!files.has(resolved)) fail(`${name}: отсутствует импорт ${imported}`);
  }
}

const index=fs.readFileSync(path.join(root,'index.html'),'utf8');
for(const match of index.matchAll(/<(?:script|link)[^>]+(?:src|href)="([^"]+)"/g)){
  const asset=match[1].split('?')[0];
  if(asset.startsWith('http')) continue;
  if(!files.has(asset)) fail(`index.html: отсутствует ${asset}`);
}
if(!index.includes(`viewer.js?v=${tag}`)) fail(`index.html: не обновлена версия viewer.js (${tag})`);
if(!index.includes(`viewer.css?v=${tag}`)) fail(`index.html: не обновлена версия viewer.css (${tag})`);
const viewer=fs.readFileSync(path.join(root,'viewer.js'),'utf8');
if(!viewer.includes(`from './ui.js?v=${tag}'`)) fail(`viewer.js: не обновлена версия ui.js (${tag})`);
const uiModuleFiles=['ui.js','ui-core.js','account-ui.js','economy-ui.js','economy-config-ui.js','trade-ui.js','trade-proposal-ui.js','diplomacy-ui.js','army-ui.js','army-formations-ui.js','army-exhaustion-ui.js','army-battles-ui.js','army-siege-ui.js','army-marker-ui.js','admin-ui.js','admin-modifiers-ui.js','admin-users-ui.js','admin-map-ui.js','state-ui.js','state-dynasty-ui.js','state-panels-ui.js','state-modifiers-ui.js','state-list-ui.js','state-province-names-ui.js','map-ui.js','map-actions-ui.js'];
for(const file of uiModuleFiles) if(!files.has(file)) fail(`отсутствует модуль интерфейса ${file}`);
const ui=uiModuleFiles.map(file=>fs.readFileSync(path.join(root,file),'utf8')).join('\n');
const viewerModuleFiles=['viewer.js','viewer-core.js','viewer-gl-ui.js','viewer-labels-ui.js','viewer-overlays-ui.js','viewer-draw-ui.js','viewer-military-ui.js','viewer-input-ui.js','viewer-data-ui.js'];
for(const file of viewerModuleFiles) if(!files.has(file)) fail(`отсутствует модуль карты ${file}`);
const viewerCssFiles=['viewer.css','viewer-base.css','viewer-shell.css','viewer-sections.css'];
for(const file of viewerCssFiles) if(!files.has(file)) fail(`отсутствует стиль карты ${file}`);
if(!ui.includes("from './wall.js?v=")) fail('ui.js: не найден импорт wall.js');
if(!ui.includes("from './modifier-catalog.js?v=")) fail('ui.js: не найден импорт каталога');
if(!fs.readFileSync(path.join(root,'wall.js'),'utf8').includes("from './modifier-catalog.js?v=")) fail('wall.js: не найден импорт каталога');
if(!fs.readFileSync(path.join(root,'app-config.js'),'utf8').includes("backend: 'vps-postgrest'")) fail('app-config.js: неверный backend');

const catalog=await import(pathToFileURL(path.join(root,'modifier-catalog.js')).href);
const count=Object.keys(catalog.requestedModifiers).length;
if(count!==91) fail(`каталог: ${count} ключей вместо 91`);
if(!catalog.requestedModifiers.prestige) fail('каталог: нет prestige');

for(const forbidden of ['CANDIDATE-NOT-LIVE.txt','.env','supabase/migrations']){
  if(files.has(forbidden)||[...files].some(name=>name.startsWith(forbidden+'/'))) fail(`лишний путь: ${forbidden}`);
}
console.log(`OK: ${root} — ${files.size} файлов, ${js.length} JS, ${count} модификаторов`);
