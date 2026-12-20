# Карта проекта Fauxlore

Назначение: быстро найти нужный файл и его зависимости, не читая проект целиком.
Последняя полная сверка с кодом и live-сервером: **2026-12-12** (релиз `retro-shell-20261212e`). Точечные обновления: **2026-12-20** — кэш постоянных модификаторов, ограничение военного снимка провинциями государства и вкладка «Потери»; **2026-12-18** — единый источник внутренней торговли и торговых зон, реестр источников.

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
| `vps/production-index.html` | Настоящая входная страница приложения. При сборке копируется в `index.html` релиза. Подключает `app-config.js?v=3`, `viewer.css?v=<тег>`, `viewer.js?v=<тег>`. **Прод** | asset-файлы, версии модулей |
| `index.html` (корень) | Редирект GitHub Pages на `https://sixiemeterre.ru/`. Не приложение. **История** | — |
| `viewer.css` | Стили всей карты и панелей. **Прод** | — |
| `retro.css` | Единственная тема интерфейса (Gruvbox): плотная сетка, рубленые рамки. Класс `body.retro-ui` стоит в разметке страницы постоянно | — |
| `retro-shell.css` | Каркас интерфейса: боковое меню разделов и рабочая область под общей шапкой. Для всех пользователей | — |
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

**`viewer.js`** — точка входа карты: canvas, слои, зум, клики, отрисовка маркеров и формирований.
Экспорта нет. Зависит от: `ui.js`, `supabase-api.js`, `local-events.js`, `projection-sync.js`, `map-tools.js`.

**`map-tools.js`** — геометрия и форматирование карты: `distance`, `polygonArea`,
`segmentsIntersect`, `simplePolygon`, `niceLength`. Зависимостей нет.

### Интерфейс

**`ui.js`** — основной контроллер интерфейса: состояние пользователя, панели, диалоги,
админские редакторы, запуск гидратации, подписки на события карты, окно «История изменений»
(`openChangelog` → маршрут `changelog`).
Экспорт: `initUI`, `hydrateUI`, `api`, `loadInitialMap`, `settings`, `LAYERS`,
`TERRAIN_FIELD_CONFIG`, `TERRAIN_FIELD_LAYERS`, `terrainFieldLabel`,
`consistentProvinceProjectionApi`, `isAdmin`, `isAdminEditing`, `isAdminPainting`,
`canRenameProvince`, `canRenameMarker`, `getCategories`.
Зависит от: `modifier-catalog.js`, `supabase-api.js`, `projection-sync.js`, `view-state.js`,
`state-principles.js`, `wall.js`, `rules.js`, `military-ui.js`, `local-events.js`,
`table-tools.js`, `neutral-forces-ui.js`, `admin-rollback-ui.js`.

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
`playerContactsApi`, `stateJournalApi`, `governmentFormPreviewApi`,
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
| `military-ui.js` | Панели армии, флотов, найма, приказов, админской очереди; `casusBelli` | `supabase-api.js`, `table-tools.js`, `garrison-ui.js` |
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
| `migrations/*.sql` | История изменений схемы: 581 файл с 2026-10-20 по 2026-12-20. Не действующие правила, а журнал воспроизведения схемы |
| `functions/province-projection/index.js` | **Действующий** расчётный модуль: `handleProvinceProjection`. Запускается VPS-воркером |
| `functions/province-projection/economy.js`, `estate-demography.js`, `finance-projection.js` | Модули того же расчёта (производство, демография сословий, финансы) |
| `test-*.sql` | SQL-тесты схемы (ручные, на копии базы) |
| `README.md` | Заметки о схеме и её происхождении |

Схемы в live-БД: `fauxlore` (игровая логика и данные, 121 таблица), `public`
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
светлые иконки панелей, общий угол легенды и карточки объекта; `test_retro_nav.mjs` —
порядок разделов в ретро-каркасе, боковое меню по разделам и отсутствие кота на Стене; `test_wall_forum.mjs` — темы Стены, порядок по активности, свёрнутые посты и названия; `test_state_admin_cleanup.mjs` — «Обзор» без формул и поля лимита, удаление государства только в «Мастерской», базовый лимит развития в «Экономике»; `test_state_overview_order.mjs` — порядок блоков «Обзора»: государство, затем лимиты хода с графиками; `test_colonization_settlement.mjs` — колонизированная провинция сразу становится Поселением; `test_rules_search.mjs` — поиск по правилам и область поиска; `test_development_growth.mjs` — рост развития считается одной функцией для хода и таблицы; `test_application_limit.mjs` — предел выбора провинций в анкете берётся из настроек регистрации; `test_telegram_widget.mjs` — окно Telegram-чата на карте; `test_mobile_selection_panels.mjs` — мобильная карточка провинции и одна встроенная форма; `test_site_build.py`,
`test_province_mask.py` — Python-проверки; `test_colonization_cost_base.sql` —
минимальная ставка колонизации; `test_assimilation_status_recalc.sql` — пересчёт ассимиляции при смене статуса; `test_ten_province_applications.sql` — настройки регистрации: лимит провинций, стартовая казна и престиж; `test_family_registry.sql` — родственники правителя и отдельный список связанных с государством персонажей; `test_succession_window.sql` — окно выбора кандидата при смерти правителя; `test_character_name_pools.sql` — размеры пулов имён по расам и полу; `test_traits.sql` — каталог трейтов, шанс смерти, лимиты наследования и трейты в payload; `test_raids.sql` — шанс и лимит набегов, блокировка после провала, потери армии и гарнизона; `test_garrison_upkeep_wall_judge.sql` — содержание
укреплений и портов, надбавка за недозаполненный гарнизон, Судья в постах Стены и
престиж в снимке модификаторов; `test_population_losses.sql` — доступ судьи, точное пропорциональное распределение потерь, история и запрет списать больше населения; `test_population_losses.mjs` — вкладка «Потери» у администратора и судьи, RPC без клиентского расчёта и общий ключ кэша `supabase-api.js`. `test_trade_route_limit.sql` — лимит торгового маршрута с модификаторами Соли для земли и моря, отдача лимитов через `GET my/trade-agreements` и граница длины в `trade_api`; `test_trade_route_limit_ui.mjs` — выборщик маршрута использует серверный лимит вместо константы 10; `test_state_scope_and_modifier_cache.sql` — военный снимок не раскрывает все сухопутные провинции, а кэш постоянных модификаторов обновляется при смене ревизии.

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
| Карта, слои, клики | `viewer.js`, `ui.js`, `map-tools.js`, `map-data/*` |
| Панель государства, таблицы | `ui.js`, `table-tools.js` |
| Армия, флот, найм | `military-ui.js`, `garrison-ui.js` → `military_api`, `garrison_api` |
| Колонизация | `ui.js` (`openColonizationDialog`), `colonization_api` |
| Осады | `ui.js` (`mountSiegePanel`, пути `my/sieges`) → `fauxlore_api`, `military_api`, `garrison_api` |
| Стена (форум) | `wall.js`, `wall-editor.js` → `wall_api` (`filters` — темы, `list` — посты темы, `create`/`edit_post` — название) |
| История изменений | `ui.js` (`openChangelog`) → `fauxlore_api` путь `changelog`, таблица `fauxlore.changelog_entries` |
| Набеги | `ui.js` (`openRaidDialog`) → `fauxlore_api` пути `my/raids/*`, `admin/raids/*` |
| Модификаторы | `modifier-catalog.js`, `ui.js` → `admin_modifiers_api` |
| Потери населения | `ui.js` (`renderAdminPopulationLosses`) → `populationLossApi` → `state_population_loss_api`; каноническое население — `state_land_totals` |
| Расчётные показатели (карта, карточка — read-only preview) | `province_projection.py`, `province_worker.mjs`, `supabase/functions/province-projection/*` |
| Внутренняя торговля, торговые зоны, цены | SQL в `supabase/schema.sql`: `state_trade_forecast`, `state_trade_forecast_summary`, `trade_zone_forecast`, `trade_step_price`, `trade_resource_elasticity`; API `trade_overview_api` → `overview.trade_forecast`; `supabase/functions/province-projection/index.js` только передаёт его в `ui.js` |
| Постоянные модификаторы и военный снимок | `state_permanent_modifiers_base`, `state_permanent_modifiers`, `state_permanent_modifier_cache`; `public.military_api('snapshot')`; `tools/test_state_scope_and_modifier_cache.sql` |
| Источники показателей и их потребители | `docs/single_source_boundary.md`, раздел «Реестр единственных источников» |
| Вход и сессии | `auth_app.py`, `auth_router.py`, `session_store.py`, `vps-client.js` |
| Новый RPC | SQL-функция в `fauxlore`/`public`, `postgrest_bridge.py` (`ALLOWED_RPC`), `vps-postgrest-client.js` (`enabled`), `supabase-api.js`, миграция, `schema.sql` |
| Выпуск релиза | `tools/build_vps_release.py`, `tools/validate_release.mjs`, nginx `root` |
