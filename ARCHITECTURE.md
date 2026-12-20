# Архитектура Fauxlore

Последняя полная сверка с кодом и live-сервером: **2026-12-12** (релиз `retro-shell-20261212e`). Точечные обновления: **2026-12-20** — кэш постоянных модификаторов, ограничение военного снимка провинциями государства и потери населения; **2026-12-18** — единый SQL-источник внутренней торговли, реестр источников.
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
- `ui.js` — интерфейс и состояние пользователя; данные получает только через `supabase-api.js`.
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

Важно: этот JS — **серверный** расчёт. Клиент не содержит копий `economy.js`,
`estate-demography.js`, `finance-projection.js`.

## 7. База данных

- `fauxlore` — доменная схема: таблицы состояния, справочники, PL/pgSQL-функции
  (ход, налоги, торговля, армия, осады, колонизация, модификаторы, доступ).
- `public` — только обёртки `*_api` для PostgREST и несколько вспомогательных функций.
- `auth` — пользователи и идентичности Google (совместимо с моделью Supabase Auth).
- `fauxlore_vps_preview` — серверные сессии и служебные представления проекций.
- `extensions` — расширения PostgreSQL.

Изменения схемы оформляются миграциями в `supabase/migrations/` (история из 581 файла),
а `supabase/schema.sql` держится как актуальный снимок. Миграции не являются действующими
правилами игры: правила — в `docs/fauxlore.md`, актуальное состояние — в живой БД.

Сборка постоянных модификаторов государства (`state_permanent_modifiers`) кэшируется
в `state_permanent_modifier_cache` по ревизии `data_revision:live_revision`; кэш не
является отдельным источником правил и инвалидируется триггерами на таблицы-источники.

`state_population_loss_api` обслуживает «Мастерскую → Потери» для администратора и судьи
назначенных государств. Население страны читается из `state_land_totals`, а списание
по провинциям считается в SQL по их населению с наибольшими остатками; клиент получает
готовый итог. RPC добавлен в `ALLOWED_RPC`, production-клиент, `supabase-api.js` и тесты.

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
