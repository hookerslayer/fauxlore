# Карта проекта Fauxlore

Назначение: быстро найти нужный файл и его зависимости, не читая проект целиком.
Последняя полная сверка с кодом и live-сервером: **2026-12-12** (релиз `retro-shell-20261212e`). Точечные обновления: **2026-12-22** — счётчик Яндекс Метрики на входе приложения; **2026-12-20** — кэш постоянных модификаторов, ограничение военного снимка провинциями государства и вкладка «Потери» в модульной «Мастерской»; **2026-12-18** — единый источник внутренней торговли и торговых зон, реестр источников, разбиение `ui.js` и `viewer.js` на модули, разбиение `viewer.css`; ни один клиентский файл кода не превышает 1000 строк. **2026-12-19** — плановый импорт по торговым договорам и отдельный стартовый излишек исполнения договоров (`trade_settlement_surplus`).

Правила работы с этим файлом — в [AGENTS.md](AGENTS.md). Если карта расходится с кодом,
актуален код; расхождение нужно исправить здесь и сообщить о нём.
Канонические источники ключевых показателей, их потребители и guard-тесты — в
[docs/single_source_boundary.md](docs/single_source_boundary.md).

## Как читать

- **Прод** — файл входит в live-сборку или обслуживает `sixiemeterre.ru`.
- **Тест / preview** — не входит в live-поставку, нужен для проверок и локальной разработки.
- **История** — файл хранит прошлые состояния и не является действующим описанием.

## 1. Точка входа и статика клиента

| Файл | Роль | Зависит от |
|---|---|---|
| `vps/production-index.html` | Настоящая входная страница приложения. При сборке копируется в `index.html` релиза. Подключает `app-config.js?v=3`, `viewer.css?v=<тег>`, `viewer.js?v=<тег>`. В начале `body` содержит счётчик Яндекс Метрики № `115267559` (основной скрипт и резервный пиксель для браузеров без JavaScript). **Прод** | asset-файлы, версии модулей; `mc.yandex.ru` |
| `index.html` (корень) | Редирект GitHub Pages на `https://sixiemeterre.ru/`. Не приложение. **История** | — |
| `viewer.css`, `viewer-base.css`, `viewer-shell.css`, `viewer-sections.css` | Стили всей карты и панелей. `viewer.css` — только точка входа с тремя `@import`; правила лежат в `viewer-base.css` (база, меню, таблицы), `viewer-shell.css` (каркас, шапка, Стена) и `viewer-sections.css` (адаптивность, экономика и разделы). **Прод** | — |
| `retro.css` | Единственная тема интерфейса (Gruvbox): плотная сетка, рубленые рамки. Класс `body.retro-ui` стоит в разметке страницы постоянно | — |
| `retro-shell.css` | Каркас интерфейса: боковое меню разделов и рабочая область под общей шапкой; в разделах каркаса шапка поднята над ним (`z-index:35` против `30`), поэтому её поповеры уведомлений, профиля и календаря видны поверх. Для всех пользователей | — |
| `404.html` | Статическая страница 404 для GitHub Pages. В релиз VPS не входит. **История** | — |
| `app-config.js` (корень) | Конфиг разработки: `backend: 'supabase'`, публичный ключ Supabase. При сборке релиза **перезаписывается** на `backend: 'vps-postgrest'`. **Прод через сборку** | — |
| `assets/` | `fonts/`, `icons/`, `markers/`, `vendor/`, `favicon.svg`. **Прод** | — |
| `map-data/province-adjacency.json` | Граф соседства провинций, грузится клиентом при загрузке карты. **Прод** | — |
| `map-data/tiles/*.png` | Нарезанные тайлы карты (провинции + реки в альфа-канале). **Прод** | `tools/build_map_tiles.py` |
| `fauxlore.png` | Исходный растр ID провинций. **Источник данных**, в рантайме не грузится | `tools/build_province_mask.py` |
| `relief.png`, `rivers.png` | Исходные растры рельефа и рек для сборки тайлов. **Источник данных** | `tools/build_map_tiles.py`, `tools/vectorize_rivers.py` |
| `docs/fauxlore.md` | Действующие правила игры. Публикуется в релизе и читается экраном «Правила». **Прод** | `rules.js` |

## 2. Клиентские модули (корень, ES-модули)

### Карта

**`viewer.js`** — точка входа карты: подписки на события, регистрация моста `viewerActions.draw`
и запуск `init()`. Экспорта нет. Зависит от модулей карты, `ui.js`, `supabase-api.js`,
`local-events.js`, `projection-sync.js`, `map-tools.js`.

Модули карты:

- `viewer-core.js` — `viewerState` (общее изменяемое состояние), `viewerActions`, DOM/GL-хелперы,
  контекстные кэши и `schedule` (колбэк кадра приходит через `viewerActions.draw`).
- `viewer-gl-ui.js` — WebGL: шейдеры, слои, тайлы, туман войны, обновление цветов.
- `viewer-labels-ui.js` — подписи, тематические компоненты, боевой значок и метка замороженного участника.
- `viewer-overlays-ui.js` — локальные события, торговые пути, маршрут армии, измерения.
- `viewer-draw-ui.js` — оркестратор кадра `draw()`.
- `viewer-military-ui.js` — военные данные карты: значки, выбор боёв и формирований, прогноз движения.
- `viewer-input-ui.js` — клики, масштаб, выделение, редакторы провинции и маркеров, жесты.
- `viewer-data-ui.js` — сборка/установка снимка карты и фоновая синхронизация.

**`map-tools.js`** — геометрия и форматирование карты: `distance`, `polygonArea`,
`segmentsIntersect`, `simplePolygon`, `niceLength`. Зависимостей нет.

### Интерфейс

**`ui.js`** — точка входа интерфейса: оболочка, меню и маршрутизация, ретро-каркас,
модальные окна, окно «История изменений» (`openChangelog` → маршрут `changelog`),
инициализация/гидратация, подписки на события карты и мост `uiActions`. Реэкспортирует
публичный API для `viewer.js`.
Экспорт: `initUI`, `hydrateUI`, `api`, `loadInitialMap`, `settings`, `LAYERS`,
`TERRAIN_FIELD_CONFIG`, `TERRAIN_FIELD_LAYERS`, `terrainFieldLabel`,
`consistentProvinceProjectionApi`, `isAdmin`, `isAdminEditing`, `isAdminPainting`,
`canRenameProvince`, `canRenameMarker`, `getCategories`.
Зависит от: `ui-core.js`, `account-ui.js`, `state-list-ui.js`, `map-ui.js`, `economy-ui.js`,
`admin-ui.js`, `wall.js`, `rules.js`; `map-actions-ui.js` и `army-marker-ui.js` подключаются
ради регистрации их обработчиков событий.

Общий слой и разбиение интерфейса по разделам:

| Файл | Назначение |
|---|---|
| `ui-core.js` | Общее состояние `ui`, DOM-хелперы (`$`, `escape`, `emit`, `group`, `checks`), `showStatus`, `settings`, обёртка `api`, проекции и общие константы. По `map:selection-changed` обновляет `ui.selectedProvince` и `ui.selectionActionRevision` раньше доменных обработчиков. Не импортирует доменные модули. |
| `account-ui.js` | Учётная запись: вход, профиль, анкета государства, уведомления и ресурсы шапки. |
| `economy-ui.js` | «Экономика»: меню раздела, обзор и финансы государства, вкладка экономики. |
| `economy-config-ui.js` | Константы экономики и ополчения, налоговая разметка и конструктор коэффициентов. |
| `trade-ui.js` | «Торговля»: торговый обзор и договоры. |
| `trade-proposal-ui.js` | Форма торгового предложения, доступность ресурсов, выбор товаров и редактируемый маршрут на карте: отмена провинции повторным кликом, возврат к договору с сохранением формы и выбранного маршрута. |
| `diplomacy-ui.js` | «Дипломатия»: династические предложения, договоры, эмблемы государств. |
| `army-ui.js` | Содержание армии, гарнизоны и крепости, набеги, общие хелперы военных карточек и маркеров. |
| `army-formations-ui.js` | Формирования на карте: выбор, сведения и построение маршрута движения; у замороженного участника показывает причину и ссылку «Открыть бой». |
| `army-exhaustion-ui.js` | Единый диалог «История потерь» для таблицы армий и карточки формирования: истощение и сражения, переход к отчёту боя. |
| `army-battles-ui.js` | Сражения: значок на карте → короткая карточка, вкладка `Военное дело → Сражения`, список с фильтрами, полный отчёт с раундами и кубиками, третья сторона и общий лагерь в карточке/раундах, адрес `battle=…`, переходы из уведомлений, административный блок «Управление расчётом» (распределение сторон, коэффициенты перевеса всех сторон и кнопка «Завершить расчёт сейчас») в короткой карточке и полном отчёте. Только отображение серверных данных и отправка административных действий без расчётов на клиенте. |
| `army-siege-ui.js` | Панель осады и запуск новой осады из карточки маркера. |
| `army-marker-ui.js` | Карточка маркера: сведения, переименование и предпросмотр перемещения. |
| `admin-ui.js` | «Мастерская»: оболочка вкладок, трейты, осады, наёмники, экономические редакторы, вкладка «Потери» (`renderAdminPopulationLosses`) и очередь приказов. |
| `admin-map-ui.js` | Админский редактор карты: маркеры, массовые правила и цвета параметров. |
| `admin-modifiers-ui.js` | Редакторы глобальных, колонизационных и предметных модификаторов. |
| `admin-users-ui.js` | Игроки, судьи, назначения, анкеты и настройки регистрации. |
| `state-ui.js` | Оркестратор `renderStateDetails`: обзор, провинции, производство и вкладки-заглушки; делегирует остальное профильным модулям. |
| `state-dynasty-ui.js` | Вкладка «Власть и династия»: правитель, семья, браки и наследование. |
| `state-panels-ui.js` | Лимиты хода, журнал, колонии, эмблема государства и рейтинг. |
| `state-modifiers-ui.js` | Вкладка «Модификаторы» государства. |
| `state-list-ui.js` | Список государств, меню разделов и `renderStatesContent`; открывает `renderStateDetails`. |
| `state-province-names-ui.js` | Переименование провинций прямо в таблице государства. |
| `map-ui.js` | Карта и док-панели: слои, легенда, раскладка, настройки, ящик редактора карты. |
| `map-actions-ui.js` | Действия карточки провинции: колонизация, завоевание и строительство порта. |

Доменные модули обмениваются состоянием через `ui` из `ui-core.js`, а вызовы навигации
и оболочки из `ui.js` — через `uiActions` (заполняется в конце `ui.js`). Граф импортов
интерфейса ацикличен; проверка структуры и длины строк — `tools/test_ui_modules.mjs`.
Что обработчики выбора провинции получают уже обновлённые `ui.selectedProvince` и
`ui.selectionActionRevision` (от этого зависит кнопка «Разграбить»), проверяет
`tools/test_raid_selection_order.mjs`.

**`table-tools.js`** — сортировка и фильтрация таблиц: `makeSortable`, `filterRows`.

**`view-state.js`** — тихое обновление экрана государства без мигания: `refreshStateView`.

**`projection-sync.js`** — согласование версий карты и расчётов: `loadConsistentProjection`,
`isOlderMapRevision`, `scheduleAutomaticRetry`.

**`state-principles.js`** — принципы устройства государства: `PRINCIPLES`,
`principleConflict`, `governmentName`. Используется анкетой; окончательную форму
подтверждает серверный `government_form_preview_api`.

**`modifier-catalog.js`** — клиентский справочник ключей и подписей модификаторов:
`requestedModifiers`, `modifierTypes`, `resourceModifiers`, `isResourceModifier`,
`resourceModifierPayload`, `instantModifiers`, `isInstantModifier`.
Только представление; расчёт эффектов — в SQL.

**`rules.js`** — экран «Правила»: загружает `docs/fauxlore.md` и рисует оглавление.

### Данные и транспорт

**`supabase-api.js`** — единый слой доступа к данным. По `window.FAUXLORE_CONFIG.backend`
выбирает транспорт (`vps-postgrest` → `vps-postgrest-client.js`, `vps` → `vps-client.js`,
`vps-preview` → `vps-preview-client.js`, иначе Supabase JS) и содержит обёртки RPC:
`supabaseApi` (карта/профиль), `militaryApi`, `militaryMapApi`, `militaryOrderApi`,
`militarySplitApi`, `militaryTransportApi`, `militiaApi`, `garrisonApi`, `colonizationApi`,
`conquestApi`, `turnLimitsApi`, `turnReportApi`, `diplomacyMatrixApi`, `wallApi`,
`wallVerdictManyApi`, `localEventsApi`, `neutralForcesApi`, `adminRollbackApi`,
`playerContactsApi`, `stateJournalApi`, `governmentFormPreviewApi`, `cityMercenariesApi`,
`adminModifiersApi`, `adminGlobalModifiersApi`, `adminColonizationModifiersApi`,
`adminResourcesApi`, `populationLossApi`, `adminMercenariesApi`, `instantModifierApi`, `judgeAssignmentsApi`,
`judgeStateStatisticsApi`, `stateDevelopmentGrowthApi`, `stateRankingsApi`,
`provinceProjectionApi`, `stateProvinceProjectionApi`, `upgradeProvinceCityApi`,
`supabaseLogin`, `hasAuthenticatedSession`, `loadSupabaseInitialMap`.

**`vps-postgrest-client.js`** — production-транспорт: каждый включённый RPC уходит
`POST /api/rpc/<name>`, остальное делегируется `vps-client.js`. Список `enabled`
определяет доступные имена. Зависит от: `vps-client.js`.

**`vps-client.js`** — базовый VPS-клиент: `/auth/session`, `/auth/logout`, `/api/me`,
`/api/my/states`, `/api/admin/states`, `/api/preferences`, `/api/notifications`,
`/api/states/<id>/...`, `/api/wall/*`, `/api/projection/*`, `/api/public/*`.
Также `completeVpsLogin`. **Прод** (как база для postgrest-клиента).

**`vps-preview-client.js`** — клиент изолированного гостевого preview. **Тест / preview**.

### Функциональные панели

| Файл | Что делает | Зависит от |
|---|---|---|
| `military-ui.js` | Панели армии, флотов, найма, приказов, админской очереди; вкладка городских наёмников Горожан (снимок, наём, расторжение, назначение полководца); `casusBelli` | `supabase-api.js` (`militaryApi`, `cityMercenariesApi`), `table-tools.js`, `garrison-ui.js` |
| `garrison-ui.js` | Панель гарнизонов и крепостей, `renderGarrisonPanel` | `supabase-api.js` |
| `neutral-forces-ui.js` | Админская панель нейтральных сил | `supabase-api.js` |
| `admin-rollback-ui.js` | Админский откат построек | `supabase-api.js` |
| `local-events.js` | Локальные события: показ на карте и админский редактор | `supabase-api.js` |
| `wall.js` | «Стена» как форум: темы государств и администраторов, свёрнутые посты с названием, вердикты | `modifier-catalog.js`, `wall-editor.js`, `supabase-api.js` |
| `wall-editor.js` | Редактор форматированного текста стены: `readWallDocument`, `renderWallDocument`, `setupWallEditor`, `wallPlainText` | — |

## 3. Сервер VPS (`vps/`)

### Действующие сервисы

| Файл | Роль | Зависит от |
|---|---|---|
| `auth_app.py` | Фабрика сервиса входа (uvicorn, `127.0.0.1:18181`, пользователь `fauxlore_auth`) | `auth_router.py`, `oauth_flow.py` |
| `rpc_app.py` | Фабрика API сессионных чтений и проекций (`127.0.0.1:18183`) | `rpc_preview.py` |
| `postgrest_bridge_app.py` | Фабрика моста «сессия → JWT» (`127.0.0.1:18186`) | `postgrest_bridge.py` |
| `postgrest_production.conf` | Конфиг PostgREST (`127.0.0.1:18185`, схема `public`, БД `fauxlore_production_candidate`, порт 5433) | — |

### Библиотеки сервисов

| Файл | Роль | Зависит от |
|---|---|---|
| `auth_router.py` | OAuth-маршруты: `/auth/google/start`, `/auth/google/callback`, `/auth/complete`, `/auth/session`, `/auth/logout`; имя cookie `__Host-fauxlore_session` | `google_callback.py`, `google_identity.py`, `oauth_flow.py`, `session_store.py` |
| `oauth_flow.py` | Одноразовые состояния OAuth и PKCE в памяти процесса | — |
| `google_identity.py` | Проверка Google ID token и поиск привязанного пользователя | `google.auth` |
| `google_callback.py` | Серверное завершение Google callback и привязка аккаунта | `google_identity.py`, `oauth_flow.py` |
| `session_store.py` | Сессии в таблице `fauxlore_vps_preview.sessions`: `create`, `resolve`, `touch`, `revoke` | PostgreSQL |
| `postgrest_bridge.py` | Разрешает cookie-сессию, подписывает короткоживущий JWT (HS256, 30 с) и проксирует `/api/rpc/<name>` в PostgREST; белый список `ALLOWED_RPC` | `auth_router.py`, `rpc_preview.py`, `session_store.py` |
| `rpc_preview.py` | Маршруты `/api/me`, `/api/my/states`, `/api/preferences`, `/api/notifications`, `/api/states/<id>/*`, `/api/wall/*`, `/api/projection/*`; проверка Origin, привязка к сессии, роль `authenticated` | `auth_router.py`, `province_projection.py`, `session_store.py` |
| `province_projection.py` | Готовит снимок под правами пользователя и запускает Node-воркер; кэши по ревизии | `vps/province_worker.mjs` |
| `province_worker.mjs` | Один процесс на запрос: читает снимок со stdin, считает показатели, не имеет доступа к БД и сети | `supabase/functions/province-projection/index.js` |

### Развёртывание и конфиги

`fauxlore-*.service` — unit-файлы systemd. Действующие в проде:
`fauxlore-auth-production`, `fauxlore-rpc-production`, `fauxlore-postgrest-production`,
`fauxlore-postgrest-bridge-production`. Остальные (`*-test`, `*-rollback-*`, `guest`,
`player`, `preview`, `auth-local`) — изолированные стенды, в проде не запущены.

`nginx-production-candidate.conf` — опубликованная схема nginx: `/auth/` → 18181,
`/api/rpc/` → 18186, `/api/projection/` → 18183, остальное — статика релиза.

`postgrest_preview.conf`, `postgrest_rollback.conf` — конфиги тестовых PostgREST;
`nginx-*.conf` (кроме production) — стенды; `*.sql` — грантовые и проверочные скрипты стендов.

### Тесты стендов (не в проде)

`test_*.py` — pytest/unittest для OAuth, моста, сессий, RPC и PostgREST;
`test_*.sql` — проверки прав и записей на копиях базы.

### Стенды и утилиты

| Файл | Роль |
|---|---|
| `preview.py` | Гостевой read-only preview на `127.0.0.1:18080` (не в проде) |
| `postgrest_guest_preview.py`, `postgrest_player_preview.py` | Локальные preview-стенды через PostgREST |
| `postgrest_rollback_bridge_app.py` | Мост к PostgREST с обязательным откатом записи |
| `auth_local_app.py` | OAuth-тест через SSH-туннель |
| `player_preview_session.py` | Выдача/отзыв короткой тестовой сессии |
| `requirements-identity.txt` | Зависимости для проверки Google ID token |

### Документы VPS

`OPERATIONS_BACKUP.md` — операции с бэкапами (актуально). `README.md` — обзор стендов
(частично описывает уже перенесённое). `PERFORMANCE_*`, `*_AUDIT_*.md` — исторические отчёты.

## 4. База данных (`supabase/`)

| Путь | Роль |
|---|---|
| `schema.sql` | Снимок схемы `fauxlore`/`public` с функциями и правами. Обновляется при изменениях схемы |
| `migrations/*.sql` | История изменений схемы: 622 файла с 2026-10-20 по 2026-12-22. Не действующие правила, а журнал воспроизведения схемы. Миграция `20261218220000_city_mercenaries.sql` — городские наёмники Горожан: таблицы `city_mercenary_companies`, `city_mercenary_state_budget`, `city_mercenary_ledger`, SQL-цены, составы, бюджеты, триггер смены хода и RPC `military_city_mercenaries_api`; `20261218223000_city_mercenary_budget_cadence.sql` — пересчёт бюджета раз в восемь ходов и дешёвое обновление лимита рекрутов; `20261218233000_trade_agreement_route_limit_constraint.sql` — CHECK `trade_agreements.route_province_ids` допускает 2–20 провинций, чтобы создание договора не расходилось с лимитом `state_trade_route_limit`; `20261219120000_trade_import_forecast_and_settlement.sql` — `state_trade_forecast.contract_import` стал плановым ввозом по действующим договорам, `state_resource_forecast` получил `settlement_surplus`, добавлен `trade_settlement_surplus`, триггер исполнения договоров читает его вместо `trade_resource_surplus`; `20261219130000_trade_forecast_contracts_single_source.sql` — `state_resource_forecast` отдаёт плановые `contract_import`/`contract_export`, а `state_trade_forecast` читает их готовыми и больше не повторяет запрос по `trade_agreements`; `20261220123000_state_scope_and_modifier_cache.sql` — `military_api('snapshot')` возвращает только провинции государства, его формирований, портов, боёв и наёмников, а постоянные модификаторы кэшируются в `state_permanent_modifier_cache` по ревизии с инвалидацией триггерами; `20261220132000_population_losses.sql` — `state_population_loss_api(text,integer,bigint)` и публичная обёртка: пропорциональное списание населения по сухопутным провинциям методом наибольших остатков, запись в `instant_modifier_events`, доступ администратора и назначенного судьи; `20261221131000_military_battle_profiles.sql` — боевые профили частей, матрица архетипов и поправки местности; `20261221131100_military_battle_engine.sql` — параметры, участники, раунды, контакт и заморозка; `20261221131200_military_battle_resolver.sql` — автоматический расчёт, отступление, гибель командиров и списание людских потерь; `20261221131300_military_battle_api.sql` — read-only API отчётов и единой истории потерь; `20261221131400_military_battle_changelog.sql` — публичная запись; `20261221131500_military_battle_map_api.sql` — компактный доступный государствам RPC значков активных и свежезавершённых боёв; `20261221131600_military_battle_ui_support.sql` — `military_battles.retreat_province_id` в отчёте и `target_battle_id` в ответе уведомлений; `20261221131700_military_battle_ui_changelog.sql` — публичная запись об интерфейсе сражений; `20261221131800_military_battle_state_api.sql` — государственно-ограниченный `military_battle_state_api(target_state)` для активных боёв выбранного государства; `20261221131900_military_battle_state_indexes.sql` — индексы активных боёв по атакующей/обороняющей стороне и истории обороняющей стороны; `20261221132000_military_battle_state_scope_fix_changelog.sql` — публичная запись об исправлении загрузки «Военного дела»; `20261221132100_neutral_battle_contacts.sql` — нейтральные полевые формирования враждебны государствам и участвуют в контакте/расчёте/отступлении; API нейтральной стороны; `20261221132200_neutral_battles_changelog.sql` — публичная запись о нейтральных боях; `20261221132300_state_army_loss_api.sql` — `state_army_loss_api(action,target_state,formation_key,amount)`, журнал `military_formation_loss_adjustments`, ручное списание состава и тот же вычет населения; `20261221132400_state_army_loss_history.sql` — ручные потери в единой истории; `20261221132500_state_army_loss_changelog.sql` — публичная запись; `20261222120000_military_battle_admin_controls.sql` — доп. коэффициенты перевеса сторон 0,1–2 (по умолчанию 1) в `military_battles`, их применение в `military_battle_resolve_one`, `military_battle_admin_api('set_coefficients'|'resolve')` для администратора и досрочный расчёт со списанием тех же людских потерь в население через `apply_state_population_loss`; `20261222120100_military_battle_admin_changelog.sql` — публичная запись; `20261222130000_military_battle_multi_side.sql` — третья сторона в участниках и коэффициенте, `winner_side`, `military_battle_rounds.sides`, `military_battle_retreats`, обобщённый `military_battle_resolve_one` на 2–3 стороны, хелперы отступления по сторонам, `sync_contacts` по участникам, `military_battle_admin_api('assign_sides')`, отчёты/карта/государственный API по участникам; `20261222130100_military_battle_multi_side_changelog.sql` — публичная запись |
| `functions/province-projection/index.js` | **Действующий** обработчик проекций: `handleProvinceProjection`; сам не считает экономику/финансы/политику, читает SQL-ответы (`state_province_economy_preview`, `state_politics_projection`, `state_finance_forecast`, `state_trade_forecast_summary`) |
| `functions/province-projection/*` | Других JS-файлов нет: `economy.js`, `estate-demography.js`, `finance-projection.js` удалены после переноса в SQL |
| `test-*.sql` | SQL-тесты схемы (ручные, на копии базы) |
| `README.md` | Заметки о схеме и её происхождении |

Схемы в live-БД: `fauxlore` (игровая логика и данные, 128 таблиц), `public`
(тонкие обёртки `*_api` для PostgREST), `auth` (пользователи и идентичности),
`fauxlore_vps_preview` (серверные сессии, таблица `sessions`), `extensions`.

Маршрутизатор: `public.fauxlore_api(path, method, body)` разбирает `path` в SQL и вызывает
нужную функцию `fauxlore.*`. Через него подключены пути, которым не нужен отдельный RPC,
в том числе `changelog` и `admin/changelog`. Публичная история изменений хранится в
`fauxlore.changelog_entries` и отдаётся `fauxlore.changelog_api`.

Постоянные модификаторы государства (`state_permanent_modifiers`) собираются из
`state_permanent_modifiers_base` и `state_resource_modifier_rows` и кэшируются в
`state_permanent_modifier_cache` по ревизии `data_revision:live_revision`; кэш хранит
готовый результат и не вводит новых правил. `military_api('snapshot')` возвращает
только провинции, нужные государству, его активным формированиям, портам и
наёмникам, а не всю сухопутную карту.
`state_population_loss_api` — единый расчёт единовременных потерь: администратор или судья
назначенного государства задаёт целое число, население страны берётся из `state_land_totals`,
а списание раскладывается по его сухопутным провинциям пропорционально населению.
`public.state_population_loss_api` — тонкая RPC-обёртка для «Мастерской → Потери».

## 5. Инструменты (`tools/`)

### Сборка и выпуск

| Файл | Роль |
|---|---|
| `build_vps_release.py` | Собирает релиз в `.local/releases/<тег>`; берёт список публикуемых файлов из `build_supabase_site.py`, копирует `assets`, `map-data/tiles`, `province-adjacency.json`, пишет production `app-config.js` |
| `build_supabase_site.py` | Список `PUBLIC` и локальная сборка `.local/supabase-site` |
| `validate_release.mjs` | Проверяет целостность релиза: импорты, версии `?v=<тег>`, backend, каталог модификаторов |
| `build_vps_preview.py`, `build_vps_production_candidate.py` | Сборки отдельных стендов |

### Карта

`build_province_mask.py`, `build_map_tiles.py`, `build-province-adjacency.py`,
`vectorize_rivers.py`, `merge_river_mask.py`, `merge_provinces.py`,
`audit_provinces.py`, `test_province_mask.py`.

### Тесты

`test_*.mjs` — проверки модулей и релиза, в том числе `test_modifier_groups.mjs`
(группы и порядок модификаторов); `test_map_corners.mjs` — ретро-шапка, знак проекта,
светлые иконки панелей, общий угол легенды и карточки объекта; `test_yandex_metrika.mjs` — счётчик Яндекс Метрики в начале `body` входной страницы, его номер, параметры и резервный пиксель; `test_retro_nav.mjs` —
порядок разделов в ретро-каркасе, боковое меню по разделам и отсутствие кота на Стене; `test_wall_forum.mjs` — темы Стены, порядок по активности, свёрнутые посты и названия; `test_state_admin_cleanup.mjs` — «Обзор» без формул и поля лимита, удаление государства только в «Мастерской», базовый лимит развития в «Экономике»; `test_state_overview_order.mjs` — порядок блоков «Обзора»: государство, затем лимиты хода с графиками; `test_colonization_settlement.mjs` — колонизированная провинция сразу становится Поселением; `test_rules_search.mjs` — поиск по правилам и область поиска; `test_development_growth.mjs` — рост развития считается одной функцией для хода и таблицы; `test_application_limit.mjs` — предел выбора провинций в анкете берётся из настроек регистрации; `test_telegram_widget.mjs` — окно Telegram-чата на карте; `test_mobile_selection_panels.mjs` — мобильная карточка провинции и одна встроенная форма; `test_site_build.py`,
`test_province_mask.py` — Python-проверки; `test_colonization_cost_base.sql` —
минимальная ставка колонизации; `test_assimilation_status_recalc.sql` — пересчёт ассимиляции при смене статуса; `test_ten_province_applications.sql` — настройки регистрации: лимит провинций, стартовая казна и престиж; `test_family_registry.sql` — родственники правителя и отдельный список связанных с государством персонажей; `test_succession_window.sql` — окно выбора кандидата при смерти правителя; `test_character_name_pools.sql` — размеры пулов имён по расам и полу; `test_traits.sql` — каталог трейтов, шанс смерти, лимиты наследования и трейты в payload; `test_raids.sql` — шанс и лимит набегов, блокировка после провала, потери армии и гарнизона; `test_garrison_upkeep_wall_judge.sql` — содержание
укреплений и портов, надбавка за недозаполненный гарнизон, Судья в постах Стены и
престиж в снимке модификаторов. `test_trade_route_limit.sql` — лимит торгового маршрута с модификаторами Соли для земли и моря, отдача лимитов через `GET my/trade-agreements`, граница длины в `trade_api`, а также полное создание договора с маршрутом из 11 провинций и уведомление получателя; `test_trade_route_limit_ui.mjs` — выборщик маршрута использует серверный лимит вместо константы 10; `test_trade_availability_api.sql` — `trade_availability_api` совпадает с единым прогнозом и вызывает `state_resource_forecast` один раз на государство; `test_trade_route_edit_ui.mjs` — отмена провинции повторным кликом, возврат к договору с сохранением маршрута и защита от `max=0` при ошибке доступности; `test_trade_price.sql` — guard динамической цены (`trade_dynamic_price`, `trade_step_price`, `trade_resource_elasticity` и их SQL-потребители); `test_projection_sql.sql` — полнота и инварианты `state_finance_forecast` и `state_politics_projection`; `test_province_preview.sql` — preview провинции совпадает с `province_slot_output`, `state_tax_forecast`, `state_population_growth`, `state_recruitment`; `test_resource_balance_projection.mjs` — статический guard единственного источника для налогов, выпуска, лимита маршрута, стоимости действий, политики/финансов, preview и цены; `test_state_scope_and_modifier_cache.sql` — военный снимок не раскрывает все сухопутные провинции, а кэш постоянных модификаторов обновляется при смене ревизии; `test_population_losses.sql` — доступ судьи, точное пропорциональное распределение потерь, история и запрет списать больше населения; `test_population_losses.mjs` — вкладка «Потери» в модульной «Мастерской» у администратора и судьи, RPC без клиентского расчёта и общий ключ кэша `supabase-api.js`.

`test_prestige_limit.sql` — канонический лимит ОП (15 + 10 за городскую провинцию), модификатор «Лимит ОП», ограничение любого дохода и снижения лимита, поля прогноза и индикаторов; `test_prestige_limit_ui.mjs` — модификатор в каталоге и формат «текущий/лимит ОП» в «Обзоре» и «Экономике» без клиентской формулы.

Статические проверки интерфейса читают исходники всех модулей через `tools/ui-sources.mjs`,
карты — через `tools/viewer-sources.mjs`, а стили `viewer.css` — через `tools/css-sources.mjs`.
`test_ui_modules.mjs` проверяет, что модули `ui.js` и `viewer.js` подключены и входят в публичную
сборку, импорты ацикличны, а все JS-модули интерфейса и карты отформатированы до длины строки
не более 120 символов.

## 6. Документация

| Файл | Статус |
|---|---|
| `docs/fauxlore.md` | **Действующие правила игры.** Публикуется на сайте |
| `docs/ui_new.md` | **Действующие правила интерфейса** |
| `docs/single_source_boundary.md` | Решение о едином источнике расчётов |
| `docs/deployment_checklist.md` | Чек-лист миграции и выкладки |
| `docs/resource_slots_and_province_types_plan.md`, `docs/phase2_execution_plan.md` | Планы выполненных этапов (история) |
| `docs/future_ideas.md` | Идеи, не реализовано |
| `docs/Ресурсы и модификаторы.md` | Справочник ресурсов и модификаторов |
| `changes-updates.md` | **Журнал изменений**, обязательная запись для каждой правки |

## 7. Не входит в проект

`.local/` (локальный кэш, сборки, дампы, скрипты), `.dsh-office-*`, `__pycache__/`,
`node_modules/`, `.venv/` — не коммитятся и не являются исходниками. Их можно чистить.

## 8. Быстрый поиск по задачам

| Задача | Файлы |
|---|---|
| Карта, слои, клики | `viewer.js`, `viewer-core.js`, `viewer-gl-ui.js`, `viewer-input-ui.js`, `viewer-labels-ui.js`, `map-ui.js`, `map-tools.js`, `map-data/*` |
| Карта: оверлеи, военные данные и загрузка | `viewer-overlays-ui.js`, `viewer-draw-ui.js`, `viewer-military-ui.js`, `viewer-data-ui.js` |
| Панель государства, таблицы | `state-ui.js`, `state-list-ui.js`, `state-dynasty-ui.js`, `state-panels-ui.js`, `state-modifiers-ui.js`, `economy-ui.js`, `trade-ui.js`, `diplomacy-ui.js`, `table-tools.js` |
| Профиль, вход, анкета, уведомления | `account-ui.js`, `ui.js`, `state-list-ui.js` |
| Армия, флот, найм | `army-ui.js`, `army-formations-ui.js`, `military-ui.js`, `garrison-ui.js` → `military_api`, `garrison_api`, `military_city_mercenaries_api`; история и прогноз Истощения — `military_exhaustion_api`; «История потерь» читает `military_loss_history_api` и объединяет бои с истощением |
| Сражения: ядро и интерфейс | `military_unit_combat_profiles`, `military_unit_matchups`, `military_battle_terrain_modifiers`, `military_battle_parameters`; `military_battle_sync_contacts` + триггеры контакта/заморозки (включая нейтральные полевые формирования как отдельную сторону `state_id=0` в участниках и `null` в state-id боя); `military_battle_resolve_one` и `resolve_military_encounters`; `military_battle_participants`, `military_battle_rounds`; read-only `military_battle_report_api` (report/list), `military_loss_history_api`, государственно-ограниченный `military_battle_state_api(*)` и мировой map-слой `military_battle_map_api` (не используется государственными вкладками); административные `military_battles.attacker_power_coefficient`/`defender_power_coefficient`/`third_power_coefficient` (0,1–2, по умолчанию 1), `military_battles.winner_side`, `military_battle_rounds.sides`, `military_battle_retreats`, `military_battle_participants.side` (`attacker`/`defender`/`third`) — стороны для `military_battle_resolve_one` (обобщён на 2–3 стороны: `eff`, доля, потери/мораль против всех остальных, выбывание сторон, общий лагерь), `fauxlore.military_battle_parse_coefficient`, `military_battle_side_hostile_state`, `military_battle_land_retreat_side`/`military_battle_naval_retreat_side`, `public.military_battle_admin_api('set_coefficients'|'assign_sides'|'resolve')` (ручное назначение сторон из `admin_groups` с переводом `needs_admin` → `pending`, досрочный штатный расчёт с `apply_state_population_loss` и `population_loss_applied=true`), `military_battle_resolve_one` — единственное применение коэффициента и исходов, `military_battle_report_api('report')` отдаёт коэффициенты, `admin_groups`, `third_state_*`, `retreats` и раунды с `sides`; `military_battle_report_api('list')`, `military_battle_state_api` и `military_battle_map_api` считают доступ/итог по участникам и `winner_side`; `army-battles-ui.js`, `army-exhaustion-ui.js`, `army-formations-ui.js`, `military-ui.js`, `viewer-military-ui.js`, `viewer-labels-ui.js`, `viewer-input-ui.js`, `account-ui.js` | `tools/test_battles.sql`, `tools/test_battles_naval.sql`, `tools/test_neutral_battles.sql`, `tools/test_battle_admin_controls.sql`, `tools/test_multi_side_battles.sql`, `tools/test_battles_ui.mjs`, `tools/test_battles_ui_render.mjs`, `tools/test_exhaustion_ui.mjs`, `tools/test_military_order_auto_approval.sql` |
| Городские наёмники Горожан | `military-ui.js` → `military_city_mercenaries_api`; SQL `city_mercenary_*` (`city_mercenary_capacity_from_parts`, `city_mercenary_composition_price`, `city_mercenary_state_summary`, `city_mercenary_finish_turn_before`) → `military_upkeep_summary`, `state_finance_forecast_prepared`; тесты `tools/test_city_mercenaries.sql`, `tools/test_city_mercenaries_ui.mjs` |
| Колонизация | `map-actions-ui.js` (`openColonizationDialog`), `colonization_api` |
| Осады | `army-siege-ui.js` (`mountSiegePanel`, пути `my/sieges`) → `fauxlore_api`, `military_api`, `garrison_api` |
| Стена (форум) | `wall.js`, `wall-editor.js` → `wall_api` (`filters` — темы, `list` — посты темы, `create`/`edit_post` — название) |
| История изменений | `ui.js` (`openChangelog`) → `fauxlore_api` путь `changelog`, таблица `fauxlore.changelog_entries` |
| Набеги | `army-ui.js` (`openRaidDialog`) → `fauxlore_api` пути `my/raids/*`, `admin/raids/*` |
| Модификаторы | `modifier-catalog.js`, `state-modifiers-ui.js`, `admin-modifiers-ui.js` → `admin_modifiers_api` |
| Лимит ОП (престиж) | `fauxlore.state_prestige_limit`, `fauxlore.state_prestige`, триггеры `state_prestige_limit_*`; поля `prestige_limit` в `state_indicators`, `state_finance_forecast_prepared`, `estate_tax_rates_api`, `state_tax_rates_api`; `economy-ui.js` → «Обзор»/«Экономика»; модификатор `prestige_limit_flat` в `modifier-catalog.js`; тесты `tools/test_prestige_limit.sql`, `tools/test_prestige_limit_ui.mjs` |
| Потери населения и армий | `admin-ui.js` (`renderAdminPopulationLosses`) → `populationLossApi` → `state_population_loss_api` для общих потерь; выбор армии → `armyLossApi('armies'|'loss')` → `state_army_loss_api`; `military_formation_loss_adjustments` — журнал ручных списаний, который читает `military_loss_history_api`; каноническое население — `state_land_totals`, общий вычет — `apply_state_population_loss` |
| Постоянные модификаторы и военный снимок | `state_permanent_modifiers_base`, `state_permanent_modifiers`, `state_permanent_modifier_cache`; `public.military_api('snapshot')`; `tools/test_state_scope_and_modifier_cache.sql` |
| Расчётные показатели (карта, карточка — read-only preview) | `province_projection.py`, `province_worker.mjs`, `supabase/functions/province-projection/*` |
| Внутренняя торговля, торговые зоны, цены | SQL в `supabase/schema.sql`: `state_resource_forecast` (`available`, `settlement_surplus`), `trade_resource_surplus`, `trade_settlement_surplus`, `state_trade_forecast`, `state_trade_forecast_summary`, `trade_zone_forecast`, `trade_step_price`, `trade_resource_elasticity`, `settle_trade_contracts_after_budget`; API `trade_overview_api` → `overview.trade_forecast`; `supabase/functions/province-projection/index.js` только передаёт его в `trade-ui.js`; регрессии `tools/test_trade_settlement.sql`, `tools/test_trade_forecast.sql` |
| Политика/стабильность, финансы и preview провинций | SQL `state_politics_projection` (возвращает и `indicators`), `state_finance_forecast` (в снимке — `state_finance_forecast_prepared` с готовыми SQL-входами), `state_province_economy_preview`; снимок projection-воркера передаёт их через `projection/politics`, `finance-forecast`, `projection/province-economy`; торговый прогноз — через лёгкий `projection/trade-summary` (`state_trade_forecast_summary_api`); Python-кэши ключуются на 600 с по ревизии; `state-ui.js`, `state-modifiers-ui.js`, `economy-ui.js`, `viewer-input-ui.js` |
| Источники показателей и их потребители | `docs/single_source_boundary.md`, раздел «Реестр единственных источников»; концепция и UI-план сражений — `docs/battle_concept.md` |
| Вход и сессии | `auth_app.py`, `auth_router.py`, `session_store.py`, `vps-client.js` |
| Новый RPC | SQL-функция в `fauxlore`/`public`, `postgrest_bridge.py` (`ALLOWED_RPC`), `vps-postgrest-client.js` (`enabled`), `supabase-api.js`, миграция, `schema.sql` |
| Выпуск релиза | `tools/build_vps_release.py`, `tools/validate_release.mjs`, nginx `root` |
