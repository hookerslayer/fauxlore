# Архитектура Fauxlore

Последняя полная сверка с кодом и live-сервером: **2026-12-12** (релиз `retro-shell-20261212e`). Точечные обновления: **2026-12-22** — административные инструменты сражений (`military_battle_admin_api`, доп. коэффициенты перевеса сторон, досрочный расчёт), ручное назначение сторон и трёхсторонние бои; **2026-12-21** — автоматическое Истощение на суше и флоте, журнал `military_exhaustion_events`, отдельный учёт матросов, прогнозы провинций/маршрута через `military_exhaustion_api`; серверное ядро и клиентский UI автоматических сражений (профили, очередь контакта, заморозка, расчёт, отступление, гибель командиров, отчёт, значки карты, уведомления и единая история потерь); **2026-12-20** — кэш постоянных модификаторов, ограничение военного снимка провинциями государства и потери населения в модульной «Мастерской»; **2026-12-19** — единый SQL-источник торгового прогноза; **2026-12-18** — единый SQL-источник внутренней торговли, реестр источников, разбиение `ui.js` и `viewer.js` на модули, разбиение `viewer.css`.
Файлы и зависимости — в [PROJECT_MAP.md](PROJECT_MAP.md). Правила работы — в [AGENTS.md](AGENTS.md). Канонические источники показателей — в [docs/single_source_boundary.md](docs/single_source_boundary.md).

## 1. Принципы

1. **Сервер — единственный источник истины.** Игровое состояние меняют только серверные
   функции; клиент рисует, собирает ввод и отправляет запросы.
2. **Один расчёт — одно место.** Формула не дублируется в клиенте и сервере; если показатель
   нужен и карте, и ходу, его считает серверная функция, а клиент показывает готовое значение.
3. **Доступ проверяется на сервере.** Клиент не решает, что ему можно: RPC проверяют роль,
   принадлежность государства и ресурсы.
4. **Клиентский расчёт допустим только как отображение**, если он не влияет на состояние
   и не является основанием для команды (см. `docs/single_source_boundary.md`).

## 2. Общая схема

```
Браузер
  │  HTTPS
  ▼
Nginx (VPS 185.56.162.149, TLS)
  ├── /                → статика релиза /opt/fauxlore/releases/<тег>
  ├── /auth/           → 127.0.0.1:18181  auth_app      (FastAPI, OAuth + сессии)
  ├── /api/rpc/<name>  → 127.0.0.1:18186  bridge        (FastAPI, сессия → JWT)
  │                          └── 127.0.0.1:18185 PostgREST ──┐
  └── /api/projection/ → 127.0.0.1:18183  rpc_app       (FastAPI) ──┤
                                                                    ▼
                                              PostgreSQL 17, порт 5433,
                                              БД fauxlore_production_candidate
```

PostgreSQL, PostgREST и все Python-сервисы слушают только loopback. Наружу открыт только
nginx (443/80). DNS-зону обслуживает Cloudflare, но A-запись сейчас указывает прямо на
`185.56.162.149`, и ответы приходят от nginx без заголовков Cloudflare — трафик идёт напрямую.

## 3. Клиент

Статический ES-модульный сайт без сборщика: файлы релиза лежат как есть, связи заданы
`import` и версиями `?v=<тег>`.

- `vps/production-index.html` подключает `viewer.js`, который создаёт карту и вызывает
  `initUI`/`hydrateUI` из `ui.js`.
- В начале `body` `vps/production-index.html` размещён счётчик Яндекс Метрики № `115267559`:
  основной асинхронный скрипт `mc.yandex.ru/metrika/tag.js` с инициализацией
  (`ssr`, `webvisor`, `clickmap`, `ecommerce: "dataLayer"`, `accurateTrackBounce`, `trackLinks`)
  и резервный пиксель `mc.yandex.ru/watch/115267559` внутри `noscript`. Это клиентская
  аналитика браузера; серверный код и игровые данные она не изменяет.
- `viewer.js` — точка входа карты: подписки на события и запуск `init()`. Состояние карты
  лежит в `viewer-core.js` (`viewerState`), а отрисовка, подписи, оверлеи, ввод, военные данные
  и загрузка снимка разнесены по `viewer-*-ui.js`; мост `viewerActions.draw` регистрирует
  `viewer.js`, поэтому циклов импортов нет.
- `ui.js` — точка входа интерфейса: оболочка, меню, маршрутизация, ретро-каркас, модальные
  окна и инициализация. Публичный API для `viewer.js` реэкспортируется из `ui-core.js`.
- `ui-core.js` — общее состояние `ui`, DOM-хелперы, `showStatus`, `settings`, `api()` и
  проекции карты; доменные модули его только импортируют. Ядро само обновляет
  `ui.selectedProvince` и `ui.selectionActionRevision` по `map:selection-changed`: оно
  вычисляется раньше доменных модулей, поэтому их асинхронные обработчики (например,
  `renderSelectedRaid`) видят актуальную ревизию выбора.
- Учётная запись и уведомления вынесены в `account-ui.js`; разделы — в `economy-ui.js`,
  `economy-config-ui.js`, `trade-ui.js`, `trade-proposal-ui.js`, `diplomacy-ui.js`,
  `army-ui.js`, `army-formations-ui.js`, `army-exhaustion-ui.js`, `army-battles-ui.js`,
  `army-siege-ui.js`, `army-marker-ui.js`,
  `admin-ui.js`, `admin-modifiers-ui.js`, `admin-users-ui.js`, `admin-map-ui.js`,
  `state-ui.js`, `state-dynasty-ui.js`, `state-panels-ui.js`, `state-modifiers-ui.js`,
  `state-list-ui.js`, `state-province-names-ui.js`, `map-ui.js`, `map-actions-ui.js`.
  Они читают состояние через `ui`, а навигацию и оболочку вызывают через `uiActions`
  (мосты регистрирует `ui.js`), поэтому граф импортов остаётся ацикличным.
- `viewer.css` — точка входа стилей с тремя `@import`: `viewer-base.css`, `viewer-shell.css`
  и `viewer-sections.css`. Порядок импортов сохраняет исходный каскад.
- Данные интерфейс получает только через `supabase-api.js`.
- `supabase-api.js` выбирает транспорт по `window.FAUXLORE_CONFIG.backend`. В production
  сборка пишет `backend: 'vps-postgrest'`, поэтому все RPC идут в `vps-postgrest-client.js`
  → `POST /api/rpc/<name>`.
- Проекции (`province-projection`) идут через `db.functions.invoke`, который
  `vps-client.js` переводит в `POST /api/projection/...`.
- Вход — `supabaseLogin()`: открывает `/auth/google/start`, ждёт `postMessage` от
  `/auth/complete` и перечитывает пользователя через `/auth/session`.

Клиент не хранит игровые данные: после каждого действия он перечитывает снимки с сервера
и перерисовывает интерфейс.

## 4. Авторизация и сессии

1. `GET /auth/google/start` — одноразовое состояние + PKCE (`oauth_flow.py`), редирект в Google.
2. `GET /auth/google/callback` — проверка ID token (`google_identity.py`), привязка или
   создание аккаунта (`google_callback.py`), запись серверной сессии.
3. Сессия — случайный токен; в БД (`fauxlore_vps_preview.sessions`) хранится только его
   SHA-256, срок 30 дней с продлением. Браузер получает cookie
   `__Host-fauxlore_session` (Secure, HttpOnly, SameSite=Lax, Path=/).
4. `GET /auth/session` — проверка и продление; `POST /auth/logout` — отзыв.

Идентичность в БД определяется через `auth.uid()` (claim `sub` JWT) и функцию
`fauxlore.current_account()`; клиент не передаёт свой id.

## 5. Поток RPC (основной путь данных)

1. Клиент: `POST /api/rpc/<name>` с `Content-Type: application/json` и cookie сессии.
2. `postgrest_bridge.py`:
   - проверяет Origin и `Sec-Fetch-Site`;
   - проверяет имя по белому списку `ALLOWED_RPC`;
   - разрешает сессию → `auth_user_id`;
   - подписывает короткоживущий JWT (HS256, 30 с, `role=authenticated`, `sub=<uuid>`);
   - проксирует запрос в PostgREST `/rpc/<name>`.
3. PostgREST выполняет функцию схемы `public` от роли `authenticated`.
4. Функции `public.*_api` — тонкие обёртки `select fauxlore.*_api(...)`; вся логика,
   проверки и запись — в схеме `fauxlore` (SECURITY DEFINER, `search_path=''`).
5. Ответ возвращается как есть; ошибки БД (`22023` — неверные данные, `42501` — нет прав)
   PostgREST отдаёт соответствующим HTTP-кодом, клиент показывает текст пользователю.

Новый RPC требует правки в четырёх местах: SQL-функция, `ALLOWED_RPC`,
`enabled` в `vps-postgrest-client.js`, обёртка в `supabase-api.js`.

Часть маршрутов обслуживает один общий RPC: `public.fauxlore_api(path, method, body)`
разбирает `path` внутри SQL и вызывает нужную функцию `fauxlore.*`. Так подключены, например,
`changelog` и `admin/changelog` (`fauxlore.changelog_api`), `my/raids/preview|execute`
(`fauxlore.raid_api`) и `admin/traits*` (`fauxlore.admin_traits_api`). Для такого маршрута
новое имя в `ALLOWED_RPC` не нужно — достаточно добавить ветку в `fauxlore_api`.

## 6. Поток проекций (расчётный движок)

Проекции — это read-only показатели (экономика провинции, торговля, финансы, политика),
которые нельзя считать на клиенте.

1. Клиент: `POST /api/projection/province` или `/api/projection/state`.
2. `rpc_app.py` → `rpc_preview.py` проверяет сессию, Origin и формат тела, ставит
   роль `authenticated` и claim `sub`.
3. `province_projection.py` собирает снимок данных под правами пользователя
   (SQL-функции `projection_source_api`, `finance_inputs`, `fauxlore_api` для нужных путей).
4. Снимок передаётся по stdin в `vps/province_worker.mjs` — отдельный процесс Node без БД,
   сети и секретов. Он вызывает `supabase/functions/province-projection/index.js`
   (общий расчётный модуль) и возвращает готовые строки.
5. Сервис отдаёт JSON клиенту; одновременно работает не более одного воркера
   (`PROJECTION_SLOTS`), кэши привязаны к ревизии данных.

Важно: этот JS — **серверный** слой и в текущем виде только передаёт готовые SQL-ответы.
Клиент не содержит копий расчётных модулей.

Торговый прогноз, налоговый прогноз (включая готовые `buckets`/`total`), стоимость действий
за престиж, финансовый прогноз (`state_finance_forecast`), разбивка политики/стабильности
(`state_politics_projection`) и read-only preview провинций
(`state_province_economy_preview`) считаются в SQL. JS-функции `calculateProvinceEconomy`,
`calculateProvinceValue`, `calculateProvinceEstateTaxes`, `calculateStatePolitics`,
`buildFinanceProjection` и `estate-demography.js` удалены.

Лимит ОП считается только функцией `fauxlore.state_prestige_limit`: база 15 за
государство и по 10 за каждую принадлежащую ему провинцию типа «Город»/«Столица»
плюс постоянные модификаторы `prestige_limit_flat`. `fauxlore.state_prestige`
возвращает действующий престиж (минимум из накопленного и лимита). Триггер
`state_prestige_limit_guard` на `state_profiles` ограничивает любое изменение
престижа, а триггеры на назначения/глобальные модификаторы, владение и тип
провинции, а также принципы государства урезают престиж при снижении лимита.
`state_indicators` и `state_finance_forecast_prepared` отдают готовые
`prestige_limit`/`current_prestige`; `estate_tax_rates_api` и
`state_tax_rates_api` — готовые `prestige` и `prestige_limit`. `economy-ui.js`
только форматирует их как «текущий/лимит ОП» в «Обзоре» и «Экономике».

Торговый прогноз «Внутренняя торговля» (`state_trade_forecast`) показывает плановый ввоз и
вывоз по действующим принятым договорам; для зон импорт остаётся фактическим ввозом
прошлого расчётного хода. `state_resource_forecast` — единственный источник плановых
договорных потоков (`contract_import`, `contract_export`); `state_trade_forecast` читает их
готовыми и не повторяет запрос по `trade_agreements`. Та же функция отдаёт `available`
(остаток для новых договоров после согласованных объёмов и доли), `zone_export` и
`settlement_surplus` — стартовый излишек исполнения договоров до вычета их объёмов и доли.
`trade_resource_surplus` читает `available`, `trade_settlement_surplus` —
`settlement_surplus`; `settle_trade_contracts_after_budget` использует только второй.
Статусы и модификаторы по-прежнему считаются по фактическим потокам
`state_trade_flows` → `state_resource_balances`.

Городские наёмники Горожан считаются той же серверной границей. `city_mercenary_candidate_composition`
собирает состав по расе и религии провинции, `city_mercenary_composition_cost` и
`city_mercenary_composition_price` задают себестоимость и цену по эффективной лояльности,
`city_mercenary_capacity_from_parts` — потолок содержания по обычному доходу Горожан без
платежей нанимателей. `city_mercenary_state_summary` и `city_mercenary_ledger` дают начисленные
и фактические суммы; их читают `military_upkeep_summary` и `state_finance_forecast_prepared`.
Снимок для вкладки «Военное дело → Наёмники» возвращает `military_city_mercenaries_api`;
`military-ui.js` только форматирует готовые `hire_price`, `upkeep_price`, `can_hire`,
`blocked_reason` и показывает причину блокировки. Автоматическое формирование, оплата
готовности, списание содержания, расформирование и соблюдение лимита рекрутов выполняются
триггером `city_mercenary_finish_turn_before` на границе хода. Легаси-группы, создаваемые
администратором через `mercenary_groups`, остаются отдельным рынком со своими правилами.

Снимок `finance` переиспользует уже полученные SQL-ответы (`tax-forecast.buckets`,
`projection/trade-summary`, `finance_inputs.military.upkeep_breakdown` и
`indicators.permanent_modifiers`) через `state_finance_forecast_prepared`; канонический
`state_finance_forecast` остаётся самодостаточным. Для `trade`/`finance` полный
`projection_source_api` больше не строится — воркеру передаются только ревизии, торговый
прогноз приходит из лёгкого `projection/trade-summary` (`state_trade_forecast_summary_api`),
а `tax-forecast` запрашивается только для `finance`. Для state-view карта не строится
целиком: передаются только `data_revision`/`live_revision`; `indicators` не запрашиваются
для `provinces`/`trade`. Политика отдаёт `indicators` из того же
`state_politics_projection`, Python кладёт их в общий кэш индикаторов. Все Python-кэши
снимка (индикаторы, trade summary, tax-forecast, finance_inputs, finance forecast, preview
провинций, политика) ключуются по state+data/live revision и живут 600 секунд.
Снимок одной провинции больше не запрашивает неиспользуемые `local_events`/`auth/me`/`states`/
`indicators`: ему нужны только карта провинции и кэш preview её controller state.

## 7. База данных

- `fauxlore` — доменная схема: таблицы состояния, справочники, PL/pgSQL-функции
  (ход, налоги, торговля, армия, осады, колонизация, модификаторы, доступ).
- `public` — только обёртки `*_api` для PostgREST и несколько вспомогательных функций.
- `auth` — пользователи и идентичности Google (совместимо с моделью Supabase Auth).
- `fauxlore_vps_preview` — серверные сессии и служебные представления проекций.
- `extensions` — расширения PostgreSQL.

Изменения схемы оформляются миграциями в `supabase/migrations/` (история из 616 файлов),
а `supabase/schema.sql` держится как актуальный снимок. Миграции не являются действующими
правилами игры: правила — в `docs/fauxlore.md`, актуальное состояние — в живой БД.

Сборка постоянных модификаторов государства (`state_permanent_modifiers`) кэшируется
в `state_permanent_modifier_cache` по ревизии `data_revision:live_revision`; кэш не
является отдельным источником правил и инвалидируется триггерами на таблицы-источники.

`state_population_loss_api` обслуживает «Мастерскую → Потери» для администратора и судьи
назначенных государств. Население страны читается из `state_land_totals`, а списание
по провинциям считается в SQL по их населению с наибольшими остатками; клиент получает
готовый итог. RPC добавлен в `ALLOWED_RPC`, production-клиент, `supabase-api.js`,
модуль «Мастерской» `admin-ui.js` и тесты.

Вкладка «Мастерская → Потери» дополнительно умеет списывать людские потери с конкретной
действующей сухопутной армии государства через `public.state_army_loss_api('armies'|'loss', ...)`.
`armies` возвращает только армии выбранного государства (не мировой срез), `loss` проверяет
доступ, блокирует замороженную армию, распределяет целое число по её пехотинцам и кавалерии
методом наибольших остатков и затем вызывает тот же `apply_state_population_loss`, что и общие
потери населения. Журнал `military_formation_loss_adjustments` хранит разбивку по частям,
а `military_loss_history_api('history', ...)` включает ручную строку в единую историю.
Артиллерия, осадные машины, маркитанты и флот не изменяются.

Серверное ядро сражений находится только в SQL. Таблицы `military_unit_combat_profiles`,
`military_unit_matchups`, `military_battle_terrain_modifiers` задают боевые правила;
`military_battles` (расширенная прежняя пустая таблица, legacy-поля `participants`/`result`
оставлены неиспользуемыми), `military_battle_participants` и `military_battle_rounds`
хранят бой, итоговых участников и журнал раундов. Триггеры на `military_formations`,
`military_formation_units` и `military_orders` создают контакт, замораживают состав и
запрещают новые приказы; внутренние операции Истощения и расчёта боя выполняются под
transaction-local GUC-флагами. Контакт учитывает и нейтральные полевые формирования
(`state_id is null`): они враждебны государствам по умолчанию и одной стороной вступают
в бой с государством; `military_battle_participants.state_id=0` и подпись «Нейтральные силы».
Несколько государств вместе с нейтралами переводят бой в `needs_admin`. Нейтральные
гарнизоны, осады и коалиции в автоматический контур не входят. `resolve_military_encounters` вызывается из `turn_api`
после Истощения: сверяет контакты, рассчитывает `pending`-бои, затем агрегирует людские
потери по государству и вызывает `apply_state_population_loss(...,'Сражение',...)`.
Публичные `military_battle_report_api('report'|'list',...)`,
`military_loss_history_api('history',...)`, `military_battle_state_api(target_state)` и
`military_battle_map_api()` — read-only, добавлены в `ALLOWED_RPC` моста и клиентский allowlist
`vps-postgrest-client.js`. `military_battle_state_api` — государственный срез: возвращает
только активные бои выбранного государства и id только его формирований, включая доступ
администратора к выбранному государству. `military-ui.js` получает заморозку через
`military_battle_state_api(stateId)`. `military_battle_map_api` — отдельный мировой слой
карты; государственная вкладка его не вызывает. Завершённые бои он отдаёт только на время
текущего хода после расчёта: при следующей смене хода значки исчезают, а отчёт и список
остаются доступны по истории. После успешной смены хода `ui.js` рассылает
`state:resources-changed` и `map:refresh`, поэтому карта сразу перезапрашивает значки и не
оставляет на экране устаревший завершённый бой. `army-battles-ui.js` рисует вкладку «Сражения»,
список и полный отчёт; `viewer-military-ui.js` запрашивает `military_battle_map_api`,
`viewer-labels-ui.js` рисует значок боя и метку участника, `viewer-input-ui.js` открывает
короткую карточку. Уведомления с `target_battle_id` открывают бой, `army-exhaustion-ui.js`
читает объединённую историю. Клиент получает готовые силы, кубики, потери, исход и отступление;
серверных формул в UI нет. Подробная факторная разбивка постоянной силы пока не выводится —
это следующий шаг. Исходные правила и проектный UI описаны в `docs/battle_concept.md`,
фактические правила — в `docs/fauxlore.md`.

Административные инструменты сражений добавлены миграцией `20261222120000_military_battle_admin_controls.sql`
и `20261222120100_military_battle_admin_changelog.sql`. В `military_battles` есть
`attacker_power_coefficient`/`defender_power_coefficient numeric(6,3) not null default 1`
с CHECK 0,1–2; `military_battle_resolve_one` — единственное место, где коэффициент умножает
боевой вклад частей стороны (незаданное значение 1 не меняет расчёт). Менять коэффициенты
и запускать штатный расчёт досрочно может только администратор через
`public.military_battle_admin_api('set_coefficients'|'resolve', battle_key, payload)`, добавленный
в `ALLOWED_RPC` моста и `enabled` клиента (`militaryBattleAdminApi` в `supabase-api.js`).
`set_coefficients` работает только у `pending`/`needs_admin`; `resolve` — только у `pending`,
берёт блокировки в порядке `game_calendar` → advisory `fauxlore:military_battle`, вызывает
`military_battle_resolve_one`, затем списывает людские потери этого боя через
`apply_state_population_loss(...,'Сражение',...)` и ставит `population_loss_applied=true`,
поэтому `resolve_military_encounters` при закрытии хода бой не пересчитывает и население
повторно не списывает. `military_battle_report_api('report')` отдаёт коэффициенты готовыми;
`army-battles-ui.js` показывает блок «Управление расчётом» только администратору в активном
бое (короткая карточка на карте и полный отчёт), после действия перечитывает серверный отчёт,
клиентской формулы коэффициента нет.

Миграция `20261222130000_military_battle_multi_side.sql` (и публичная запись
`20261222130100_military_battle_multi_side_changelog.sql`) добавляет ручное назначение сторон
и трёхсторонние сражения. `military_battle_participants.side` принимает `attacker`/`defender`/`third`,
сторона участника — единственный источник состава лагеря (в одном лагере может быть несколько
государств и нейтралы; legacy-колонки `military_battles.attacker_state_id`/`defender_state_id`
больше не определяют стороны и только поддерживаются как представительные). Добавлены
`military_battles.third_power_coefficient`, `military_battles.winner_side`,
`military_battle_rounds.sides jsonb` (по каждой участвовавшей стороне: кубик, множитель, сила,
доля, мораль до/после, потери) и таблица `military_battle_retreats` (по строке на каждого
проигравшего). `military_battle_report_api('report')` для администратора отдаёт `admin_groups`
(все контингенты провинции с текущей стороной); `military_battle_report_api('list')`,
`military_battle_state_api` и `military_battle_map_api` определяют доступ и итог по участникам
и `winner_side`, а не по legacy-колонкам.

Новое действие того же `military_battle_admin_api('assign_sides', battle_key, {"assignments":[…]})`
только для администратора и активного боя: оно сверяет назначения с полным набором
`military_battle_contact_formations`, отклоняет пропуски/чужие группы/недопустимые стороны (22023),
требует непустых `attacker` и `defender`, пересобирает `military_battle_participants` по сторонам,
обновляет представительные state-id и переводит бой в `pending`. `military_battle_sync_contacts`
в ветке существующего боя теперь добавляет подкрепления по уже назначенной стороне группы
(`participants.state_id`, 0 — нейтралы); не назначенные группы переводят бой в `needs_admin`
по прежним правилам конфликта (нейтрал без нейтральной стороны, война с участником, нейтралы
рядом с чужим государством). Это сохраняет коалиционный или трёхсторонний бой `pending` после
назначения. `military_battle_resolve_one` обобщён на список сторон из участников: для двух
сторон сохранены прежние формулы и результаты, для трёх — каждая сторона воюет со всеми
остальными (эффективная сила считается против объединённых угроз остальных сторон, доля —
`eff / sum(eff)` всех действующих сторон, потери/мораль используют долю чужих сил `1 − share`,
выбывшие по морали или hold-частям стороны пропускаются, оставшиеся продолжают; после 12
раундов победитель по морали, затем силе, затем `defender` → `attacker` → `third`).
`military_battle_side_hostile_state`, `military_battle_land_retreat_side` и
`military_battle_naval_retreat_side` считают безопасный путь отхода для лагеря из нескольких
государств и нейтралов; старые функции отступления — обёртки над ними. `military_battle_roll_d6`,
`military_battle_add_participant`, `military_formation_in_pending_battle` и CHECK стороны
участника допускают `third`. UI рисует третью сторону и третью колонку раундов, в
`army-battles-ui.js` добавлены форма распределения сторон и поле коэффициента третьей стороны,
а `viewer-labels-ui.js` — цвет третьей стороны и её имя для подписи победителя.

## 8. Выпуск и выкладка

1. Правки в исходниках репозитория (корень — клиент, `vps/` — сервер, `supabase/` — БД).
2. Сборка релиза: `python tools/build_vps_release.py <тег>` → `.local/releases/<тег>`.
   Сборка подменяет `app-config.js` на production-конфиг.
3. Проверка: `node tools/validate_release.mjs .local/releases/<тег>` (импорты, версии,
   backend, каталог).
4. Упаковка и загрузка в `/opt/fauxlore/releases/<тег>`.
5. Переключение `root` в nginx только после `nginx -t`; предыдущий конфиг и релиз
   сохраняются для отката.
6. Версии `?v=<тег>` в `vps/production-index.html` и `viewer.js` — часть релиза:
   без их смены браузеры останутся на старых модулях.
7. Каждая правка фиксируется в `changes-updates.md`; миграции применяются к живой БД
   после бэкапа (см. `AGENTS.md`).

## 9. Известные расхождения документации и фактического состояния

Проверено 2026-12-06; удалённые документы перепроверены 2026-12-12.

1. Исторические документы, расходившиеся с live-состоянием (`README.md`, `ДЛЯ CODEX.md`,
   `CODEX_НА_ДРУГОМ_УСТРОЙСТВЕ.md`, `VPS_ПЛАН_ЗАПУСКА.md`,
   `docs/Fauxlore_Mechanics_2026-11-29.docx`, `docs/server-boundary.md`), удалены
   2026-12-06 по решению владельца. Действующими описаниями считаются `PROJECT_MAP.md`,
   `ARCHITECTURE.md`, `AGENTS.md`, `docs/fauxlore.md`, `docs/ui_new.md` и
   `docs/single_source_boundary.md`.
2. Клиентская проверка морского маршрута удалена: кнопка морской колонизации показывается
   по отображаемым данным (береговая цель и свободная флотилия), а выполнимость маршрута
   проверяет только `colonization_api` на сервере.
