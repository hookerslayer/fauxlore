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
| Прогноз и доступность ресурсов | `fauxlore.state_resource_forecast` | `trade_resource_surplus`, `state_trade_forecast`, проверки договоров и `trade_api` | `tools/test_single_source.sql`, `tools/test_runtime_contract.sql`, `tools/test_resource_balance.sql` |
| Баланс и статус ресурса для модификаторов | `fauxlore.state_resource_balances` | `state_resource_modifier_rows` → `state_permanent_modifiers` → `state_permanent_modifier_total` | `tools/test_resource_balance.sql`, `tools/test_resource_balance_modifiers.sql` |
| Население государства и распределение единовременных потерь | население — `fauxlore.state_land_totals`; списание и распределение — `fauxlore.state_population_loss_api` | «Мастерская → Потери» → `public.state_population_loss_api` → `ui.js` | `tools/test_population_losses.sql`, `tools/test_population_losses.mjs` |
| Сборка постоянных модификаторов государства | `fauxlore.state_permanent_modifiers` (база — `state_permanent_modifiers_base`, ресурсные — `state_resource_modifier_rows`) | `state_permanent_modifier_total`, `state_indicators`, `military_api`; кэш `state_permanent_modifier_cache` хранит только результат | `tools/test_state_scope_and_modifier_cache.sql` |
| Строка таблицы «Внутренняя торговля» (баланс, доступность, доля, импорт/экспорт, цены, пошлина) | `fauxlore.state_trade_forecast`; сводка для финансов — `fauxlore.state_trade_forecast_summary` | `trade_overview_api` → ключ `trade_forecast` → projection → `ui.js` | `tools/test_trade_forecast.sql`, `tools/test_resource_balance_projection.mjs` |
| Прогноз торговых зон | `fauxlore.trade_zone_forecast` | `state_trade_forecast_summary` → `trade_forecast.zones` → вкладка зоны в `ui.js` | `tools/test_trade_forecast.sql` |
| Динамическая цена торговли | `fauxlore.trade_step_price` (целевая — `trade_dynamic_price`), эластичность — `trade_resource_elasticity` | `state_trade_forecast`, `trade_zone_forecast`, функции хода | отдельного guard-теста пока нет — известный пробел |
| Лимит торгового маршрута | `fauxlore.state_trade_route_limit` | `trade_api` (проверка и `preview-route`), `GET my/trade-agreements` → `ui.js` | `tools/test_trade_route_limit.sql`, `tools/test_trade_route_limit_ui.mjs` |
| Налоги | `fauxlore.state_tax_forecast` | финансовый прогноз, `ui.js` | `tools/test_development_control.sql` (косвенно) |
| Продовольствие | `trade_state_resource_turns` (отчёт `finish_trade_value_turn`) | `report_food_security_after_turn`, интерфейс | `tools/test_single_source.sql` |
| Показатели провинции на карте и в карточке | `calculateProvinceEconomy` в projection — **только read-only preview** | `/api/projection/province`, карта, карточка; не влияет на ход и не используется для торговли | `tools/test_province_projection.mjs` |

## Исключение: серверная проекция

Карточка провинции и карта показывают показатели, которые считает
`calculateProvinceEconomy` в серверном projection-воркере
(`vps/province_worker.mjs` → `supabase/functions/province-projection/`). Это
**read-only preview**:

- значения не записываются в БД;
- не участвуют в расчёте хода;
- не используются для начисления налогов, ресурсов или торговли;
- нужны только для отображения ориентировочных показателей при выборе провинции.

Браузер получает готовые строки из `/api/projection/province` и
`/api/projection/state` и сам ничего не пересчитывает.

## Почему так

Полный SQL-контракт `province_economy` должен одновременно отдавать производство, налоги, торговое влияние, прирост и лимит рекрутов, ценность. Для карты его пришлось бы вызывать на каждую провинцию, что дороже и рискованнее, чем оставить один preview-расчёт.

Любая механика, влияющая на состояние игры, обязана использовать SQL-функции. Если preview-значение когда-либо понадобится для расчёта, оно должно быть заменено вызовом SQL, а не продублировано в JS.
