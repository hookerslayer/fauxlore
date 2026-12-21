# Граница единого источника расчётов

## Решение

SQL-функции являются единственным источником истины для всех расчётов, влияющих на игровое состояние:

- производство провинций — `fauxlore.province_slot_output`;
- прогноз и доступность ресурсов — `fauxlore.state_resource_forecast`;
- налоги — `fauxlore.state_tax_forecast`;
- торговый итог хода — `trade_state_resource_turns`;
- продовольствие — данные хода, без повторного расчёта;
- внутренняя торговля и торговые зоны — `state_trade_forecast`, `trade_zone_forecast` и `state_trade_forecast_summary`; projection trade/finance читает готовый SQL-прогноз и ничего не пересчитывает.

## Реестр единственных источников

Перед изменением или добавлением расчётного показателя найти его строку здесь. Если показатель отсутствует — добавить строку вместе с реализацией. Если потребитель считает значение сам, а не читает готовым из указанного источника, это нарушение правила.

| Показатель | Канонический источник | Потребители | Guard-тесты |
|---|---|---|---|
| Выпуск ресурсов провинцией | `fauxlore.province_slot_output` (для статусов ресурсов — `province_slot_output_base`) | `state_resource_forecast`, `state_trade_forecast`, `state_resource_balances`, функции хода | `tools/test_slot_output.sql`, `tools/test_single_source.sql` |
| Потребление ресурсов государством | `fauxlore.state_resource_consumption` | `state_resource_forecast`, `state_resource_balances`, `state_resource_modifier_rows` | `tools/test_resource_balance.sql`, `tools/test_resource_balance_modifiers.sql`, `tools/test_resource_modifier_import.sql` |
| Прогноз и доступность ресурсов | `fauxlore.state_resource_forecast`: плановые договорные потоки `contract_import`/`contract_export`; `available` — остаток для новых договоров; `settlement_surplus` — стартовый излишек исполнения договоров до вычета согласованных объёмов и доли | `trade_resource_surplus`, `trade_settlement_surplus` → `settle_trade_contracts_after_budget`, `state_trade_forecast` (читает готовые `contract_import`/`contract_export`), `trade_availability_api` (один расчёт прогноза на государство), проверки договоров и `trade_api` | `tools/test_single_source.sql`, `tools/test_runtime_contract.sql`, `tools/test_resource_balance.sql`, `tools/test_trade_availability_api.sql`, `tools/test_trade_settlement.sql` |
| Баланс и статус ресурса для модификаторов | `fauxlore.state_resource_balances` | `state_resource_modifier_rows` → `state_permanent_modifiers` → `state_permanent_modifier_total` | `tools/test_resource_balance.sql`, `tools/test_resource_balance_modifiers.sql` |
| Население государства и распределение единовременных потерь | население — `fauxlore.state_land_totals`; списание и распределение — `fauxlore.apply_state_population_loss`; `state_population_loss_api`, `state_army_loss_api`, `military_exhaustion_events` и `military_battle_participants` — только входы для неё | «Мастерская → Потери» → `public.state_population_loss_api` (без армии) или `public.state_army_loss_api('loss')` (с армией) → `admin-ui.js`; истощение и `resolve_military_encounters` также вызывают `apply_state_population_loss` по агрегату государства | `tools/test_population_losses.sql`, `tools/test_population_losses.mjs`, `tools/test_army_losses.sql`, `tools/test_army_losses_ui.mjs`, `tools/test_exhaustion.sql`, `tools/test_battles.sql`, `tools/test_battles_naval.sql` |
| Ручные потери конкретной армии | `public.state_army_loss_api('loss', target_state, formation_key, amount)`: проверка доступа и армии, распределение по «Пехоте» и «Кавалерии» методом наибольших остатков, запись `military_formation_loss_adjustments`; население меняет только `apply_state_population_loss` | `admin-ui.js` → `armyLossApi`; `army-exhaustion-ui.js` показывает строку `source='manual'` из `military_loss_history_api`; клиент не распределяет потери | `tools/test_army_losses.sql`, `tools/test_army_losses_ui.mjs` |
| Сборка постоянных модификаторов государства | `fauxlore.state_permanent_modifiers` (база — `state_permanent_modifiers_base`, ресурсные — `state_resource_modifier_rows`) | `state_permanent_modifier_total`, `state_indicators`, `military_api`; кэш `state_permanent_modifier_cache` хранит только результат | `tools/test_state_scope_and_modifier_cache.sql` |
| Строка таблицы «Внутренняя торговля» (баланс, доступность, доля, импорт/экспорт, цены, пошлина) | `fauxlore.state_trade_forecast`: импорт по договорам — плановый ввоз по действующим принятым договорам (`state_resource_forecast.contract_import`), импорт из зон — фактический ввоз прошлого расчётного хода; сводка — `fauxlore.state_trade_forecast_summary` | `trade_overview_api` → `trade-ui.js`; projection читает лёгкий `projection/trade-summary` (`state_trade_forecast_summary_api`) | `tools/test_trade_forecast.sql`, `tools/test_resource_balance_projection.mjs` |
| Прогноз торговых зон | `fauxlore.trade_zone_forecast` | `state_trade_forecast_summary` → `trade_forecast.zones` → вкладка зоны в `trade-ui.js` | `tools/test_trade_forecast.sql` |
| Динамическая цена торговли | `fauxlore.trade_step_price` (целевая — `trade_dynamic_price`), эластичность — `trade_resource_elasticity` | `state_trade_forecast`, `trade_zone_forecast`, функции хода | `tools/test_trade_price.sql`, `tools/test_resource_balance_projection.mjs` (запрет JS-расчёта цены) |
| Лимит торгового маршрута | `fauxlore.state_trade_route_limit` | `trade_api` (проверка и `preview-route`), `GET my/trade-agreements` → `trade-proposal-ui.js` и `trade-ui.js` (читает готовые `land_trade_limit`/`sea_trade_limit`); CHECK `trade_agreements.route_province_ids` (2–20) — только структурный предел массива для вставки, а не игровой лимит | `tools/test_trade_route_limit.sql`, `tools/test_trade_route_limit_ui.mjs`, `tools/test_resource_balance_projection.mjs` |
| Налоги | `fauxlore.state_tax_forecast` | `state_tax_forecast_api` отдаёт готовые `estates`/`buckets`/`total`; projection finance получает `tax_forecast` из `finance`-проекции, `economy-ui.js` читает `tradeProjection.tax_forecast` без второго запроса; JS-fallback запрещён | `tools/test_development_control.sql` (косвенно), `tools/test_single_source.sql`, `tools/test_resource_balance_projection.mjs` |
| Стоимость действия за престиж | `fauxlore.permanent_prestige_action_cost` | `estate_tax_rates_api` (`rate_change_cost`/`status_change_cost`), `group_status_api`, `succession_api` и другие API; `economy-config-ui.js` только читает готовые суммы | `tools/test_single_source.sql`, `tools/test_resource_balance_projection.mjs` |
| Лимит ОП и действующий престиж | `fauxlore.state_prestige_limit` — база 15 + 10 за каждую провинцию типа «Город»/«Столица» в составе государства (по владению, не по оккупации) + постоянные модификаторы `prestige_limit_flat`; `fauxlore.state_prestige` — минимум престижа и лимита; триггер `state_prestige_limit_guard` ограничивает любое изменение престижа, а триггеры смены владения/типа/модификатора урезают уже накопленный престиж при снижении лимита | `state_indicators` (`prestige`, `prestige_limit`), `state_finance_forecast_prepared` (`current_prestige`, `prestige_limit`, `next_prestige`), `estate_tax_rates_api` и `state_tax_rates_api` → `economy-ui.js` («Обзор», «Экономика»); модификатор доступен через общее определение `permanent_modifier_definitions` в вердиктах и конструкторе Мастерской; клиент только форматирует `текущий/лимит` | `tools/test_prestige_limit.sql`, `tools/test_prestige_limit_ui.mjs`, `tools/test_projection_sql.sql` |
| Финансовый прогноз (бюджеты сословий, казна, престиж, следующий остаток) | `fauxlore.state_finance_forecast` (самодостаточная обёртка; снимок передаёт уже полученные SQL-входы в `state_finance_forecast_prepared`) | projection finance → `economy-ui.js` | `tools/test_projection_sql.sql`, `tools/test_resource_balance_projection.mjs` |
| Прогноз политики: влияние, лояльность, стабильность и разбивка по сословиям/группам | `fauxlore.state_politics_projection` (опирается на `state_indicators` и `effective_estate_loyalties`) | projection politics → `state-modifiers-ui.js`, `state-ui.js` | `tools/test_projection_sql.sql`, `tools/test_resource_balance_projection.mjs` |
| Продовольствие | `trade_state_resource_turns` (отчёт `finish_trade_value_turn`) | `report_food_security_after_turn`, интерфейс | `tools/test_single_source.sql` |
| Показатели провинции на карте и в карточке (read-only preview) | `fauxlore.state_province_economy_preview(target_state)`; `state_tax_forecast`, `state_population_growth`, `state_recruitment` используют те же per-province SQL-помощники | projection `provinces`/`province` → `/api/projection/province`, `/api/projection/state`, карта, карточка; не влияет на ход и не используется для торговли | `tools/test_province_preview.sql`, `tools/test_resource_balance_projection.mjs` |
| Минимальная ставка колонизации и доступность повышения города | `fauxlore.colonization_api('modifiers')` → `gold_base`; `fauxlore.upgrade_province_city` | `map-actions-ui.js` и `viewer-input-ui.js` показывают серверную стоимость/ошибку и не считают порог на клиенте | `tools/test_resource_balance_projection.mjs` |
| Себестоимость, цена, лояльность и состав городских наёмников Горожан | `city_mercenary_composition_cost` → `city_mercenary_composition_price` / `city_mercenary_company_*`; лояльность — `city_mercenary_loyalty` и `city_mercenary_loyalty_multiplier`; состав — `city_mercenary_candidate_composition` | `city_mercenary_state_summary`, `city_mercenary_snapshot`, `military_city_mercenaries_api` → `military-ui.js`; `military_upkeep_summary` → `state_finance_forecast_prepared` | `tools/test_city_mercenaries.sql`, `tools/test_city_mercenaries_ui.mjs` |
| Бюджет городских наёмников Горожан | `city_mercenary_capacity_from_parts` (входы налогового, торгового и военного прогнозов); `city_mercenary_refresh_state_budget` сохраняет снимок по ходу | `state_finance_forecast_prepared`, `city_mercenary_generate_for_state`, `city_mercenary_snapshot` → `military-ui.js` | `tools/test_city_mercenaries.sql`, `tools/test_resource_balance_projection.mjs` |
| Расходы и доходы Горожан от городских наёмников | `city_mercenary_state_summary` (начисленные содержание и готовность), `military_upkeep_summary` (сводка), фактические платежи — `city_mercenary_ledger` | `state_finance_forecast_prepared` → финансовая проекция; `city_mercenary_snapshot` → `military-ui.js` | `tools/test_city_mercenaries.sql` |
| Боевые профили, взаимодействия и местность | `fauxlore.military_unit_combat_profiles`, `military_unit_matchups`, `military_battle_terrain_modifiers`; силу, кубик и потери считает только `fauxlore.military_battle_resolve_one` | `military_battles`, `military_battle_participants`, `military_battle_rounds` → `public.military_battle_report_api` → `army-battles-ui.js`; клиент показывает готовые значения и не пересчитывает формулу | `tools/test_battles.sql`, `tools/test_battles_naval.sql`, `tools/test_battles_ui_render.mjs` |
| Людские потери боя → население | `military_battle_participants.losses.people_lost`, агрегат по государству в `fauxlore.resolve_military_encounters` → `fauxlore.apply_state_population_loss(...,'Сражение',...)` | население провинций и `instant_modifier_events`; никакой второй формулы распределения | `tools/test_battles.sql`, `tools/test_battles_naval.sql` |
| Объединённая «История потерь» | `public.military_loss_history_api('history', …)`: чтение `military_exhaustion_events` и итоговых `military_battle_participants.losses` | `army-exhaustion-ui.js`: единый диалог для таблицы армий и карточки формирования; боевая строка открывает отчёт | `tools/test_battles.sql`, `tools/test_exhaustion_ui.mjs`, `tools/test_battles_ui.mjs` |
| Заморозка и контакт сражения | `fauxlore.military_formation_in_pending_battle`; триггеры `military_battle_contact_trigger`, `military_battle_guard_formations`, `military_battle_guard_units`, `military_battle_guard_order` | движение, состав, командир, перевозка, разделение/слияние и набег получают единый серверный запрет | `tools/test_battles.sql`, `tools/test_military_order_auto_approval.sql`, `tools/test_exhaustion.sql` |
| Значки сражений на карте и переход из уведомления | `public.military_battle_map_api()` (отдельный мировой слой карты) и `notifications.target_battle_id`: доступные для значка бои, стороны, статус, итог и `participant_formation_ids` выдаёт сервер; завершённый бой отдаётся только на один ход после расчёта, затем только история и отчёт | `viewer-military-ui.js` → `viewer-labels-ui.js`, `viewer-input-ui.js`, `army-battles-ui.js`, `account-ui.js`, `army-formations-ui.js`; `ui.js` после смены хода шлёт `map:refresh`, клиент заменяет набор значков ответом сервера, а не хранит старые; государственные вкладки мировой RPC не вызывают; клиент не выводит бой из координат и не считает победителя | `tools/test_battles.sql`, `tools/test_battles_ui.mjs` |
| Активные бои выбранного государства и заморозка формирования | `public.military_battle_state_api(target_state)`: SQL возвращает только `pending`/`needs_admin` этого государства и `formation_id` только его собственных участников; доступ проверяется по владению или роли администратора и не расширяется до всех государств | `military-ui.js` → таблица армий и карточка на карте; `military_battle_report_api('list', null, {state_id})` — исторический список того же государства (до 100 строк) | `tools/test_battles.sql` (admin получает бой государства, чужое государство — нет), `tools/test_battles_ui.mjs` |
| Нейтральные полевые формирования как сторона боя | `fauxlore.military_battle_sync_contacts` / `military_battle_contact_formations`: `state_id is null` у формирования означает нейтральную сторону (`attacker_state_id`/`defender_state_id = null` в бою, `participant.state_id=0`, подпись «Нейтральные силы»); государство и нейтралы враждебны по умолчанию, несколько государств с нейтралами → `needs_admin` | `military_battle_resolve_one`, отступление, уведомления, `military_battle_report_api` (нейтральные подписи и `winner_side`), `military_battle_map_api`; клиент показывает готовые подписи, не определяет сторону сам | `tools/test_neutral_battles.sql`, `tools/test_battles_ui_render.mjs` |

## Серверная проекция

Карточка провинции и карта показывают показатели, которые считает SQL-функция
`fauxlore.state_province_economy_preview(target_state)`; projection-воркер
(`vps/province_worker.mjs` → `supabase/functions/province-projection/index.js`) только
передаёт готовые строки. Это **read-only preview**:

- значения не записываются в БД;
- не участвуют в расчёте хода;
- не используются для начисления налогов, ресурсов или торговли;
- нужны только для отображения ориентировочных показателей при выборе провинции.

Браузер получает готовые строки из `/api/projection/province` и
`/api/projection/state` и сам ничего не пересчитывает.

JS-расчёты `calculateProvinceEconomy`, `calculateProvinceValue`, `calculateProvinceEstateTaxes`
и `estate-demography.js` удалены; preview использует SQL-помощники
`province_slot_output`, `province_tax_lines`, `province_population_growth_rows`,
`province_recruitment_rows` и `province_state_share`. Значения по-прежнему только для
отображения и не должны использоваться в игровой логике, торговле или проверках действий.

## Почему так

SQL-функция `state_province_economy_preview` отдаёт production, налоги, торговое влияние,
прирост, лимит рекрутов и ценность одним батчем по провинциям государства и переиспользует
канонические SQL-помощники; JS-формул в projection больше нет.

Любая механика, влияющая на состояние игры, обязана использовать SQL-функции. Preview
провинции тоже считается в SQL; JS-слой только передаёт готовые строки клиенту.
