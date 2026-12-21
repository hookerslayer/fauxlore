# Проверка выкладки и целостности расчётов

Короткий чек-лист для изменений экономики, ресурсов, производства и торговли. Цель — не выпускать слой, который считает по старой формуле.

## 1. До миграции

- Сделать свежий `pg_dump` базы `fauxlore_production_candidate`.
- Проверить, какие функции и таблицы затрагиваются: `pg_proc`, `pg_constraint`, `economy_parameters`, `province_type_rules`.
- Если меняется формула — найти **все** её реализации:
  - SQL-функции в `fauxlore`;
  - `supabase/functions/province-projection/economy.js`;
  - `ui.js`/`viewer.js`, если клиент что-то пересчитывает;
  - JSON-конфигурацию и исторические снимки.

## 2. Миграция

- Применять только через `psql --single-transaction -v ON_ERROR_STOP=1`.
- После миграции выполнить `tools/test_runtime_contract.sql`.
- Отдельно проверить `pg_get_functiondef` затронутых функций: итоговая live-функция может отличаться от текста миграции из-за динамических замен.
- Снять снимок критичных значений и определений функций в каталог бэкапа.

## 3. Слои выкладки

Обновлять одновременно:

1. SQL-функции и конфигурацию в PostgreSQL.
2. Projection-код в `/opt/fauxlore-projection` и перезапуск `fauxlore-rpc-production`.
3. Статический релиз через `tools/build_vps_release.py`.
4. `tools/validate_release.mjs`.
5. Переключение `root` в nginx только после `nginx -t`.
6. Проверка главной страницы, тега `viewer.js`, `/api/health` и одного эталонного государства.

## 4. Кеши

- После изменения формулы/данных проверить, что изменился `data_revision`/`live_revision`.
- `stateProjectionCache` очищается на `state:resources-changed` и `map:refreshed`.
- `state_resource_modifier_cache` инвалидируется по `data_revision:live_revision`.
- `state_permanent_modifier_cache` хранит собранные постоянные модификаторы по `data_revision:live_revision`; его инвалидируют триггеры на таблицы-источники (назначения, события, трейты, календарь и ресурсные модификаторы).
- `_SOURCE_CACHE`/`_INDICATOR_CACHE` projection-сервиса имеют TTL и revision-key; после выкладки projection-сервис перезапускается.
- Пользователю после релиза может потребоваться обновить страницу, если старый JS уже загружен.

## 5. Parity-проверки

- `tools/test_runtime_contract.sql` — live-контракт функций, коэффициентов и правил классов.
- `tools/test_slot_output.sql` — расчёт ячеек.
- `tools/test_resource_balance_modifiers.sql` — текущие ресурсные модификаторы.
- `tools/test_resource_modifier_import.sql` — ресурсные модификаторы учитывают фактический импорт/экспорт.
- `tools/test_trade_route_limit.sql` — лимит торгового маршрута учитывает модификаторы (включая Соль) для земли и моря, отдаётся в `GET my/trade-agreements`, проверяется в `trade_api`, а договор с маршрутом длиннее 10 провинций полностью создаётся и уведомляет получателя; `tools/test_trade_route_limit_ui.mjs` — выборщик маршрута берёт лимит с сервера, а не из константы 10; `tools/test_trade_availability_api.sql` — доступность ресурсов совпадает с `state_resource_forecast` и считается один раз на государство; `tools/test_trade_route_edit_ui.mjs` — отмена выбранной провинции, возврат к договору с сохранением маршрута и ошибка доступности без `max=0`.
- `tools/test_development_control.sql` — потолок контроля от перегруза, защита центров и влияние на налоги/рекрутов.
- `tools/test_cost_balance.sql` — базовый лимит развития, стоимость юнитов, содержание фортов и колоний.
- `tools/test_province_preview.sql` — SQL-preview провинции совпадает с `province_slot_output`, `state_tax_forecast`, `state_population_growth`, `state_recruitment`.
- `tools/test_projection_sql.sql` — полнота и инварианты `state_finance_forecast` и `state_politics_projection`.
- `tools/test_city_mercenaries.sql` — бюджет, составы, цены, лимит рекрутов, доступ по владению, наём, оплата и расформирование городских наёмников Горожан; `tools/test_city_mercenaries_ui.mjs` — контракт RPC, интерфейса и отсутствие клиентской формулы цены.
- `tools/test_trade_resource_balance_ui.mjs` — импорт и экспорт в балансе торговой таблицы.
- `tools/test_trade_forecast.sql` — единый SQL-прогноз внутренней торговли и зон: полнота, формула баланса, `keep_percent`, сводка; `tools/test_resource_balance_projection.mjs` — guard, что в JS-проекции нет отдельного расчёта торговли и динамических цен.
- `tools/test_trade_settlement.sql` — `state_trade_forecast.contract_import` показывает ожидаемые поставки по действующим договорам, а исполнение договора берёт излишек до вычета его собственного объёма и доли (два договора по 40% излишка исполняются полностью); `tools/test_single_source.sql` — guard, что исполнение использует `trade_settlement_surplus`, а не `trade_resource_surplus`.
- `tools/test_military_order_auto_approval.sql` — автоподтверждение приказов сухопутной армии и все блокирующие условия.
- `tools/test_military_order_auto_ui.mjs` — сообщения интерфейса об автоподтверждении и ручном порядке для флотилий.
- `tools/test_state_scope_and_modifier_cache.sql` — военный снимок не возвращает администратору все сухопутные провинции; кэш постоянных модификаторов обновляется после смены ревизии.
- `tools/test_population_losses.sql` — доступ администратора и судьи к потерям, точное пропорциональное распределение по провинциям, история и запрет списать больше населения; `tools/test_population_losses.mjs` — вкладка «Потери» в модульной «Мастерской» и отсутствие клиентского расчёта.
- `tools/test_battles.sql` — серверное ядро сражений: боевые профили, артиллерия, местность, кубик и его множители, контакт по триггеру, заморозка формирования и состава, равный бой 300/300, потери 117/117, списание населения через `apply_state_population_loss`, отступление, read-only отчёт/список/история, направление отступления, `military_battle_map_api`, `target_battle_id` уведомлений, командир +20% и гарантированная гибель командира, контр-юнит «копейщики против кавалерии».
- `tools/test_battles_naval.sql` — морской бой: 40 коггов против 10, корпуса и экипаж, потери `people_lost`/`hulls_lost`, списание населения, уничтожение/отступление проигравшего флота.
- `tools/test_battles_ui.mjs` — клиентский контракт: RPC разрешены в мосте и клиентском allowlist, карта рисует значок и открывает карточку, вкладка «Сражения» содержит список и отчёт, уведомления и объединённая история ведут в бой, заморозка видна в карточке и таблице армий. Guard проверяет, что государственная вкладка вызывает `military_battle_state_api(stateId)` и не обращается к мировому `military_battle_map_api`. `tools/test_battles_ui_render.mjs` — синтетический серверный отчёт рендерится с экранированием, кубиками, aria-label и действиями без клиентского расчёта.
- При изменении торговли дополнительно проверять:
  - `state_resource_forecast.available` против `trade_resource_surplus`;
  - вычитание принятых договоров для доступности новых соглашений;
  - стартовый излишек исполнения `settlement_surplus` / `trade_settlement_surplus` без вычитания объёмов самих договоров и доли;
  - доступность до автоэкспорта в зону.

## 6. Граф кода

- После крупных изменений переиндексировать проект `fauxlore`.
- Использовать `search_graph`, `trace_path`, `detect_changes` для поиска вызовов.
- Граф не заменяет SQL-интроспекцию, live-БД и parity-тесты: он не видит JSON-конфигурацию, динамический SQL и фактическую deployed-версию.

## 7. Откат

- Хранить предыдущий релиз и конфиг nginx.
- Для БД хранить дамп перед миграцией.
- При ошибке сначала вернуть nginx на предыдущий релиз, затем откатить БД и projection.
