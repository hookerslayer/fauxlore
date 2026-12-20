import {readUiSource, uiIncludes} from './ui-sources.mjs';
// Откат строительства: серверная функция возврата, RPC, панель и сборка.
import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const schema = read('supabase/schema.sql');
const schemaLower = schema.toLowerCase();

assert.ok(schemaLower.includes('function fauxlore.admin_rollback_api'), 'Нет RPC отката');
assert.ok(schemaLower.includes('function fauxlore.refund_state_cash'), 'Нет функции возврата денег');
assert.ok(schema.includes("'admin_refund'"), 'Возврат не пишется в журнал бюджета');
assert.ok(schemaLower.includes('grant all on function fauxlore.admin_rollback_api'), 'RPC недоступен вошедшим пользователям');
assert.ok(schema.includes("'cancel_port_project'") && schema.includes("'cancel_port'") && schema.includes("'cancel_garrison_project'"),
  'Нет отмены порта, сноса порта или отмены укрепления');

const client = read('vps-postgrest-client.js');
assert.ok(client.includes("'admin_rollback_api'"), 'RPC не разрешён в клиенте vps-postgrest');

const bridge = read('vps/postgrest_bridge.py');
assert.ok(bridge.includes("'admin_rollback_api'"), 'RPC не разрешён в серверном мосте PostgREST');

const wrappers = read('supabase/migrations/20261107194500_public_rpc_wrappers.sql');
assert.ok(wrappers.includes('function public.admin_rollback_api'), 'Нет публичной обёртки для PostgREST');

const api = read('supabase-api.js');
assert.ok(api.includes('export async function adminRollbackApi'), 'Нет обёртки adminRollbackApi');

const ui = readUiSource();
assert.ok(uiIncludes(ui, 'renderAdminRollback') && uiIncludes(ui, 'data-master-rollback'), 'Панель отката не подключена к профилю');

const panel = read('admin-rollback-ui.js');
assert.ok(panel.includes("'cancel_port_project'"), 'Панель не отменяет строительство порта');
assert.ok(panel.includes("'cancel_port'"), 'Панель не сносит построенный порт');

const build = read('tools/build_supabase_site.py');
assert.ok(build.includes("'admin-rollback-ui.js'"), 'Модуль не попадает в публичную сборку');
console.log('PASS: откат строительства с компенсацией связан от схемы до панели');
