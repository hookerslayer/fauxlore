// Проверяет серверную форму отчёта на реальном рендере: кубики, подписи,
// экранирование и действия. Формулы и исходы здесь не рассчитываются.
import assert from 'node:assert/strict';
import fs from 'node:fs';

globalThis.window = {
  FAUXLORE_CONFIG: {backend: 'vps-postgrest'},
  addEventListener() {},
  dispatchEvent() {},
  innerWidth: 1200,
  innerHeight: 800,
};
globalThis.document = {};
globalThis.matchMedia = () => ({matches: false});
const m = await import('../army-battles-ui.js');
const battleSource = fs.readFileSync(new URL('../army-battles-ui.js', import.meta.url), 'utf8');
const uiVersion = battleSource.match(/from '\.\/ui-core\.js\?v=([^']+)'/)?.[1];
const {ui} = await import(`../ui-core.js?v=${uiVersion}`);
const report = {
  id: 7,
  province_id: 42,
  province_name: '<img src=x onerror=alert(1)>',
  domain: 'land',
  status: 'resolved',
  year: 1468,
  turn: 17,
  resolved_year: 1468,
  resolved_turn: 17,
  terrain: {landform: 'forest', relief: 'hills', weather: null, assault_penalty: 0.15},
  attacker_state_id: 1,
  attacker_state_name: 'Альфа',
  defender_state_id: 2,
  defender_state_name: 'Бета',
  winner_state_id: 1,
  winner_state_name: 'Альфа',
  retreat_province_name: 'Тихий луг',
  participants: [
    {
      formation_id: 11,
      state_id: 1,
      side: 'attacker',
      passenger: false,
      formation_name: 'Первая армия',
      commander_name: 'Иван',
      commander_fate: 'alive',
      current_units: [{name: 'Копейщик', quantity: 300}],
      initial_combat_models: 300,
      losses: {people_lost: 117, combat_models_lost: 117, unit_losses: [{name: 'Копейщик', lost: 117}]},
    },
    {
      formation_id: 12,
      state_id: 2,
      side: 'defender',
      passenger: false,
      formation_name: 'Вторая армия',
      commander_name: null,
      commander_fate: null,
      current_units: [{name: 'Копейщик', quantity: 300}],
      initial_combat_models: 300,
      losses: {people_lost: 117, combat_models_lost: 117, unit_losses: [{name: 'Копейщик', lost: 117}]},
    },
  ],
  rounds: [1, 2].map(n => ({
    round_no: n,
    attacker_die: n + 1,
    defender_die: n + 2,
    attacker_luck: 1.01,
    defender_luck: 1.02,
    attacker_power: 340.4,
    defender_power: 310.1,
    attacker_losses: 8,
    defender_losses: 10,
    morale_attacker_after: 75,
    morale_defender_after: 68,
  })),
};
const html = m.renderBattleReportMarkup(report, 1);
assert.ok(html.includes('Победа'));
assert.ok(html.includes('Тихий луг'));
assert.ok(html.includes('Раунд 1'));
assert.ok(html.includes('battle-die'));
assert.ok(html.includes('aria-label="Атакующий, раунд 1: кубик 2, множитель 1,01"'));
assert.ok(html.includes('&lt;img src=x onerror=alert(1)&gt;'));
assert.ok(!html.includes('<img src=x'));
assert.ok(html.includes('117'));
const card = m.mapPopoverMarkup(report, 1);
assert.ok(card.includes('Открыть отчёт'));
assert.ok(card.includes('Победа'));
const list = m.renderBattleListMarkup(
  {
    battles: [
      {
        id: 7,
        province_name: 'Поле',
        domain: 'land',
        year: 1468,
        turn: 17,
        status: 'resolved',
        outcome: 'victory',
        opponent_name: 'Бета',
        people_lost: 117,
        commander_dead: false,
      },
    ],
  },
  1,
);
assert.ok(list.includes('Победа'));
assert.ok(list.includes('data-open-battle="7"'));
const pendingHtml = m.renderBattleReportMarkup({...report, status: 'pending', rounds: [], participants: []}, 1);
assert.ok(pendingHtml.includes('Раунды и броски появятся после автоматического расчёта'));
assert.ok(!pendingHtml.includes('не было боеспособных частей'));
const neutralReport = {...report, attacker_state_id: null, defender_state_id: 2, attacker_state_name: 'Нейтральные силы'};
ui.user = {role: 'admin', state_ids: []};
assert.equal(m.battleStateForUser(neutralReport), 2, 'администратор должен открыть бой через государство-защитника');
const adminPending = {
  ...report,
  status: 'pending',
  rounds: [],
  attacker_power_coefficient: 1.25,
  defender_power_coefficient: 0.8,
};
const adminPendingHtml = m.renderBattleReportMarkup(adminPending, 1);
for (const needle of ['data-battle-admin', 'data-battle-coefficients', 'data-battle-resolve',
  'Доп. коэффициент перевеса', 'Завершить расчёт сейчас', 'Сохранить коэффициенты',
  'name="attacker_power_coefficient"', 'name="defender_power_coefficient"',
  'min="0.1"', 'max="2"', 'value="1.25"', 'value="0.8"'])
  assert.ok(adminPendingHtml.includes(needle), `в административной карточке нет ${needle}`);
assert.ok(adminPendingHtml.indexOf('data-battle-admin') < adminPendingHtml.indexOf('battle-report-sides'),
  'блок управления расчётом должен быть в карточке до сторон');
const adminDefaultsHtml = m.renderBattleReportMarkup(
  {...adminPending, attacker_power_coefficient: undefined, defender_power_coefficient: undefined},
  1,
);
assert.equal((adminDefaultsHtml.match(/value="1"/g) || []).length, 2,
  'коэффициент по умолчанию в полях должен быть равен 1');
const adminResolvedHtml = m.renderBattleReportMarkup(report, 1);
assert.ok(!adminResolvedHtml.includes('data-battle-admin'), 'завершённый бой не должен показывать управление расчётом');
const adminNeedsHtml = m.renderBattleReportMarkup({...adminPending, status: 'needs_admin'}, 1);
assert.ok(adminNeedsHtml.includes('data-battle-coefficients'), 'коэффициенты доступны до определения сторон');
assert.ok(!adminNeedsHtml.includes('data-battle-resolve'), 'бой needs_admin нельзя завершить автоматическим расчётом');
const adminMapHtml = m.mapPopoverMarkup(adminPending, 1);
for (const needle of ['data-battle-admin', 'data-battle-coefficients', 'data-battle-resolve'])
  assert.ok(adminMapHtml.includes(needle), `в короткой карточке администратора нет ${needle}`);
ui.user = {role: 'player', state_ids: [2]};
assert.equal(m.battleStateForUser(neutralReport), 2, 'игрок-защитник должен открыть бой с нейтралами');
const playerHtml = m.renderBattleReportMarkup(adminPending, 2);
assert.ok(!playerHtml.includes('data-battle-admin'), 'игрок не должен видеть административное управление');
assert.ok(!playerHtml.includes('data-battle-resolve'), 'игрок не должен видеть кнопку досрочного расчёта');
console.log('PASS: server-shaped report renders escaped HTML, rounds, dice and actions');
