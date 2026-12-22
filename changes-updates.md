# Changes & updates

Журнал изменений кода и игровых механик Fauxlore.

## Правила ведения

- Каждое изменение кода фиксируется отдельной записью.
- Версия: `YYYY.MM.DD.N`, где `N` — порядковый номер изменения за день.
- Дата: ISO `YYYY-MM-DD` (Europe/Moscow).
- В записи указываются: тип изменения, затронутые файлы и механики, суть, миграции, релиз и коммит.
- Запись добавляется до коммита; изменение без записи не считается завершённым.
- История до создания журнала остаётся в Git; журнал ведётся начиная с версии `2026.11.29.1`.

## 2026.12.22.4 — 2026-12-22

### Ручное назначение сторон администратором и трёхсторонние сражения

- Тип: игровая механика, серверный расчёт, административный API и интерфейс.
- **Стороны.** `military_battle_participants.side` теперь допускает `attacker`/`defender`/`third`; состав лагеря определяется участниками, а не legacy-колонками `attacker_state_id`/`defender_state_id`. На одну сторону можно назначить несколько государств и нейтральные силы (общий лагерь). Добавлены `military_battles.third_power_coefficient` (0,1–2, по умолчанию 1), `military_battles.winner_side`, `military_battle_rounds.sides jsonb` (по каждой участвовавшей стороне: кубик, множитель, сила, доля, мораль до/после, потери) и таблица `military_battle_retreats` (строка на каждого проигравшего). Старые раунды и завершённые бои миграция заполнила `sides`, `winner_side` и `retreats`; `military_battle_rounds`/`military_battle_participants` продолжают отдавать прежние attacker/defender-поля для двух сторон.
- **Назначение сторон.** `public.military_battle_admin_api('assign_sides', battle_key, {"assignments":[{"state_id":…,"side":"attacker"|"defender"|"third"},…]})` только для администратора и активного боя. Сервер берёт все боеспособные формирования провинции/домена (`military_battle_contact_formations`), требует назначить сторону каждой группе `state_id` (нейтральные — `state_id: null`), требует непустых атакующего и защитника, пересобирает участников и переводит `needs_admin` → `pending`. Пропуски, чужие группы, дубли и недопустимые стороны отклоняются 22023; игроку/не-администратору — 42501. `military_battle_report_api('report')` для администратора отдаёт `admin_groups` — все контингенты провинции с текущей стороной и формированиями.
- **Контакт.** `military_battle_sync_contacts` в ветке существующего боя добавляет подкрепления по уже назначенной стороне группы (включая нейтралов `state_id=0`); не назначенные группы включают `needs_admin` по прежним правилам конфликта. Коалиционный/трёхсторонний бой после назначения остаётся `pending` при последующих сверках; вторая армия того же государства-игрока в трёхстороннем бою автоматически встаёт на его сторону.
- **Расчёт.** `fauxlore.military_battle_resolve_one` обобщён на 2–3 стороны. Для двух сторон сохранены прежние формулы и результаты. Для трёх: каждая сторона воюет со всеми остальными, её эффективная сила считается против объединённых угроз остальных сторон, доля — `eff / sum(eff)` действующих сторон, потери и урон морали используют долю чужих сил `1 − share`; выбывшая по нулевой морали или нулю держащих частей сторона пропускается, оставшиеся продолжают; после 12 раундов победитель по морали, затем силе, затем `defender` → `attacker` → `third`. Коэффициент перевеса умножает вклад стороны (включая `third_power_coefficient`). Все проигравшие получают отдельные отступления/уничтожение через `military_battle_land_retreat_side`/`military_battle_naval_retreat_side` (старые функции — обёртки). `military_battle_roll_d6`, `military_battle_add_participant`, `military_formation_in_pending_battle` допускают `third`.
- **API/UI.** `report` отдаёт `third_state_id`/`third_state_name`, `third_power_coefficient`, `retreats`, `admin_groups` и раунды с `sides`; `list`/`state_api`/`map_api` считают доступ и итог по участникам и `winner_side` (третья сторона и любой член лагеря видят бой). `army-battles-ui.js` рисует третью сторону и третью колонку раундов, показывает администратору форму «Стороны сражения» (select на каждую группу + «Применить стороны») и поле коэффициента третьей стороны; `viewer-labels-ui.js` рисует цвет третьей стороны и её имя победителя. Клиентских формул расчёта нет.
- Миграции: `supabase/migrations/20261222130000_military_battle_multi_side.sql`, `supabase/migrations/20261222130100_military_battle_multi_side_changelog.sql` (публичная запись `2026.12.22.2`); `supabase/schema.sql` переснят с live (`pg_dump --schema-only --no-owner`). Мост и `vps-postgrest-client.js` менять не потребовалось — использован уже разрешённый `military_battle_admin_api`.
- Документация: `docs/fauxlore.md`, `docs/battle_concept.md` (редакция 9, раздел 11), `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Тесты: новый `tools/test_multi_side_battles.sql` — PASS на live в транзакции с откатом: контакт A+B+нейтралы и A+B+C даёт `needs_admin`, `admin_groups` из 3 групп, права игрока, отказы пустого/неполного/недопустимого распределения, назначение трёх сторон, коалиция и возврат к трём сторонам, подкрепление A на его сторону, расчёт 10 раундов с `sides` всех трёх сторон, доли = 1, две строки `retreats`, списание населения только за государства, доступ и `outcome` третьего государства через `report`/`list`/`state_api`/`map_api`, коэффициент третьей стороны. Перезапущены `test_battles.sql`, `test_battles_naval.sql`, `test_neutral_battles.sql`, `test_battle_admin_controls.sql`, `test_runtime_contract.sql`, `test_single_source.sql` — PASS; расширены `tools/test_battles_ui.mjs` и `tools/test_battles_ui_render.mjs`. Полный JS-прогон `tools/test_*.mjs` — **37/37**; `validate_release.mjs` — OK.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261222T123217Z-pre-battle-multi-side.dump` (`pg_restore --list` — OK). Миграции применены к live `fauxlore_production_candidate` через `psql --single-transaction -v ON_ERROR_STOP=1`; живая схема проверена (`third_power_coefficient`, `winner_side`, side CHECK с `third`, `retreats`, `rounds.sides`).
- Все клиентские `?v=`-теги и `vps/production-index.html` переведены с `battle-admin-20261222` на `battle-sides-20261222`.
- Релиз: `battle-sides-20261222` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/battle-sides-20261222`, права 755/644; nginx переключён после `nginx -t`; бэкап конфига `/opt/fauxlore/nginx-configs/fauxlore-20261222T123307Z-pre-battle-sides.conf`. Production отдаёт `index.html` с тегом `battle-sides-20261222`, `army-battles-ui.js` с `data-battle-side-form`/`assign_sides`, `retro.css` с `battle-round-third` и `--battle-side-count`; обновлённые правила — `docs/fauxlore.md`; `military_battle_admin_api` без сессии — 401, `/api/health` — 200.
- Коммит: `c6b4371` (`feat: add multi-side battles and admin side assignment`).

## 2026.12.22.3 — 2026-12-22

### Администратор управляет расчётом сражений: доп. коэффициент перевеса и досрочный расчёт

- Тип: игровая механика, серверный расчёт, административный API и интерфейс.
- `fauxlore.military_battles.attacker_power_coefficient` и `defender_power_coefficient` — `numeric(6,3) not null default 1` с CHECK 0,1–2. Коэффициент умножает боевой вклад всех частей стороны в единственном расчёте `fauxlore.military_battle_resolve_one` (в каждом раунде и в итоговых силах); незаданное значение 1 не меняет расчёт. После завершения боя менять коэффициент нельзя.
- Новый `public.military_battle_admin_api(action, battle_key, payload)` только для роли администратора (иначе 42501): `set_coefficients` принимает коэффициенты сторон (пустое/null — 1, отсутствующее поле сохраняет прежнее значение, значения вне 0,1–2 и нечисловые отклоняются 22023) у `pending`/`needs_admin`; `resolve` запускает штатный расчёт только у `pending`. Для этого берутся те же блокировки, что у закрытия хода (`game_calendar`, затем advisory `fauxlore:military_battle`), вызывается тот же `military_battle_resolve_one`, а затем людские потери боя списываются через `fauxlore.apply_state_population_loss(...,'Сражение',...)` и выставляется `population_loss_applied=true`. Бой получает `resolved_year/turn` текущего календаря; закрытие хода его не пересчитывает и население повторно не списывает. Бой `needs_admin` досрочно не рассчитывается.
- `military_battle_report_api('report')` отдаёт `attacker_power_coefficient`/`defender_power_coefficient`; `military_battle_parse_coefficient(jsonb)` — общий серверный разбор/валидация значения.
- UI: `army-battles-ui.js` показывает блок «Управление расчётом» только администратору в активной карточке боя (короткая карточка на карте и полный отчёт): поля «Доп. коэффициент перевеса» для атакующего и защитника с кнопкой «Сохранить коэффициенты» и кнопка «Завершить расчёт сейчас» с подтверждением. После действия карточка перечитывает серверный отчёт; досрочный расчёт рассылает `map:refresh` и `state:resources-changed`. Игроки административных элементов не видят. Новая обёртка `militaryBattleAdminApi` в `supabase-api.js`; RPC добавлен в `ALLOWED_RPC` моста и `enabled` клиента (`vps-postgrest-client.js`). Клиентской формулы коэффициента нет.
- Миграции: `supabase/migrations/20261222120000_military_battle_admin_controls.sql`, `supabase/migrations/20261222120100_military_battle_admin_changelog.sql` (публичная запись `2026.12.22.1` о механике); `supabase/schema.sql` переснят с live (`pg_dump --schema-only --no-owner`).
- Документация: `docs/fauxlore.md`, `docs/battle_concept.md` (редакция 8, раздел 10), `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Тесты: новый `tools/test_battle_admin_controls.sql` (права, значения по умолчанию, установка/сброс/границы/отказы, влияние коэффициента 2 на равный бой 300/300, досрочный расчёт с раундами и списанием населения, запрет повторного расчёта и изменения после завершения, отсутствие повторного списания при закрытии хода) — PASS на live в транзакции с откатом; расширены `tools/test_battles_ui.mjs` и `tools/test_battles_ui_render.mjs`. Полный JS-прогон `tools/test_*.mjs` — **37/37**; SQL-тесты `test_battles.sql`, `test_battles_naval.sql`, `test_neutral_battles.sql`, `test_runtime_contract.sql`, `test_single_source.sql` — PASS; `validate_release.mjs` — OK.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261222T120117Z-pre-battle-admin.dump` (`pg_restore --list` — OK); бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261222T120117Z-pre-battle-admin.py`. Миграции применены к live `fauxlore_production_candidate` через `psql --single-transaction -v ON_ERROR_STOP=1`; мост `/opt/fauxlore-auth/postgrest_bridge.py` обновлён с новым allowlist и перезапущен (`fauxlore-postgrest-bridge-production` active).
- Все клиентские `?v=`-теги и `vps/production-index.html` переведены с `raid-button-20261222` на `battle-admin-20261222`.
- Релиз: `battle-admin-20261222` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/battle-admin-20261222`, права 755/644; nginx переключён после `nginx -t`; бэкап конфига `/opt/fauxlore/nginx-configs/fauxlore-20261222T120304Z-pre-battle-admin.conf`. Production отдаёт `index.html` с тегом `battle-admin-20261222`, `army-battles-ui.js` с `battleAdminMarkup`/`data-battle-resolve`, `vps-postgrest-client.js` с `military_battle_admin_api`; `/api/health` отвечает 200, новый RPC без сессии отвечает 403, а не 404/501.
- Коммит: `e233425` (`feat: add admin battle coefficients and early resolution`).

## 2026.12.22.2 — 2026-12-22

### Возвращена кнопка «Разграбить» у армий в провинциях

- Тип: исправление клиентского интерфейса. Серверные расчёты, правила набегов, схема БД и API не менялись.
- Причина: после разбиения `ui.js` на модули состояние выбора (`ui.selectedProvince`, `ui.selectionActionRevision`) обновлялось в обработчике `map:selection-changed` из `map-actions-ui.js`, который регистрируется позже, чем `army-ui.js` (его раньше подключает цепочка `ui.js → army-marker-ui.js → army-siege-ui.js → army-ui.js`). `renderSelectedRaid` при событии получал ещё старую ревизию и после `await loadColonizationMilitary(...)` отбрасывал результат проверкой `revision !== ui.selectionActionRevision`.
- На живой БД проверено: государство Ансиенте (`state_id=13`) — у «Первой армии Ансиенте» (`id=73`) `domain='land'`, `active=true`, `province_id=658`, `transported_by is null`; провинция 658 сухопутная и нейтральная (`province_values.category_id` не задан). Данные и серверный снимок были корректны, кнопку скрывала клиентская проверка ревизии.
- Исправлено: обновление `ui.selectedProvince` и `ui.selectionActionRevision` перенесено в `ui-core.js` — ядро вычисляется раньше доменных модулей, поэтому все обработчики `map:selection-changed` видят актуальное состояние выбора. Дубль из `map-actions-ui.js` удалён; очистка встроенных форм осталась там же.
- Тесты: новый `tools/test_raid_selection_order.mjs` воспроизводит порядок вычисления `ui-core → army-ui → map-actions-ui` и событие выбора: до исправления кнопка не появлялась, после — появляется для армии в нейтральной провинции 658, а при выборе провинции без армии исчезает. Точечно: `test_ui_modules.mjs`, `test_raid_selection_order.mjs`, `test_yandex_metrika.mjs`, `test_battles_ui_render.mjs` — PASS. Полный JS-прогон — **37/37**; `python -m unittest test_site_build` (из `tools`) — OK.
- Версии `?v=` в 43 клиентских JS-модулях и `vps/production-index.html` подняты с `yandex-metrika-20261222` до тега релиза `raid-button-20261222`.
- Документация: `PROJECT_MAP.md`, `ARCHITECTURE.md`, `docs/deployment_checklist.md`.
- Миграций БД нет. Публичная запись changelog не добавлялась: правила, механики и баланс набегов не менялись, исправлено только отображение кнопки.
- Релиз: `raid-button-20261222` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/raid-button-20261222`, права 755/644, nginx переключён после `nginx -t`. Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261222T101944Z-pre-raid-button.conf`. Production отдаёт `index.html` с тегом `raid-button-20261222`; `ui-core.js` и `map-actions-ui.js` отвечают HTTP 200 и совпадают с локальной сборкой по MD5, в `ui-core.js` есть перенесённый обработчик, в `map-actions-ui.js` нет `selectionActionRevision++`.
- Коммит: `50bf9c4` (`fix: restore raid button after modular selection order`).

## 2026.12.22.1 — 2026-12-22

### Счётчик Яндекс Метрики № 115267559 на входе приложения

- Тип: клиентская аналитика, статическая разметка релиза. Игровые механики, расчёты, API и БД не менялись.
- В `vps/production-index.html` сразу после открывающего тега `<body>` добавлен выданный код счётчика: асинхронная загрузка `https://mc.yandex.ru/metrika/tag.js?id=115267559`, инициализация `ym(115267559, 'init', {ssr:true, webvisor:true, clickmap:true, ecommerce:"dataLayer", referrer: document.referrer, url: location.href, accurateTrackBounce:true, trackLinks:true})` и резервный пиксель `https://mc.yandex.ru/watch/115267559` в `noscript`. Код расположен до разметки приложения и его скриптов, поэтому подключается на входной странице SPA.
- `vps/production-index.html` — исходник, который сборка копирует в `index.html` релиза. Корневой `index.html` остаётся редиректом GitHub Pages и счётчик не получает. Серверная логика и игровые данные не затронуты: это браузерная аналитика.
- Версии `?v=` в 43 клиентских JS-модулях и входной странице подняты с `battle-icon-expiry-20261221` до тега релиза `yandex-metrika-20261222`, чтобы браузер запросил актуальные ресурсы.
- Документация: `PROJECT_MAP.md`, `ARCHITECTURE.md`. Новый guard `tools/test_yandex_metrika.mjs` проверяет место подключения, номер счётчика, параметры инициализации и резервный пиксель.
- Проверки: `node tools/test_yandex_metrika.mjs` — PASS; полный JS-прогон — **36/36**; `python -m unittest tools.test_site_build` — OK (1 тест); `tools/validate_release.mjs` — OK (141 файл, 58 JS, 92 модификатора). В headless Edge production-страница открылась с заголовком «Sixième Terre», `typeof window.ym === 'function'`; `GET https://mc.yandex.ru/metrika/tag.js?id=115267559` и `GET https://mc.yandex.ru/watch/115267559/1?...` вернули HTTP 200, исключений и сетевых ошибок Метрики нет.
- Миграций БД нет. Публичная запись changelog не добавлялась: игровые правила, механики и баланс не менялись. SQL-тесты не запускались, поскольку серверный код и схема не менялись.
- Релиз: `yandex-metrika-20261222` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/yandex-metrika-20261222`, права 755/644, nginx переключён после `nginx -t`. Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261222T070425Z-pre-yandex-metrika.conf`. Production отдаёт `index.html`, побайтно совпадающий со сборкой (10 483 байта), теги `viewer.js`, `ui.js`, `viewer.css` и `/api/health` отвечают HTTP 200.
- Коммит: `3fb3833` (`feat: add Yandex Metrika to production entry`).

## 2026.12.21.10 — 2026-12-21

### Значок завершённого боя исчезает после следующей смены хода

- Срок показа на сервере уже был задан: `military_battle_map_api` отдаёт завершённый бой только в ходе после его расчёта (сравнивает `resolved_year`/`resolved_turn` с календарём). При следующей смене хода условие перестаёт выполняться, а запись остаётся в `military_battle_report_api('list')`, отчёте и истории потерь. Механика и срок не менялись.
- Причина, по которой значок мог визуально остаться: успешная смена хода в `ui.js` обновляла календарь и казну, но не перезапрашивала карту. Исправлено: после `admin/turn/advance` обработчик рассылает `state:resources-changed` и `map:refresh`. `viewer-military-ui.js` заменяет `viewerState.mapBattles` новым ответом сервера, поэтому устаревший значок уходит; запись во вкладке «Сражения» не зависит от фильтра карты.
- `docs/fauxlore.md`: прямо указано, что значок с итогом показывается в течение следующего хода, а затем исчезает; запись о сражении сохраняется. Уточнены `ARCHITECTURE.md`, `docs/single_source_boundary.md` и `docs/deployment_checklist.md`; в `docs/battle_concept.md` это проектное правило уже было.
- Тесты: в `tools/test_battles.sql` добавлена проверка — после расчёта значок виден, после следующей смены хода ещё виден, после ещё одной — отсутствует, а список сражений запись сохраняет. В `tools/test_battles_ui.mjs` добавлен guard, что обработчик смены хода шлёт `map:refresh`. Расширенный SQL-тест PASS на живой БД в откате; полный JS-прогон — **35/35**.
- Миграций БД нет. Публичная запись changelog не добавлялась: игровая механика и её срок не менялись, исправлено только обновление карты после смены хода.
- Релиз: `battle-icon-expiry-20261221` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/battle-icon-expiry-20261221`, права 755/644, nginx переключён после `nginx -t`; production отдаёт новый тег. Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261221T201302Z-pre-battle-icon-expiry.conf`. В production `ui.js` содержит обновление карты в обработчике смены хода, обновлённый текст правил отвечает HTTP 200.
- Коммит: `223d34d` (`fix: refresh map icons after turn advance`).

## 2026.12.21.9 — 2026-12-21

### Лимит ОП (очков престижа)

- Тип: игровая механика, серверный расчёт, API и интерфейс.
- Лимит ОП: `fauxlore.state_prestige_limit` — единственный источник: 15 за государство + по 10 за каждую принадлежащую государству провинцию типа «Город» или «Столица» (по владению, не оккупации) + постоянные модификаторы `prestige_limit_flat`; итог не ниже нуля. `fauxlore.state_prestige` возвращает действующий престиж — минимум накопленного и лимита. Триггер `state_prestige_limit_guard` ограничивает любые изменения `state_profiles.prestige` (доход хода, вердикт, разовые назначения), а триггеры на назначения/глобальные модификаторы, владение и тип провинции, принципы/расу/религию урезают накопленный престиж при снижении лимита. Миграция разово ограничила уже накопленный престиж (3 государства: 45→25, 47→25, 29→25).
- Модификатор: в `permanent_modifier_definitions` добавлен `prestige_limit_flat` — «Лимит ОП», единица «ОП», область «Государство», назначается только государству (не провинции). Он автоматически доступен в вердиктах (`wall.js`) и в «Мастерская → Конструктор модификаторов» (`admin-modifiers-ui.js`) через общий каталог; `modifier-catalog.js` получил подпись, единицу и группу «Престиж и займы». `admin_modifiers_api` запрещает назначать его провинции.
- API/UI: `state_indicators` отдаёт `prestige` и `prestige_limit`, `state_finance_forecast_prepared` — `current_prestige`, `prestige_limit` и `next_prestige` с учётом предела; `estate_tax_rates_api` и `state_tax_rates_api` — готовые `prestige` и `prestige_limit`. `economy-ui.js` в «Обзоре» (карточка «Престиж») и «Экономике» (KPI «Престиж») показывает «текущий/лимит ОП», например «9/25 ОП»; клиентской формулы лимита нет.
- Миграции: `20261221174500_state_prestige_limit.sql`, `20261221174600_state_prestige_limit_changelog.sql` (публичная запись `2026.12.21.8`); `supabase/schema.sql` синхронизирован с live.
- Тесты: новый `tools/test_prestige_limit.sql` (база 15 + 10 × города, модификатор через `admin_modifiers_api`, ограничение дохода, отрицательный лимит, потеря и появление города, поля прогноза и индикаторов) — PASS на живой БД в транзакции с откатом; обновлён `tools/test_projection_sql.sql` (инвариант `next_prestige = least(limit, current + saldo)`), новый `tools/test_prestige_limit_ui.mjs`; полный JS-прогон — **35/35**. SQL: `test_projection_sql.sql`, `test_single_source.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql` — PASS.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T174500Z-pre-prestige-limit.dump` (`pg_restore --list` — OK). Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261221T175500Z-pre-prestige-limit.conf`.
- Релиз: `prestige-limit-20261221` (141 файл, 58 JS, 92 модификатора), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/prestige-limit-20261221`, права 755/644, nginx переключён после `nginx -t`; production отдаёт новый тег и `economy-ui.js` (200). Все клиентские импорты переведены на тег `prestige-limit-20261221`.
- Коммит: `3ac1b32` (`feat: add prestige limit and modifier`).

## 2026.12.21.8 — 2026-12-21

### «Правила и механики» — только игровым языком

- `docs/fauxlore.md` очищен от технических имён функций, таблиц, полей, параметров и служебных статусов. Убраны обращения к API и служебным путям, имена переменных и программных функций (`floor`, `clamp`, `max`), символы технических формул с латинскими обозначениями. Механики и числа не менялись.
- В частности, вместо названий статусов боя теперь написано «ожидает расчёта», «нужно определить стороны», «завершён»; вместо служебных названий — «боевая сила», «вес потерь», «действующий контроль», «полный штатный экипаж». Формулы прироста населения, преступности, выпуска и потребности, рекрутов, боя и городских наёмников переписаны словами и таблицами без программных обозначений. Технические правила расчёта стали разделом «Как рассчитываются выпуск и потребность».
- Удалены все backtick-обозначения кода. Остались только нормальные игровые обозначения: название игры, валюта `G`, римские уровни укреплений и запись кубика сотни. Технические сведения для разработчиков по-прежнему находятся в `ARCHITECTURE.md`, `PROJECT_MAP.md`, `docs/single_source_boundary.md`, `docs/ui_new.md`, `docs/battle_concept.md` и изменениях схемы.
- Проверки: `test_colonization_settlement.mjs` (правила колонизации), `test_rules_search.mjs` (поиск по правилам), `test_ui_modules.mjs` (сборка и модули) проходят; полный JS-прогон — **34/34**. Миграций БД и изменений игровых расчётов нет, поэтому публичная запись changelog не добавлялась.
- Релиз: `rules-readable-20261221b` — 141 файл, 58 JS, 91 модификатор, `validate_release.mjs` — OK. Запрос загрузки правил получил новый ключ обновления; выложено в `/opt/fauxlore/releases/rules-readable-20261221b`, права 755/644, nginx переключён после `nginx -t`. Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261221T125909Z-pre-rules-readable-b.conf`. Проверено по production: файл правил отвечает HTTP 200, в нём нет `needs_admin`, обратных кавычек и технических имён; загрузчик правил и модули используют новый ключ.
- Коммит: `b0a193e` (`docs: rewrite player rules without code identifiers`).

## 2026.12.21.7 — 2026-12-21

### Ручные людские потери для конкретной армии в «Мастерской → Потери»

- UI: существующая форма вкладки «Потери» расширена выбором армии государства. Без выбора армии работает прежнее списание населения государства; при выборе сухопутной армии администратор или судья назначенного государства вводит число людских потерь и нажимает «Применить». Список армий загружается только для выбранного государства (`armyLossApi('armies', stateId)`), показывает доступное число пехотинцев и кавалеристов, отключает армии без них и формирования в ожидающем сражении с пояснением. Клиент не рассчитывает распределение по частям и не дублирует серверную формулу.
- Сервер: новый `public.state_army_loss_api(action,target_state,formation_key,amount)`. `armies` отдаёт только действующие сухопутные армии выбранного государства (без мирового среза); `loss` проверяет владение/роль судьи, блокировку армии в `pending`/`needs_admin`, запрещает ноль, отрицательное значение и сумму сверх численности пехоты и кавалерии. Потери распределяются между частями категорий «Пехота» и «Кавалерия» пропорционально методом наибольших остатков (детерминированно), строки с нулём удаляются; артиллерия, осадные машины, маркитанты и флот не затрагиваются. Если частей не осталось, формирование деактивируется, командир освобождается, ожидающие приказы отменяются.
- Население: после изменения армии ровно то же число списывает существующий `fauxlore.apply_state_population_loss(target_state, amount, 'Потери армии: '||formation_name, actor.id)` — один источник распределения по провинциям и событие в `instant_modifier_events`; ручная операция и бой/истощение используют один механизм, но отдельные источники. Перед изменением берётся тот же порядок блокировок, что у закрытия хода: календарь, затем военный advisory-lock.
- Аудит и история: новая таблица `military_formation_loss_adjustments` хранит год, ход, государство, formation_id и имя на момент операции, число, eligible до/после, разбивку по частям, население до/после, автора и время. `public.military_loss_history_api('history', formation_id, ...)` теперь объединяет истощение, бои и ручные списания (`source='manual'`), а клиентский диалог помечает строку «Ручное списание администратором».
- Миграции: `20261221132300_state_army_loss_api.sql`, `20261221132400_state_army_loss_history.sql`, `20261221132500_state_army_loss_changelog.sql`; обновлён `supabase/schema.sql`. Мост и production-клиент получили `state_army_loss_api`; обёртка — `armyLossApi` в `supabase-api.js`. Публичная запись — `2026.12.21.7`.
- Документация: `docs/fauxlore.md`, `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Тесты: новый `tools/test_army_losses.sql` в транзакции с откатом — доступ, выборка только своего государства, 100 копейщиков + 50 лучников + 20 всадников + 30 маркитантов + 3 требушета, потери 6 → 3/2/1, unaffected 33, население уменьшено ровно на 6, событие `Потери армии: …`, запись журнала и истории, отказ для 165/0, чужой и замороженной армии; новый `tools/test_army_losses_ui.mjs` — проводка RPC и UI без клиентского распределения. Полный прогон `tools/test_*.mjs` — **34/34**. SQL-прогон: `test_army_losses.sql`, `test_population_losses.sql`, `test_battles.sql`, `test_battles_naval.sql`, `test_neutral_battles.sql`, `test_military_order_auto_approval.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql` — PASS. Ранее известное падение `test_exhaustion.sql` на устаревших live-данных формирования 70 остаётся вне этой правки.
- Бэкап БД перед миграциями: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T123320Z-pre-army-losses.dump`; бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261221T123605Z-pre-army-loss.py`; бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261221T123800Z-pre-army-losses.conf`.
- Релиз: `army-losses-20261221` (141 файл, 58 JS, 91 модификатор), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/army-losses-20261221`, права `755/644`, nginx переключён после `nginx -t`. В отдельном окне браузера открыта `#view=Мастерская&tab=losses`: форма показывает выбор государства, выбор армии, размер потерь и «Применить»; для Ансиенте загружена «Первая армия Ансиенте — 400 чел.», выбор армии обновил подсказку «Доступно к потерям: 400 чел.». Сервер вернул для Гемаша «Гвардия — 413 чел.» и «Тестовая еврейская армия — 350 чел., in_pending_battle=true». Кнопку «Применить» в live не нажимали, чтобы не менять игровые данные; сама операция проверена SQL-тестом с откатом. Окно пользователя не переключалось, тестовая копия окна закрыта.
- Коммит: `5030f6e` (`feat: add manual army losses to Master Workshop`).

## 2026.12.21.6 — 2026-12-21

### Нейтральные полевые армии и флотилии в автоматических сражениях

- Причина: `military_battle_contact_formations` исключал `state_id is null`, а `military_battle_sync_contacts` требовал двух государств в активной войне. Поэтому нейтральная армия 115 «Ушастая Ватага» и армия Гемаша 82 «Тестовая еврейская армия» в провинции 1226 (Негев) не создали бой. Правило AGENTS «серверный расчёт, без клиентской логики» соблюдено: исправление выполнено в SQL.
- Контакт теперь считает нейтральные боеспособные формирования отдельной стороной: `state_id is null` формирования соответствует `null` в `attacker_state_id`/`defender_state_id` боя, `state_id=0` и подписи «Нейтральные силы» у участника. Нейтральные полевые формирования враждебны государствам по умолчанию: встреча создаёт `pending` без войны; несколько нейтральных формирований выступают одной стороной, нейтралы с нейтралами бой не создают. Нейтральные гарнизоны, осады и коалиции остались вне автоматического контура.
- Роли: если нейтралы пришли первыми, они атакующие; если государство вошло в нейтральную/ничейную провинцию — государство атакующее. Если на нейтральной земле стоят армии более чем одного государства, вместе с нейтралами они переводят бой в `needs_admin`; прибытие нейтралов в бой двух государств или второго государства в бой государства с нейтралами также даёт `needs_admin`. Это та же защита от неоднозначного трёхстороннего боя, что и раньше.
- Расчёт: `military_battle_resolve_one` разрешает нейтральную сторону (`null` только с одной стороны); исход, потери, кубики, мораль и отступление считаются тем же единственным расчётом. Государство при отходе избегает и вражеских, и нейтральных формирований; нейтралы отходят в нейтральную/ничейную землю без армий государств или в доступный нейтральный порт. Нейтральные людские потери видны в отчёте, но не списываются из населения государств; население государства-участника списывается как раньше.
- API: `military_battle_report_api('report'|'list')` и `military_battle_map_api` возвращают нейтральную сторону с подписью «Нейтральные силы» и корректным `winner_side`; бой доступен государству-участнику и администратору. `army-battles-ui.js` для администратора выбирает для настроек отчёта государство-защитника, если атакующая сторона нейтральна.
- Миграции: `20261221132100_neutral_battle_contacts.sql` (контакт, расчёт, отступление, API), `20261221132200_neutral_battles_changelog.sql` (публичная запись `2026.12.21.6`); `supabase/schema.sql` обновлён с live.
- Живая инициализация: после миграции вызван `military_battle_sync_contacts(1226,'land',null,null)`; создан **бой 57**, `pending`, провинция 1226 (Негев): атакующий — «Ушастая Ватага» (формирование 115, нейтральные силы), защитник — Гемаш (формирование 82). Оба формирования заморожены, раундов ещё нет; расчёт произойдёт при смене хода. Окно пользователя не переключалось; собственная тестовая копия окна использовалась только для проверки прошлого UI-исправления.
- Тесты: новый `tools/test_neutral_battles.sql` проверяет контакт без войны, стороны/заморозку, нейтральные названия в отчёте и списке, автоматический расчёт и отсутствие списания населения нейтралов; расширен `tools/test_battles_ui_render.mjs` (администратор открывает бой через государство-защитника и видит корректное сообщение для ещё не рассчитанного боя). `test_battles.sql` и `test_battles_naval.sql` изолированы от нейтральных формирований и уже существующих боёв в тестовой транзакции. Полный прогон `tools/test_*.mjs` — 33/33. Прошли `test_battles.sql`, `test_battles_naval.sql`, `test_neutral_battles.sql`, `test_military_order_auto_approval.sql`, `test_population_losses.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql`. `test_exhaustion.sql` по-прежнему падает на live-данных формирования 70 (тест ожидает 550/44/8%/50, расчёт БД даёт 544 и другую раскладку потерь); этот тест не относится к сражениям и в этой правке не менялся.
- Бэкап БД перед нейтральной миграцией: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T112155Z-pre-neutral-battles.dump`. Публичный changelog обновлён; запись `2026.12.21.5` оставила след о прошлом UI-исправлении.
- Релиз: `neutral-battles-20261221b` (141 файл, 58 JS, 91 модификатор), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/neutral-battles-20261221b`, права `755/644`, nginx переключён после `nginx -t`; предыдущий конфиг сохранён как `/opt/fauxlore/nginx-configs/fauxlore-20261221T113000Z-pre-neutral-b-fix.conf`. В отдельном окне браузера подтверждено: бой 57 виден в списке как «Нейтральные силы — Ожидает расчёта», отчёт показывает обе стороны, а для ещё не рассчитанного боя выводится «Раунды и броски появятся после автоматического расчёта в конце хода». Окно пользователя не переключалось.
- Коммит: `3adba66` (`fix: include neutral formations in automatic battles`).

## 2026.12.21.5 — 2026-12-21

### Исправление загрузки «Военного дела» и аудит масштаба запросов

- Причина бесконечной загрузки: `military-ui.js` использовал `ui` для чтения `pendingBattleId`, но не импортировал его. `ReferenceError` возникал до `try/catch` в `renderMilitaryPanel`, а вызов `void renderMilitaryPanel(...)` не обрабатывал отклонённый promise, поэтому текст «Загружаю военное дело…» оставался навсегда. Добавлен импорт `ui`; сценарий воспроизведён и проверен в отдельном окне Chromium: вкладка открывается, «Сражения» показывает пустое состояние, ошибка в консоли исчезла.
- Нарушение «Масштаба запросов» в релизе `battles-ui-20261221`: государственная вкладка «Военное дело» вызывала глобальный `military_battle_map_api()` ради `participant_formation_ids`. Для администратора он возвращает бои всех государств, то есть государственный экран получал мировой срез и фильтровал его не в SQL. Добавлен отдельный государственно-ограниченный read-only `public.military_battle_state_api(target_state)`: выдаёт только активные (`pending`/`needs_admin`) бои выбранного государства и только `formation_id` его собственных участников; доступ проверяется по владению государством или роли администратора. Администратор при просмотре государства получает только бои этого государства, не все государства одним ответом.
- `military-ui.js` переключён с `militaryBattleMapApi()` на `militaryBattleStateApi(stateId)`. Глобальный `military_battle_map_api()` остался только у отдельного мирового слоя карты (`viewer-military-ui.js`), где он и нужен для значка на карте; выбор боя на карте открывает уже авторизованный отчёт по `battle_id`. Государственные вкладки мировой RPC больше не вызывают. Guard в `tools/test_battles_ui.mjs` проверяет это явно.
- Масштабируемость подтверждена индексами `military_battles_active_attacker_idx`, `military_battles_active_defender_idx` (частичные по активным боям) и `military_battles_defender_history_idx` для списка истории. Новый SQL-тест в `test_battles.sql` проверяет, что государственный API возвращает бой своего государства с id его формирования и не возвращает тот же бой для чужого государства.
- Остальные правила из AGENTS.md по последним изменениям соблюдены: расчёт силы, кубика, потерь, победителя и отступления остаётся только в SQL; UI суммирует только готовые отображаемые значения для подписей и ничего не решает за сервер; все государственные запросы фильтруются в SQL до возврата и ограничены (список — 100 строк); привилегированные ветки не раскрывают чужие государства в государственном API; новый код покрыт тестами и документацией. Мировой слой карты намеренно остаётся мировым эндпоинтом и не используется государственной вкладкой.
- Миграции: `20261221131800_military_battle_state_api.sql`, `20261221131900_military_battle_state_indexes.sql`, `20261221132000_military_battle_state_scope_fix_changelog.sql`; `supabase/schema.sql` обновлён с live. Публичная запись об исправлении — `2026.12.21.5`.
- Тесты: расширены `tools/test_battles.sql` (SQL-проверка государственного API) и `tools/test_battles_ui.mjs` (allowlist, обёртка, запрет глобального map-RPC в государственной вкладке, импорт `ui`); ранее добавленные UI-тесты сохранены. Полный прогон `tools/test_*.mjs` — 33/33. Прошли `test_battles.sql`, `test_battles_naval.sql`, `test_military_order_auto_approval.sql`, `test_population_losses.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql`. Повторный `test_exhaustion.sql` остановился на изменившихся live-данных формирования 70: тест ожидает 550/44/8%/50, БД после расчёта даёт 544/17/3%/−531; код истощения и его зависимости в этом исправлении не менялись, в предыдущем прогоне тест проходил. Живой браузерный сценарий пройден в отдельном окне: страница государства открывается, вкладка «Военное дело» загружает обзор, «Сражения» показывает пустое состояние, ошибка `ui is not defined` в консоли исчезла; окно пользователя не переключалось.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T110932Z-pre-battle-fix.dump`; бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261221T111017Z-pre-battle-fix.py`; бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261221T111017Z-pre-battle-fix.conf`.
- Релиз: `battles-ui-fix-20261221` (141 файл, 58 JS, 91 модификатор), `validate_release.mjs` — OK; выложен в `/opt/fauxlore/releases/battles-ui-fix-20261221`, права `755/644`, nginx переключён после `nginx -t`, мост перезапущен с `military_battle_state_api`.
- Коммит: `5cba0f4` (`fix: restore military tab and scope battle queries`).

## 2026.12.21.4 — 2026-12-21

### Сражения: карта, список, отчёт и единая история потерь

- Тип: клиентский интерфейс и небольшие серверные дополнения к нему. Механика расчёта сражений не менялась, кроме сохранения направления отступления.
- Новый модуль `army-battles-ui.js` (входит в `build_supabase_site.py`, `validate_release.mjs` и `tools/ui-sources.mjs`): короткая карточка на карте со сторонами, статусом, заморозкой, итогом и переходом; вкладка `Государство → Военное дело → Сражения`; список до 100 боёв с фильтрами «Все / Победы / Поражения», состояниями загрузки, ошибки с «Повторить» и пустого списка; полный отчёт с двумя колонками сторон, составом, командирами, отступлением, потерями по частям, журналом раундов и доступными кубиками d6. Шапка отчёта — «Победа» или «Поражение» выбранной стороны плюс имя победителя.
- Адреса: `#view=Военное дело&state=<id>&battle=<id>` для игрока и `#view=Государства&state=<id>&tab=Военное дело&battle=<id>` для администратора. `sectionFromLocation`, `renderMenu` и `renderStatesContent` сохраняют `battle` при открытии и возврате; «Показать на карте» центрирует провинцию, «← К списку сражений» возвращает к списку. Неизвестный/чужой бой показывает сообщение сервера, а не выдуманный отчёт.
- Карта: `viewer-military-ui.js` дополнительно загружает `military_battle_map_api`; `viewer-labels-ui.js` рисует отдельный тёмный значок со скрещёнными мечами, дугами цветов государств, песочными часами у ожидающего боя и знаком итога у завершённого. Значок сдвигается от центров военных фишек, подпись появляется при достаточном масштабе, зона касания на телефоне — не меньше 44 px. Участники активного боя получают угловой знак, их маршрут не рисуется. `viewer-input-ui.js` выбирает бой раньше фишки, а короткая карточка использует общий `.military-map-popover`, закрывается кнопкой и Escape.
- Заморозка в интерфейсе: `military-ui.js` и `army-formations-ui.js` показывают строку «в бою» и ссылку «Открыть бой»; сохранение названия, управление составом, движение, перемещение, разделение, слияние и перевозка недоступны до расчёта. «История потерь» у формирования остаётся доступной.
- Уведомления: миграция `20261221131600_military_battle_ui_support.sql` добавила `target_battle_id` в ответ `registration_api('notifications', …)`; `account-ui.js` ведёт такое уведомление в конкретный бой через событие `ui:open-battle`, а не только центрирует карту.
- Единая история: `army-exhaustion-ui.js` переключён с `military_exhaustion_api('history')` на `military_loss_history_api('history')`; строки истощения и сражений показываются вместе, у боевой строки есть «Открыть отчёт». Старый `military_exhaustion_api` остаётся для прогнозов и истории Истощения.
- Серверные дополнения: `20261221131500_military_battle_map_api.sql` — компактный read-only `public.military_battle_map_api()` только для авторизованных: участникам — их активные бои и завершённые на последнем расчёте хода, администратору — доступные для просмотра, с подписями сторон, выводом, провинцией и `participant_formation_ids`; гость получает пустой список без раскрытия данных. `20261221131600_military_battle_ui_support.sql` добавляет `military_battles.retreat_province_id`, сохраняет его в `military_battle_resolve_one` и отдаёт в отчёте `retreat_province_name`; без нового поля интерфейс не смог бы честно показать направление отступления. `20261221131700_military_battle_ui_changelog.sql` — публичная запись `2026.12.21.4`.
- Новые RPC `military_battle_map_api`, `military_battle_report_api` и `military_loss_history_api` добавлены в `vps-postgrest-client.js` и `ALLOWED_RPC` моста; обёртки — в `supabase-api.js`. Клиент не рассчитывает силу, победителя, потери, кубик или отступление: только форматирует и показывает готовые поля сервера.
- Документация: `docs/fauxlore.md`, `docs/battle_concept.md` (редакция 6 и честно отмеченное ограничение MVP — нет отдельной факторной разбивки постоянного вклада), `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Тесты: новый `tools/test_battles_ui.mjs` (allowlist, RPC-обёртки, карта, вкладка, отчёт, уведомления, история, заморозка), новый `tools/test_battles_ui_render.mjs` (синтетический серверный отчёт: экранирование, кубики, aria-label, действия), расширенный `test_battles.sql` (карта, `target_battle_id`, отступление и права) и обновлённый `test_exhaustion_ui.mjs`. Полный прогон `tools/test_*.mjs` — **33/33**, включая `test_ui_modules.mjs`. В транзакции с откатом прошли `test_battles.sql`, `test_battles_naval.sql`, `test_exhaustion.sql`, `test_military_order_auto_approval.sql`, `test_population_losses.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql`.
- Бэкап БД перед этим этапом: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T103745Z-pre-battle-ui.dump`; бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261221T103801Z-pre-battle-ui.py`.
- Статический релиз: `battles-ui-20261221` (141 файл, 58 JS, 91 модификатор), все модули и импорты помечены новым тегом; `tools/validate_release.mjs` — OK. Каталог выложен в `/opt/fauxlore/releases/battles-ui-20261221`, после копирования права чтения для nginx исправлены на `755/644`; nginx переключён после `nginx -t` и перезагружен, прежний конфиг — `/opt/fauxlore/nginx-configs/fauxlore-20261221T104101Z-pre-battles-ui.conf`. Production отдаёт новый тег и `army-battles-ui.js` (200), `/api/health` — 200. Код моста `vps/postgrest_bridge.py` синхронизирован с `/opt/fauxlore-auth/postgrest_bridge.py`, сервис перезапущен.
- Не проверено вручную в живом браузере с авторизованным аккаунтом: окно пользователя не переключалось; UI проверен контрактными и синтетическими render-тестами, а production — наличием новых модулей и тегов. Фактические бои сейчас отсутствуют (`military_battles=0`), поэтому визуальный значок и отчёт появятся после первого боевого контакта.
- Коммит: `ac9ff07` (`feat: add battle map, reports and unified loss history UI`).

## 2026.12.21.3 — 2026-12-21

### Серверное ядро автоматических сражений

- Тип: игровая механика и серверный расчёт; клиентский UI сражений в этот этап не входит.
- Миграции: `20261221131000_military_battle_profiles.sql`, `20261221131100_military_battle_engine.sql`, `20261221131200_military_battle_resolver.sql`, `20261221131300_military_battle_api.sql`, `20261221131400_military_battle_changelog.sql`.
- Профили: новые `military_unit_combat_profiles` (21 активный тип: пехотные и кавалерийские архетипы, полевая артиллерия, корабли, небоевые), `military_unit_matchups` (матрица четырёх боевых архетипов) и `military_battle_terrain_modifiers` (общий штраф атакующего и локальные поправки родов войск). Кулеврина, лафетное орудие и бомбарда стали полевой артиллерией; требушет, таран и осадная башня оставлены вне полевого вклада. Прежние удалённые колонки боевых характеристик не восстанавливались.
- Параметры: `military_battle_parameters` — 12 раундов, ставка потерь 0.08, урон морали 14, шаг d6 0.02 (множитель ×0.95…×1.05), шансы гибели командира 0.5% при победе, 2% при поражении, 20% при уничтожении формирования и штраф 0.5 п.п. при потере не менее половины боевых моделей.
- Контакт и заморозка: после разрешённого переноса формирования триггер `military_battle_contact_trigger` создаёт бой или добавляет подкрепление той же стороны. `military_battle_guard_formations`, `military_battle_guard_units` и `military_battle_guard_order` запрещают менять замороженных участников и создавать им новые приказы. Прежние решения по `participants @>` заменены на `military_formation_in_pending_battle` в `raid_preview` и `military_transport_api`. Статус `needs_admin` оставляет бой без авторасчёта при третьем воюющем государстве.
- Расчёт: `military_battle_resolve_one` считает до 12 раундов, готовность флота по экипажу, бонусы командиров, местность и погоду, две матрицы угроз, независимый seeded d6 каждой стороны в каждом раунде, мораль, потери и их распределение методом наибольших остатков. В журнал пишутся броски, множители, силы, мораль и потери по формированиям и типам частей. Проигравший автоматически отступает в безопасную провинцию или доступный порт; без безопасного места уничтожается. Полевая победа не захватывает провинцию.
- Командиры: после боя с раундами сервер отдельно бросает риск гибели активного командира; при гибели `military_leaders.status='dead'`, назначение снимается. Ранения и плен не добавлялись.
- Население: `resolve_military_encounters` после всех боёв хода суммирует `losses.people_lost` по государству и один раз вызывает существующий `apply_state_population_loss(state, amount, 'Сражение', null)`; распределение по провинциям осталось в одном месте. Корпуса и техника людьми не считаются; матросы и погибший десант входят в людские потери. Истощение продолжает использовать тот же механизм отдельным вызовом.
- История и API: `public.military_battle_report_api('report'|'list', …)` отдаёт read-only отчёт со всеми раундами и списком боёв государства; `public.military_loss_history_api('history', formation_id, …)` объединяет `military_exhaustion_events` и боевые строки из `military_battle_participants.losses` с `battle_id` и ссылкой на причину. Оба имени добавлены в `ALLOWED_RPC` моста. Клиентский диалог «История потерь», карта и экран отчёта ещё не переключены — это следующий UI-этап; старый `military_exhaustion_api('history')` пока сохранён для совместимости.
- Старые `military_battle_api`, `naval_battle_source_api` и `military_movement_api` остаются недоступны клиентам. Таблица `military_battles` была пуста и расширена новыми полями; прежние `participants`/`result` не используются как источник новых данных.
- Документация: `docs/fauxlore.md`, `docs/single_source_boundary.md`, `docs/battle_concept.md` (редакция 5 со статусом реализации), `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Тесты: новые `tools/test_battles.sql` (профили, артиллерия, местность, кубик, контакт, заморозка, равный бой 300/300 → защитник и 117/117, население, отступление, API отчёта/списка/истории, командир +20%, гарантированная гибель командира, копейщики против кавалерии) и `tools/test_battles_naval.sql` (40 коггов против 10: 9 раундов, 13 корпусных потерь, 390 матросов, списание населения, судьба проигравшего флота) проходят в транзакции с откатом. Также проходят `test_exhaustion.sql`, `test_military_order_auto_approval.sql`, `test_population_losses.sql`, `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql`, `test_single_source.sql`, `test_projection_sql.sql`, `test_city_mercenaries.sql` и все 31 `tools/test_*.mjs`.
- Вспомогательные `test_turn_costs_dry_run.sql` и `test_raids.sql` не запустились из-за отсутствующей `turn_test_snapshot` и неактивного формирования id39 в текущей live-БД соответственно; `supabase/test-api.sql` упал по существующему statement timeout на тяжёлом расчёте модификаторов. Эти падения не связаны с новыми объектами сражений и не скрываются.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261221T101903Z-pre-battles.dump`. Бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261221T102030Z-pre-battles.py`; `fauxlore-postgrest-bridge-production.service` перезапущен с allowlist новых API.
- Статический клиент не менялся, поэтому действующий релиз `exhaustion-20261221b` (140 файлов, 57 JS, 91 модификатор) проверен повторно и остаётся текущим; новый каталог релиза и переключение nginx не требовались.
- Публичная запись `fauxlore.changelog_entries` версии `2026.12.21.3` добавлена; в ней явно указано, что серверный расчёт включён, а карта и экран отчёта будут подключены отдельным обновлением интерфейса.
- Коммит: `ea7f49a` (`feat: implement server-side automatic battles`).

## 2026.12.21.2 — 2026-12-21

### Исправлено отображение прогноза Истощения в клиенте

- Тип: исправление интерфейса после проверки пользователем.
- Причина: серверный RPC `military_exhaustion_api` был разрешён в PostgreSQL и серверном мосте, но отсутствовал в клиентском `enabled` набора `vps-postgrest-client.js`. Клиентский `rpc()` возвращал локальную ошибку 501 «Функция ещё не проверена» без сетевого запроса; `viewer-military-ui.js` намеренно перехватывал ошибки прогноза как `null`, поэтому карта и панель маршрута оставались без процентов, а консоль была чистой.
- Исправление: `'military_exhaustion_api'` добавлен в `vps-postgrest-client.js`. Новый контрактный тест `tools/test_exhaustion_ui.mjs` проверяет одновременно клиентский allowlist, обёртку `supabase-api.js`, вызовы `formation_preview`/`route_preview`, передачу результата в подписи карты и панель маршрута, кнопки истории и серверный allowlist. Именно отсутствие такой сквозной проверки в прошлом выпуске позволило дефекту дойти до игрока.
- Все клиентские импорты и `vps/production-index.html` переведены на тег `exhaustion-20261221b`; релиз `exhaustion-20261221b` (140 файлов, 57 JS, 91 модификатор) проверен `validate_release.mjs`, выложен в `/opt/fauxlore/releases/exhaustion-20261221b`, nginx переключён после `nginx -t`; прежний конфиг сохранён как `/opt/fauxlore/nginx-configs/fauxlore-20261220T214500Z-pre-exhaustion-b.conf`.
- Проверено: все 31 `tools/test_*.mjs` проходят; прямой авторизованный запрос к production PostgREST возвращает 200 для `history`, `formation_preview` (4 596 провинций, 196 816 байт) и `route_preview`; production отдаёт новый тег, а `vps-postgrest-client.js` содержит разрешение `military_exhaustion_api`. SQL и серверный мост менять не потребовалось.
- Публичная запись `fauxlore.changelog_entries` версии `2026.12.21.2` добавлена.
- Коммит: `02f5736` (`fix: enable exhaustion forecast RPC in browser client`).

## 2026.12.21.1 — 2026-12-21

### Истощение, флотские экипажи, история потерь и цены ×3

- Тип: игровая механика, серверный расчёт и интерфейс.
- Миграции: `20261221000100_army_cost_triple.sql` (все положительные базовые цены найма и содержания `military_unit_catalog` умножены на 3, версия каталога увеличена), `20261221000200_exhaustion_mechanics.sql`.
- Сервер: новые таблицы `military_exhaustion_events` (неизменяемая история с разбивкой по частям, кораблям, причине и ставке) и колонка `military_formations.crew_current`; триггер сопровождения экипажа при обычных изменениях состава кораблей. `resolve_military_attrition` больше не заглушка: при смене хода автоматически считает сухопутное и морское Истощение, применяет целые случайные потери к пехоте и кавалерии пропорционально численности, одновременно уменьшает матросов и десант, списывает корабли после потери 70% экипажа и убивает остаток на них. Все потери государства за ход агрегируются в одно списание населения через новый внутренний `apply_state_population_loss`; публичная `state_population_loss_api` теперь делегирует ему. Заодно исправлено округление долей населения: `floor` вместо округления `numeric::bigint`, из-за которого маленькие провинции могли списывать больше заданной суммы.
- Базовые цены ×3: копейщик 60/6, сержант и пикинёр 240/24, лучник 120/18, арбалетчик 360/24, пищальник 3000/300, всадник 720/72, конный лучник 960/72, конный сержант 1440/144, рыцарь (только содержание) 144, маркитант 60/6, требушет 6000/240, кулеврина 7200/720, лафетное орудие 14400/1440, бомбарда 21600/2160, когг 3000/300, неф 12000/1200, галера 9600/960, галеас 18000/1800. Государственные, сословные, коррупционные и прочие множители не менялись.
- Формула Истощения: географическая часть (база вражеской земли +10, климат, местность, рельеф; для флота порт/берег/открытое море) действует независимо; к ней прибавляется только положительная часть истощения снабжения. Снабжение сухопутной армии: пехота и кавалерия по 1, осадные/артиллерийские части по `recruit_cost`, маркитант +1−10, развитие −5 за уровень. Флот: текущие матросы, погружённые люди с тем же правилом маркитантов, когг −100, галеас −500, неф −700, галера 0. Сезон: нечётный ход тёплый ×1, чётный холодный ×1,5; итог ограничен 100, ставка — полные десятки процента. Отрицательное снабжение не уменьшает географию; положительное может действовать самостоятельно.
- Марш: после перехода приказа в `approved` (вручную или автоматически) триггер `military_orders_apply_exhaustion` один раз считает только географическую часть по всем пройденным облагаемым провинциям, втрое слабее стоянки. Свои провинции и территории мирных государств не учитываются; мирное время облагает только земли без государства. Событие пишется в журнал, потери списываются из состава и населения.
- API: `public.military_exhaustion_api(action, formation_key, payload)` с действиями `history`, `formation_preview` (ставка стоянки по всем 4596 сухопутным или 1065 морским провинциям), `route_preview` (совокупная убыль за марш). Функция добавлена в `ALLOWED_RPC` моста `vps/postgrest_bridge.py`; клиентская обёртка `militaryExhaustionApi` — в `supabase-api.js`.
- Интерфейс: новый общий модуль `army-exhaustion-ui.js` с диалогом «История потерь» (когда, сколько людей/кораблей и по какой причине). Кнопка добавлена в строку каждого формирования в таблице «Армии и флот» (`military-ui.js`) и в карточку формирования на карте (`army-formations-ui.js`). При выборе движения `viewer-military-ui.js` запрашивает прогноз стоянки и маршрута; `viewer-labels-ui.js` рисует на каждой подходящей провинции процент потерь для стоянки, а окно маршрута показывает процент потерь за завершение марша. Стили диалога — в `retro.css`. Все импорты переведены на тег `exhaustion-20261221`; новый модуль включён в сборку и проверку релиза.
- Документация: `docs/fauxlore.md` (новый раздел «Снабжение и истощение», цены частей и флота/осады), `PROJECT_MAP.md`, `ARCHITECTURE.md`. Публичная запись `fauxlore.changelog_entries` версии `2026.12.21.1` добавлена.
- Тесты: новый `tools/test_exhaustion.sql` в транзакции с откатом проверяет цены ×3, эффективную цену, экипажи, свою/ничейную/вражескую землю, прогнозы, автоматическое сухопутное истощение и списание населения, марш через триггер `approved`, 12 морских шагов по 10% до гибели двух галер и десанта, одновременность процентов и API истории. Пройдены на живой БД он и существующий `test_population_losses.sql`; все 30 `tools/test_*.mjs` прошли после обновления модульного контракта.
- Бэкап БД перед миграциями: `/var/backups/fauxlore/fauxlore_production_candidate-20261220T212729Z-pre-exhaustion.dump`. Бэкап моста: `/var/backups/fauxlore/postgrest_bridge-20261220T212800Z-pre-exhaustion.py`. Бэкап конфига nginx: `/opt/fauxlore/nginx-configs/fauxlore-20261220T213000Z-pre-exhaustion.conf`.
- Выпуск: `exhaustion-20261221` (140 файлов, 57 JS, 91 модификатор), проверен `tools/validate_release.mjs`, выложен в `/opt/fauxlore/releases/exhaustion-20261221`; nginx переключён после `nginx -t`. Production отдаёт тег `exhaustion-20261221`, `/api/health` — 200; мост перезапущен с новым allowlist.
- Коммит: `b96d69b` (`feat: implement exhaustion attrition, fleet crews and loss history`); отметка о коммите — `2636f02`, обновление ключа кэша `retro.css` для нового диалога — `6e1b475`.

## 2026.12.20.4 — 2026-12-20

### Объединение local-20261220 с модульным production-исходником

- Тип: интеграция ветки `local-20261220` (6 коммитов на базе старой main `a66b9f7`) в актуальный модульный исходник production без отката на монолит.
- Сначала актуальный production-исходник сохранён в ветке `production-modular-20261219` коммитом `b088441` и отправлен в `origin`; он соответствует релизу `trade-import-20261219` (139 файлов). Затем `origin/local-20261220` (`8433991`) влит вручную в ветку `merge/local-20261220-modular`: конфликтующие старые монолитные `ui.js`/`viewer.js` и их версии модулей не копировались.
- Перенесены без изменений обе миграции `20261220123000_state_scope_and_modifier_cache.sql`, `20261220132000_population_losses.sql` и SQL-тесты `test_state_scope_and_modifier_cache.sql`, `test_population_losses.sql`. Они уже были применены к `fauxlore_production_candidate` до этой задачи (бэкапы `...20261220T093455Z-pre-state-scope-cache.dump` и `...20261220T102712Z-pre-population-losses.dump`) и повторно не запускались.
- `supabase/schema.sql` не копировался из старой ветки: он заменён свежим снимком `pg_dump --schema-only --no-owner` с live-БД после обеих миграций (30113 строк); в нём появились `state_permanent_modifier_cache`, `state_population_loss_api` и публичная обёртка, при этом сохранены все модульные объекты production.
- В `AGENTS.md` перенесён раздел «Масштаб запросов (КРИТИЧЕСКИ ВАЖНО)»; обновлены `ARCHITECTURE.md`, `PROJECT_MAP.md`, `docs/deployment_checklist.md`, `docs/fauxlore.md`, `docs/single_source_boundary.md`, `docs/ui_new.md` с учётом модульного `admin-ui.js` и фактических имён файлов.
- Сервер: `vps/postgrest_bridge.py` содержит оба RPC — модульный `military_city_mercenaries_api` и новый `state_population_loss_api`; `state_population_loss_api` добавлен в `vps-postgrest-client.js`, `vps/postgrest_preview.sql`, `vps/test_postgrest_permissions.sql`; в `supabase-api.js` добавлена обёртка `populationLossApi`. Ветка `local-20261220` не знала о городских наёмниках Горожан, поэтому старую версию моста с потерей этого RPC переносить было нельзя.
- Клиент: вкладка **«Потери»** для администратора и судьи и `renderAdminPopulationLosses` вручную перенесены из старого `ui.js` в модульный `admin-ui.js` (SQL-расчёт не дублируется, клиент только показывает и отправляет форму). `ui.js` и `viewer.js` остались модульными точками входа. Все импорты `supabase-api.js` в 25 клиентских модулях сведены к общему ключу `population-losses-modular-20261220`; этим же тегом обновлены все ссылки релиза, включая `vps/production-index.html`; три длинных импорта разбиты до лимита 120 символов.
- Модульный релиз `population-losses-modular-20261220` (139 файлов, 56 JS, 91 модификатор) собран из объединённого исходника, `tools/validate_release.mjs` — OK, выложен в `/opt/fauxlore/releases/population-losses-modular-20261220`. Код моста синхронизирован с `/opt/fauxlore-auth/postgrest_bridge.py`, сервис перезапущен; бэкап моста — `/var/backups/fauxlore/postgrest_bridge-20261220T193033Z-pre-modular-losses.py`. Nginx переключён после `nginx -t` на новый релиз; бэкап прежнего конфига — `/opt/fauxlore/nginx-configs/fauxlore-20261220T193033Z.conf`.
- Откат ошибочной выкладки старого монолита `population-losses-20261220`: production был возвращён на модульный `trade-import-20261219` конфигом `/opt/fauxlore/nginx-configs/fauxlore-20261220T102845Z.conf` и модульным мостом из `/var/backups/fauxlore/postgrest_bridge-20261220T102712Z.py`; конфиг ошибочной выкладки сохранён в `/var/backups/fauxlore/nginx-fauxlore-population-losses-mistaken-20261220T192330Z.conf`. После проверки на production отдаётся `viewer.js?v=population-losses-modular-20261220`, `/api/health` — 200, `admin-ui.js` содержит `renderAdminPopulationLosses` и вкладку `losses`, `docs/fauxlore.md` содержит правило потерь.
- Проверки: локально прошли все 30 `tools/test_*.mjs`, включая `test_population_losses.mjs` (переведён на чтение `admin-ui.js` и проверку единого ключа кэша `supabase-api.js` во всех модулях) и `test_ui_modules.mjs`; на live-БД через `psql` прошли `test_state_scope_and_modifier_cache.sql`, `test_population_losses.sql`, `test_runtime_contract.sql`, `test_single_source.sql`. После выкладки проверено: `military_api('snapshot',10)` для администратора возвращает 26 провинций (всего сухопутных 4596), снимок `state_population_loss_api('snapshot')` возвращает 16 государств; `data_revision` — 3697, `live_revision` — 28089.
- Ветка объединения: `merge/local-20261220-modular`; main обновляется только после проверки этим объединённым коммитом. `local-20261220` уже содержал в актуальном модульном `supabase/schema.sql` функцию `state_land_totals`, а более новые модульные версии затронутых файлов (городские наёмники, форум Стены) в ветке отсутствовали — их переносить не требовалось, их нельзя было затирать.

## 2026.12.20.3 — 2026-12-20

### Потери населения в Мастерской

- В «Мастерской» добавлена вкладка **«Потери»**: администратор выбирает любое государство, судья — только государство назначенного ему игрока. Вводится целое число жителей, после чего оно списывается из общего населения государства. Сервер распределяет потери по принадлежащим государству сухопутным провинциям пропорционально их населению методом наибольших остатков, поэтому сумма списаний точно равна введённой величине. Списать больше имеющегося населения или ноль нельзя.
- Расчёт выполняется только в SQL: `fauxlore.state_population_loss_api` использует каноническое население `state_land_totals`, блокирует государство и его провинции в одном порядке, записывает списания в `instant_modifier_events` с источником «Потери» и увеличивает `data_revision`. Клиент показывает текущее население и итог, но не считает распределение. RPC добавлен в `ALLOWED_RPC` моста, production-клиент и `supabase-api.js`.
- Общий ключ кэша импортов `supabase-api.js` обновлён до `population-losses-20261220` во всех клиентских модулях, поэтому новый экспорт не смешивается со старым закэшированным файлом. В снимок схемы дополнительно возвращена уже действовавшая функция `state_land_totals`, на которую опирается расчёт.
- Миграция `20261220132000_population_losses.sql` применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261220T102712Z-pre-population-losses.dump`; `data_revision` увеличена с 3695 до 3696. В публичной истории добавлена запись **«Потери населения»** версии `2026.12.20.3`.
- Файлы: `supabase/migrations/20261220132000_population_losses.sql`, `supabase/schema.sql`, `ui.js`, `supabase-api.js`, `vps/postgrest_bridge.py`, `vps-postgrest-client.js`, `vps/postgrest_preview.sql`, `vps/test_postgrest_permissions.sql`, `vps/production-index.html`, `viewer.js`, `wall.js`, `military-ui.js`, `garrison-ui.js`, `local-events.js`, `neutral-forces-ui.js`, `admin-rollback-ui.js`, `docs/fauxlore.md`, `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `tools/test_population_losses.sql`, `tools/test_population_losses.mjs`, `changes-updates.md`.
- Тесты: все `tools/test_*.mjs` прошли, включая новый `test_population_losses.mjs`; на копии-транзакции до применения и на live после миграции прошли `test_population_losses.sql`, `test_runtime_contract.sql`, `test_single_source.sql`, `test_state_scope_and_modifier_cache.sql`. `test_population_losses.sql` проверяет доступ судьи, распределение 10 потерь по населению 100/200/300 как 2/3/5, историю, ревизию и отказ при нуле и превышении населения.
- Выпущен релиз `population-losses-20261220` (105 файлов), `validate_release.mjs` — OK; код моста обновлён, `fauxlore-postgrest-bridge-production` перезапущен; nginx переключён после `nginx -t`; отдаваемые `index.html`, `viewer.js` и `ui.js` содержат новый тег и вкладку, `/api/health` — 200. Откат: релиз `trade-import-20261219` + `/opt/fauxlore/nginx-configs/fauxlore-20261220T102845Z.conf`, код моста — `/var/backups/fauxlore/postgrest_bridge-20261220T102712Z.py`, бэкап БД — `...-20261220T102712Z-pre-population-losses.dump`. Локальный коммит кода: `172c829`.

## 2026.12.20.2 — 2026-12-20

### Правило масштаба государственных запросов

- В `AGENTS.md` добавлен раздел «Масштаб запросов (КРИТИЧЕСКИ ВАЖНО)». Он закрепляет, что государственный RPC, снимок или проекция с `state_id`/`target_state` не могут возвращать все провинции или государства, ветка `is_admin` не расширяет срез до всего мира, полная карта не используется как промежуточный слой для вкладки государства, а агрегаты вроде `state_indicators` и постоянных модификаторов считаются один раз на запрос или ревизию, а не в цикле по каждой провинции.
- Для новых и изменённых государственных срезов обязательны проверка роста числа строк и времени от размера мира, замер на копии БД с администратором и государством с локальным модификатором, просмотр `EXPLAIN ANALYZE`/числа вызовов и guard-тест. Пример закреплённого подхода — `tools/test_state_scope_and_modifier_cache.sql` из исправления `2026.12.20.1`.
- Файлы: `AGENTS.md`, `changes-updates.md`. Миграций, изменений игровых механик, баланса и релиза нет. Локальный коммит: `de58799`.

## 2026.12.20.1 — 2026-12-20

### Быстрые вкладки государства и военный снимок без всей карты

- Вкладка военного дела государства №10 «Гесперийская Патрицианская Диктатура» падала с ошибкой «Не удалось выполнить запрос». Причина: у государства есть локальный модификатор контроля, поэтому admin-ветка `military_api('snapshot')` раскрывала `is_admin and p.kind='land'` и вызывала `effective_province_control` для всех 4 596 сухопутных провинций мира. Каждая провинция заново собирала постоянные модификаторы государства (около 31,9 КБ JSON); запрос не укладывался в таймаут моста и занимал пул PostgREST из 4 соединений, из-за чего переставали отвечать и остальные запросы к данным.
- `military_api('snapshot')` теперь возвращает только нужные провинции: собственные и оккупированные, места активных формирований, порты/морские бои и города действующих наёмных групп. Для государства №10 это 26 провинций вместо 4 596. Это не меняет правила игры: меняется только состав данных снимка.
- Добавлен кэш `state_permanent_modifier_cache`: `state_permanent_modifiers` и `state_permanent_modifiers_base` хранят собранный результат по ревизии `data_revision:live_revision` и пересчитывают его при смене ревизии. Инвалидирующие триггеры добавлены на `admin_modifier_assignments`, `admin_global_modifiers`, `character_traits`, `trait_definitions`, `local_events`, `local_event_effects`, `instant_modifier_events`, `instant_resource_modifier_events` и `permanent_modifier_definitions`. Формулы не копировались: канонические функции остаются единственным источником расчёта.
- Профилирование до исправления: один вызов `state_indicators` занимал 5,6 с, из них 4,6 с — 1 033 повторных вызова `state_permanent_modifiers_base` (всего `state_permanent_modifier_total` вызывался 412 раз). После исправления на production: `state_indicators(10)` — 0,83 с при первом вызове и 0,34 с при повторном, `military_api('snapshot',10)` — около 0,86 с для администратора и игрока. Данные до/после совпали: MD5 `state_indicators` и `state_permanent_modifiers` для государств 10 и 1 не изменился. В браузере вкладка военного дела открылась, запрос вернул 200 и 26 провинций за 1,6 с, ошибка не появилась.
- Миграция `20261220123000_state_scope_and_modifier_cache.sql` применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261220T093455Z-pre-state-scope-cache.dump`; `data_revision` увеличена с 3694 до 3695. В публичной истории добавлена запись **«Быстрые вкладки государства и военное дело»** версии `2026.12.20.1`.
- Файлы: `supabase/migrations/20261220123000_state_scope_and_modifier_cache.sql`, `supabase/schema.sql`, `tools/test_state_scope_and_modifier_cache.sql`, `docs/deployment_checklist.md`, `docs/single_source_boundary.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `changes-updates.md`.
- Тесты: на копии БД прошли `test_runtime_contract.sql`, `test_single_source.sql`, `test_resource_modifier_import.sql`, `test_slot_output.sql`, `test_trade_forecast.sql`, `test_trade_route_limit.sql`, `test_development_control.sql`, `test_cost_balance.sql`, `test_resource_balance_modifiers.sql`, `test_garrison_upkeep_wall_judge.sql`, `test_military_order_auto_approval.sql` и новый `test_state_scope_and_modifier_cache.sql`. `test_resource_balance.sql` и `test_colonization_cost_base.sql` падают одинаково на копии без миграции; это существующее расхождение тестов с текущими данными production, не с этим изменением. На production после миграции прошли `test_state_scope_and_modifier_cache.sql`, `test_runtime_contract.sql`, `test_single_source.sql`, `test_resource_balance_modifiers.sql`, `test_slot_output.sql`, `test_military_order_auto_approval.sql`, `test_trade_forecast.sql` и `test_trade_route_limit.sql`.
- Статический релиз не выпускался: изменён только SQL, поэтому production-релиз `trade-import-20261219`, projection-сервисы и nginx не пересобирались. Push в GitHub не выполнялся: `main` отстаёт от production, в репозиторий записаны затронутые объекты и журнал; полная синхронизация ветки с production остаётся отдельной задачей. Локальный коммит кода и миграции: `fc51eb9`.

## 2026.12.19.1 — 2026-12-19

### Торговые договоры: плановый импорт в прогнозе и полное исполнение поставок

- Тип: исправление серверного расчёта и пояснений торговой таблицы.
- Причина: во вкладке «Торговля» колонка «Импорт: договор / зоны» показывала только
  фактический ввоз прошлого расчётного хода (`state_trade_flows`), а «Экспорт: договор / зоны» —
  согласованные объёмы действующих договоров. Поэтому у только что принятого договора
  (на live — №57 Ансиенте ↔ «Золотая Смородина», а также №29, 30, 56) экспорт был виден,
  импорт оставался 0, а «Баланс с поставками» не учитывал ожидаемый ввоз. На момент проверки
  live календарь был 1467/16, последний расчётный ход — 1466/15; договор №57 принят в 1467/16
  и ещё не исполнялся. Дополнительно найден серверный дефект исполнения:
  `settle_trade_contracts_after_budget` брал стартовый запас из `trade_resource_surplus` →
  `state_resource_forecast.available`, где уже вычтены все согласованные договоры и доля
  «Остаётся, %». Получалось `min(requested, surplus − requested)`: на live за ход 1466/15
  государство 6 отправило 1417 Леса из 4000 согласованных (излишек 5417) и 324 Красителей
  из 800 (излишек 1124).
- Миграция `20261219120000_trade_import_forecast_and_settlement.sql`:
  `state_resource_forecast` дополнительно отдаёт `settlement_surplus` — стартовый излишек
  `max(0, производство − потребление + фактический ввоз договоров и зон прошлого хода)`;
  `available` и `zone_export` теперь считаются с плановым ввозом по действующим договорам
  (`scheduled_in`) и фактическим ввозом из зон. Добавлен `trade_settlement_surplus`, его
  использует `settle_trade_contracts_after_budget`; `state_trade_forecast.contract_import`
  стал плановым ввозом по принятым договорам (импорт из зон остаётся фактическим ввозом
  прошлого хода). Миграция `20261219130000_trade_forecast_contracts_single_source.sql`
  переводит `state_trade_forecast` на готовые `contract_import`/`contract_export` из
  `state_resource_forecast` и убирает повторный запрос по `trade_agreements` — плановый
  договорный поток считается в одном месте. `data_revision` 3678 → 3680, публичная запись в `changelog_entries`
  «Торговые договоры: поставки доходят до получателя» (версия 2026.12.19.1), `schema.sql`
  обновлён с live-дампа.
- Интерфейс: `trade-ui.js` — подсказка и заголовок колонки объясняют, что импорт по договорам
  плановый, а из зон — фактический прошлого хода; версии ассетов подняты
  `header-popovers-20261218` → `trade-import-20261219` (35 файлов, включая
  `vps/production-index.html`).
- Проверки: новый `tools/test_trade_settlement.sql` (два договора по 40% излишка подряд
  отправляются полностью; прогноз импорта получателя равен сумме ожидаемых поставок) — прошёл
  на live; обновлённые `tools/test_single_source.sql` (guard: исполнение использует
  `trade_settlement_surplus`, а не `trade_resource_surplus`; импорт берётся из
  `sf.contract_import` из `state_resource_forecast`), `tools/test_resource_balance.sql` (фактический ввоз входит в баланс и
  `settlement_surplus`, ввоз из зоны — в доступность), `tools/test_trade_forecast.sql` (сумма
  планового импорта по всем государствам равна сумме планового экспорта) — прошли. На live
  также прошли `tools/test_runtime_contract.sql`, `tools/test_trade_availability_api.sql`,
  `tools/test_trade_price.sql`, `tools/test_resource_balance_modifiers.sql`,
  `tools/test_resource_modifier_import.sql`, `tools/test_projection_sql.sql`; после второй
  миграции повторно прошли `test_single_source.sql`, `test_trade_settlement.sql`,
  `test_resource_balance.sql`, `test_trade_availability_api.sql`, `test_projection_sql.sql`,
  `test_trade_price.sql`, `test_runtime_contract.sql`, `test_trade_forecast.sql`. Все 29
  `tools/test_*.mjs` прошли локально. После миграции live-прогноз для Ансиенте показывает
  импорт Драгоценных металлов 500 (было 0), а у «Золотой Смородины» — Жемчуг 600 и Металлы
  200; сумма планового импорта и экспорта по 16 государствам совпадает (34123).
- Документация: `docs/fauxlore.md` (плановый импорт в торговой таблице и стартовый излишек
  исполнения договоров), `docs/single_source_boundary.md`, `ARCHITECTURE.md`, `PROJECT_MAP.md`
  (596 миграций), `docs/deployment_checklist.md`.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261219T191144Z-pre-trade-import-forecast.dump`
  (49.7 МБ, `pg_restore --list` — 1982 записи) и перед второй миграцией
  `/var/backups/fauxlore/fauxlore_production_candidate-20261219T192748Z-pre-trade-forecast-single-source.dump`
  (1984 записи). Обе миграции применены к live `fauxlore_production_candidate` через
  `psql --single-transaction -v ON_ERROR_STOP=1`.
- Выпуск: `trade-import-20261219` (139 файлов, 56 JS, 91 модификатор) собран
  `tools/build_vps_release.py`, проверен `tools/validate_release.mjs`, выложен в
  `/opt/fauxlore/releases/trade-import-20261219`. Nginx переключён после `nginx -t`, бэкап
  конфига `/opt/fauxlore/nginx-configs/fauxlore-20261219T192437Z.conf`, откат — релиз
  `header-popovers-20261218` и этот конфиг. Главная — 200,
  `viewer.js?v=trade-import-20261219`, `/api/health` — 200, `trade-ui.js` с новым тегом
  содержит обновлённую подсказку. Коммит не создавался.

## 2026.12.18.15 — 2026-12-18

### Поповеры шапки поверх ретро-каркаса

- Тип: исправление слоёв интерфейса; механики, расчёты, схема БД и сервер не менялись.
- Причина: `.utility-popover` находится внутри `.app-header` (`z-index:20`). В разделах
  «Стена», «Государство», «Правила и механики» и «Мастерская» показывается `#retro-shell`
  с `z-index:30`, который перекрывал открытую панель. На карте каркас скрыт, поэтому
  уведомления были видны только там. Обработчик клика срабатывал: панель получала
  `hidden=false` и `aria-expanded=true`, но оказывалась под каркасом — со стороны
  выглядело, будто нажатие ничего не делает. Та же причина затрагивала меню профиля
  и календарь в этих разделах.
- Исправление: `retro-shell.css` — в режиме `body.retro-shell-on` шапка поднята до
  `z-index:35`, выше каркаса (`30`) и ниже его всплывающих меню (`40`). На карте правило
  не действует. Обновлены версии кэша клиентских файлов на `header-popovers-20261218`
  (в `vps/production-index.html` и связанных модулях), чтобы браузеры получили
  исправленный CSS.
- Регрессия: `tools/test_retro_nav.mjs` проверяет, что в разделах каркаса эффективный
  `z-index` шапки выше `#retro-shell`. В headless Edge на настоящей странице для «Карты»,
  «Стены», «Государства», «Правил и механик» и «Мастерской» проверено, что после клика
  по колокольчику панель открыта и `elementFromPoint` в её точке попадает внутрь неё.
  Все 29 `tools/test_*.mjs` прошли локально.
- Документация: `docs/ui_new.md` (поповеры шапки поверх любого раздела), `PROJECT_MAP.md`
  (`retro-shell.css`).
- Миграций и изменений БД нет; `changelog_entries` не пополнялся (правила и баланс не
  менялись).
- Выпуск: `header-popovers-20261218` (139 файлов, 56 JS) собран `tools/build_vps_release.py`,
  проверен `tools/validate_release.mjs`, выложен в
  `/opt/fauxlore/releases/header-popovers-20261218`. Nginx переключён после `nginx -t`
  и перезагружен; бэкап конфига `/opt/fauxlore/nginx-configs/fauxlore-20261218T190006Z.conf`,
  откат — релиз `city-mercenaries-20261218c` и этот конфиг. При загрузке `scp -r` создал
  каталог с правами `700`, из-за чего nginx временно отдавал 403/500; права сразу
  исправлены на `755`/`644`, как у прошлых релизов. После этого главная,
  `retro-shell.css?v=header-popovers-20261218` и `viewer.js?v=header-popovers-20261218`
  отдаются с кодом 200; в живом CSS есть правило, в живом `index.html` — новый тег.
  Коммит не создавался.

## 2026.12.18.14 — 2026-12-18

### Отправка торгового договора с длинным маршрутом

- Тип: исправление серверной проверки схемы; игровой баланс и клиент не менялись.
- Причина: `trade_api` уже допускал до 20 провинций по маршруту и проверял игровой лимит
  через `state_trade_route_limit`, а CHECK `trade_agreements_route_province_ids_check`
  с первой версии таблицы всё ещё ограничивал массив десятью провинциями. После
  миграции `20261217160000_trade_route_limit.sql`, разрешившей государствам лимит больше
  десяти, preview проходил, но `INSERT` падал на этом CHECK. Транзакция откатывалась
  (престиж не списывался, договор и уведомление не создавались), а клиент показывал
  только временное сообщение об ошибке в общей строке состояния. Для маршрута со
  скриншота (12 провинций, лимит Ансиенте 15 по суше и 12 по морю) preview занимал
  около 13 с и возвращал `proposal_cost: 3`, а `POST my/trade-agreements` через ~6 с
  завершался ошибкой CHECK.
- Миграция `20261218233000_trade_agreement_route_limit_constraint.sql`: CHECK
  `trade_agreements_route_province_ids_check` теперь проверяет
  `cardinality(route_province_ids) between 2 and 20`. Это только структурный предел
  массива; максимальную длину по-прежнему единолично определяет
  `fauxlore.state_trade_route_limit` в `trade_api`. `supabase/schema.sql` синхронизирован,
  в `changelog_entries` добавлена публичная запись «Отправка торгового договора по
  длинному маршруту» версии `2026.12.18.14`.
- Регрессия: `tools/test_trade_route_limit.sql` теперь не только проверяет preview, но и
  в транзакции с откатом создаёт договор с 11-провинцийным маршрутом через полный
  `trade_api`, проверяет `pending`, длину сохранённого массива и новое уведомление
  получателя. До миграции тест воспроизвёл падение на CHECK, после — прошёл.
  Дополнительно на live в транзакции с откатом повторён маршрут со скриншота:
  `POST my/trade-agreements` за 5.8 с создал `pending`-договор с `proposal_cost: 3` и
  12 провинциями, начислил уведомление владельцу государства 10 и списал 3 ОП;
  после `ROLLBACK` изменений в live нет.
- Проверки: `tools/test_trade_route_limit.sql`, `tools/test_runtime_contract.sql` — прошли
  на live; `tools/test_trade_route_limit_ui.mjs`,
  `tools/test_resource_balance_projection.mjs` — прошли локально. Полный набор тестов
  не запускался: клиентские файлы и игровые расчёты не изменялись.
- Документация: `docs/fauxlore.md` (структурный предел 20 провинций),
  `docs/single_source_boundary.md` (CHECK не является источником игрового лимита),
  `docs/deployment_checklist.md`, `PROJECT_MAP.md` (594 миграции).
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261218T184137Z-pre-trade-route-constraint.dump`
  (48 МБ, проверен `pg_restore --list`). Миграция применена к live
  `fauxlore_production_candidate` через `psql --single-transaction -v ON_ERROR_STOP=1`;
  итоговый CHECK и запись истории проверены запросом к каталогу.
- Выпуск: клиентские файлы не менялись, новый статический релиз не выпускался; live
  продолжает обслуживать `city-mercenaries-20261218c`. Коммит не создавался.

## 2026.12.18.13 — 2026-12-18

### Городские наёмники Горожан

- Механика: сословие Горожан автоматически формирует и содержит свободные городские наёмные
  отряды в Городах и Столицах, а законный владелец неоккупированного города может их нанять.
  Оккупант доступа не получает. При оккупации свободные отряды расформировываются, уже
  нанятые законным владельцем остаются; при смене владельца расформировываются все.
  Отряд рождается без Полководца, полководца можно назначить после найма. Базовая партия —
  `floor(население / 15)`; состав зависит от расы и религии провинции, прибрежные города с
  доступным портом могут выставлять отдельные флотские отряды. Рекруты государства и
  население не расходуются.
- Экономика: на смене хода сословие платит себестоимость формирования и готовности свободных
  отрядов, наниматель — цену найма и равное ей содержание в ход; оба платежа нанимателя идут
  в казну Горожан. Цена — себестоимость плюс 50% с поправкой на лояльность: ниже 60% надбавка
  растёт на 2 п.п. себестоимости за пункт, выше 80% снижается на те же 2 п.п. до минимума
  +10%. Потолок содержания — половина обычного свободного дохода Горожан без платежей
  нанимателей; общая численность всех городских наёмников ограничена лимитом рекрутов
  государства. Предусмотрены автоматическое расформирование при нехватке денег и
  превышении лимита рекрутов, ручное расторжение договора, журнал платежей и запрет
  дробления/объединения таких формирований.
- Миграция `20261218220000_city_mercenaries.sql`: таблицы `city_mercenary_companies`,
  `city_mercenary_state_budget`, `city_mercenary_ledger`; функции себестоимости, цены,
  лояльности, состава, бюджета, снимка и API; триггер `city_mercenary_finish_turn_before`
  на смене хода. `military_upkeep_summary`, `state_finance_forecast_prepared`,
  `charge_army_upkeep_before_turn`, `military_actions_extra` и `public.military_api`
  встроены в новую механику без изменения legacy-рынка администраторских наёмных групп.
- Клиент: `military-ui.js` — бюджет и лояльность Горожан, списки свободных и нанятых
  городских отрядов, наём, расторжение, назначение полководца, серверные причины
  недоступности; `supabase-api.js`, `vps-postgrest-client.js`, `vps/postgrest_bridge.py` —
  новый RPC `military_city_mercenaries_api`. Документация: `docs/fauxlore.md`,
  `docs/single_source_boundary.md`, `docs/ui_new.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`.
- Миграции `20261218220000_city_mercenaries.sql` и
  `20261218223000_city_mercenary_budget_cadence.sql`: вторая пересчитывает бюджет не чаще
  чем раз в восемь ходов и обновляет лимит рекрутов дешёвым `state_recruitment` каждый ход,
  чтобы не добавлять тяжёлый финансовый прогноз ко всем 16 государствам на каждом ходе.
- Проверки: `tools/test_city_mercenaries.sql` (формула бюджета и лояльности, веса рас и
  религий, формирование, лимит рекрутов, оккупация, наём, платёж Корона → Горожане,
  содержание, неоплата); все `tools/test_*.mjs` — 29 из 29, включая новый
  `tools/test_city_mercenaries_ui.mjs`; на live прошли `test_single_source.sql`,
  `test_runtime_contract.sql`, `test_projection_sql.sql`, `test_province_preview.sql`,
  `test_cost_balance.sql`. `test_costs_dry_run.sql` завершился ожидаемым
  `INTENTIONAL_DRY_RUN_ROLLBACK`; `test_turn_costs_dry_run.sql` требует отсутствующую на
  live тестовую таблицу `turn_test_snapshot` и к этой задаче не относится.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261218T181253Z-pre-city-mercenaries.dump`.
  Обе миграции применены к `fauxlore_production_candidate` одной транзакцией каждая;
  бюджеты всех 16 государств засеяны сразу после миграции; старая запись в `changelog`
  дополнена версией `2026.12.18.13` «Городские наёмники Горожан».
- Выпуск: `city-mercenaries-20261218c` (139 файлов, 56 JS, 91 модификатор), проверен
  `tools/validate_release.mjs`, выложен в `/opt/fauxlore/releases/city-mercenaries-20261218c`.
  Перед финальной сборкой исправлена сумма расходов в обзоре военного раздела и обновлены
  версии импортов изменённых модулей (`military-ui.js` → `supabase-api.js` →
  `vps-postgrest-client.js`), чтобы браузер не использовал старые модули из кэша;
  промежуточные каталоги удалены. Nginx переключён после `nginx -t`, бэкап конфига
  `/opt/fauxlore/nginx-configs/fauxlore-20261218T182946Z.conf`; исходный конфиг для отката —
  `/opt/fauxlore/nginx-configs/fauxlore-20261218T182209Z.conf` (root `trade-route-edit-20261218`). Обновлён
  `/opt/fauxlore-auth/postgrest_bridge.py`, бэкап
  `/var/backups/fauxlore/postgrest_bridge-20261218T182135Z-pre-city-mercenaries.py`,
  `fauxlore-postgrest-bridge-production` перезапущен и активен, кэш схемы PostgREST
  перезагружен. Главная — 200, `viewer.js?v=city-mercenaries-20261218c`, цепочка импортов
  `state-ui.js → military-ui.js → supabase-api.js → vps-postgrest-client.js` отдаётся с тем же
  тегом, `/api/health` — 200;
  новый RPC для неавторизованного запроса отвечает 401 (маршрут распознан), под ролью
  `authenticated` с JWT владельца возвращает снимок государства 13.

## 2026.12.18.12 — 2026-12-18

### Торговый договор: доступные ресурсы и правка маршрута

- Причина «Доступно: 0» при верном значении в таблице торговли: `trade_availability_api`
  вызывал `trade_resource_surplus` для каждого из 19 показываемых ресурсов, а тот каждый раз
  заново считал `state_resource_forecast`. Запрос не укладывался в таймаут: агрегированный
  запрос не завершился за 90 с, один расчёт для государства 13 — 3.1 с. После ошибки
  `refreshAvailability` продолжал работать с пустым кэшем и выставлял `input.max=0`,
  поэтому браузер писал «Минимальное значение (0,01) должно быть меньше максимального (0)».
  Таблица торговли и `state_resource_forecast` для Ансиенте (state 13) давали одинаковые
  3 129,06 Соли — серверный расчёт был верным.
- Миграция `20261218210000_trade_availability_single_forecast.sql`: `trade_availability_api`
  один раз материализует `state_resource_forecast(state_value)` в CTE `forecast` и
  соединяет его со списком ресурсов; контракт ответа и грант `authenticated` сохранены.
  Замер на live: ответ API для государства 13 — 3.7 с, Соль 3129.06, Металлы 1821, Фрукты 0.
  В миграцию добавлена запись публичной истории изменений `changelog_entries`.
- `trade-proposal-ui.js`: `loadTradeAvailability` объединяет одновременные запросы одного
  государства и больше не подставляет 0 вместо ошибки: при неудаче показывается явное
  сообщение, `max` снимается, а повторный выбор ресурса запускает повторную загрузку.
  До ответа показывается «Загружаю доступное количество…». `trade-ui.js`: после успешной
  смены доли ресурса (`trade-zone-share`) сбрасывается кэш доступности этого государства.
- `trade-proposal-ui.js`, `viewer.js`, `viewer-shell.css`, `viewer-sections.css`: повторный
  клик по уже выбранной провинции убирает её и все следующие провинции из маршрута,
  пересчитывает `hasSea`/лимит и подсветку карты; на карте появилась панель маршрута с
  кнопками «Вернуться к договору» и «Отменить маршрут». Возврат сохраняет `tradeRoutePick`
  (выбранные провинции) и `tradeProposalDraft` (ресурсы, количества, золото), форма
  показывает незавершённый маршрут и кнопки «Продолжить маршрут на карте» / «Отменить
  выбор маршрута»; при продолжении карта снова подсвечивает уже выбранные провинции.
  Завершение маршрута по-прежнему выбирает город получателя и возвращает к форме.
- Документация: `docs/single_source_boundary.md` (потребитель `state_resource_forecast` —
  `trade_availability_api`), `PROJECT_MAP.md`, `docs/deployment_checklist.md`; счётчик
  миграций в карте — 591.
- Проверки: синтаксис изменённых JS; полный набор `tools/test_*.mjs` — 28 из 28 прошли,
  включая новые `tools/test_trade_route_edit_ui.mjs` и существующие
  `tools/test_trade_route_limit_ui.mjs`, `tools/test_trade_resource_balance_ui.mjs`,
  `tools/test_mobile_selection_panels.mjs`, `tools/test_ui_modules.mjs`; DOM-сценарии на
  linkedom (локально) для отмены провинции, возврата/продолжения, сохранения формы и
  доступности. На live после миграции: `tools/test_trade_availability_api.sql`,
  `tools/test_single_source.sql`, `tools/test_runtime_contract.sql` — прошли.
  Браузерный smoke на живом сайте не выполнялся: headless Edge в песочнице получает
  `spawn EPERM`; HTTP-выдача и хэши файлов нового релиза проверены через curl на VPS.
- Бэкап БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261218T145425Z-pre-trade-availability.dump`.
  Клиентский релиз `trade-route-edit-20261218` (139 файлов, 56 JS, 91 модификатор) собран,
  проверен `validate_release.mjs`, выложен в `/opt/fauxlore/releases/trade-route-edit-20261218`;
  nginx переключён с бэкапом `/opt/fauxlore/nginx-configs/fauxlore-20261218T145657Z.conf`,
  `/api/health` — 200. Коммит не создавался.

## 2026.12.18.11 — 2026-12-18

### Ускорение остальных вкладок государства: Провинции, Политика, Торговля, обзор

- Причины: для state-view строилась полная карта (`map`) ради двух полей ревизии; у preview
  провинций и политики не было серверного кэша; `state_tax_forecast`/`province_tax_lines`
  4 раза на провинцию повторяли `effective_province_control`/`effective_province_tax_efficiency`;
  trade/finance запрашивали полный `trade-overview` и `tax-forecast` даже там, где они не
  нужны; клиент «Экономики» отдельно запрашивал `tax-forecast`, а обзор — отдельно
  `indicators`, хотя они уже были в projection-ответах.
- Миграция `20261218194000_province_tax_lines_materialize_control.sql`: в `province_tax_lines`
  контроль и налоговая эффективность материализуются один раз на провинцию (раньше — на
  каждое из 4 сословий). Замер state 3: один `province_tax_lines` 518 → 216 мс,
  `state_tax_forecast` 9.3 → 5.7 с.
- Миграция `20261218195000_trade_summary_api.sql`: публичная обёртка
  `state_trade_forecast_summary_api`; снимок trade/finance теперь передаёт лёгкий
  `projection/trade-summary` вместо полного `trade-overview`, а `tax-forecast` запрашивается
  только для finance. `index.js` читает новый маршрут; trade больше не получает неиспользуемый
  `tax_forecast`.
- Миграция `20261218200000_politics_projection_indicators.sql`: `state_politics_projection`
  возвращает `indicators` из уже выполненного `state_indicators`; Python кладёт их в общий
  кэш индикаторов, поэтому обзор/политика/финансы не делают повторный тяжёлый расчёт.
- `vps/province_projection.py`: для state-view вместо полной `map` передаются только
  ревизии; `provinces` и `trade` не запрашивают `indicators`; добавлены кэши
  `cached_province_economy`, `cached_politics_projection`, `cached_trade_summary`,
  `cached_tax_forecast`; TTL всех revision-кэшей увеличен с 120 до 600 с. Preview одной
  провинции использует кэш того же state-preview.
- Клиент: `economy-ui.js` читает `tax_forecast` из finance-проекции (лишний
  `GET .../tax-forecast` удалён), `state-ui.js` в обзоре берёт `indicators` из
  politics-проекции вместо отдельного `GET .../indicators` с fallback.
- Замеры после выкладки (state 3, отдельный процесс, холодные кэши): provinces ~16.1 с,
  politics 5.4 с, trade 2.4 с, finance после politics/trade 9.6 с; warm-повтор всех вкладок —
  116–129 мс. До этих изменений (state 3): provinces 19.1 с, politics 4.8 с (при уже
  прогретых индикаторах), trade 14.7 с, finance 25 с при холодном первом запросе.
  Для state 1 после оптимизации: provinces 4.7 с, trade 1.3 с, politics ~1.8 с,
  finance после них ~5.3 с; warm — ~130 мс.
- Одиночная провинция: убраны лишние запросы `local_events`, `auth/me`, `states`, `indicators`
  из `build_province_snapshot` и вложение неиспользуемых слотов; замер провинции 2704:
  первый снимок 9.2 → 7.1 с, повторный 3.1 → 1.3 с (preview controller state кэшируется).
- Проверки: на live после миграций прошли `test_projection_sql.sql`,
  `test_province_preview.sql`, `test_single_source.sql`, `test_trade_forecast.sql`;
  JS — `test_province_projection.mjs`, `test_resource_balance_projection.mjs`,
  `test_ui_modules.mjs`, `vps/test_projection_adapter.mjs`,
  `vps/test_state_trade_worker.mjs` (с разрешением на дочерний процесс). Полный набор не
  запускался.
- Бэкапы БД: `/var/backups/fauxlore/fauxlore_production_candidate-20261218T122943Z-pre-tax-lines-performance.dump`,
  `...-20261218T123434Z-pre-trade-summary-api.dump`, `...-20261218T123838Z-pre-politics-indicators.dump`;
  кода: `/var/backups/fauxlore/projection-code-20261218T123147Z-pre-other-tabs-optimization.tar.gz`,
  `...-20261218T123503Z-pre-trade-summary-optimization.tar.gz`.
- Клиентский релиз `single-source-cleanup-20261218d` (139 файлов, 56 JS, 91 модификатор)
  собран и проверен `validate_release.mjs`, выложен в `/opt/fauxlore/releases/...d`;
  nginx переключён с бэкапом `/opt/fauxlore/nginx-configs/fauxlore-20261218T123200Z.conf`.
  Обновлены `/opt/fauxlore-auth/province_projection.py`, `rpc_preview.py` и
  `/opt/fauxlore-projection/.../index.js`; `fauxlore-rpc-production` перезапущен, `/api/health` — 200.
  Обновлены `schema.sql`, `ARCHITECTURE.md`, `PROJECT_MAP.md`, `single_source_boundary.md`
  (590 миграций). Коммит не создавался.

## 2026.12.18.10 — 2026-12-18

### Ускорение загрузки вкладок «Экономика» и «Торговля»

- Причина замедления: после переноса финансов в SQL каждый запрос `finance` заново вызывал
  `state_finance_forecast`, который повторно считал уже полученные в снимке
  `state_tax_forecast`, `state_indicators`, `state_trade_forecast_summary` и
  `military_upkeep_summary` (6–16 с на вызов). Кроме того, снимок запрашивал неиспользуемые
  `trade-duty`, `estate-tax-rates`, `resource-forecast`, `my/trade-agreements` и полный
  `projection_source_api` ради двух полей ревизии. Единственный слот проекции приводил к
  очереди и 503 при ожидании >20 с. Сервер — 2 CPU, load ~1; упирались не в CPU, а в
  повторные SQL-вызовы.
- Миграция `20261218193000_finance_forecast_reuse_inputs.sql`:
  `state_finance_forecast_prepared(target_state, tax_buckets, trade_summary, military,
  permanent_modifiers)` принимает уже полученные SQL-входы; канонический
  `state_finance_forecast(target_state)` остался самодостаточной обёрткой с прежним
  результатом (сверка state 1: old = wrapper = prepared). Добавлена
  `public.state_finance_forecast_prepared_api`; обновлён `schema.sql`.
- `vps/province_projection.py`: finance передаёт готовые входы в prepared-функцию и кэширует
  результат по state+revision (TTL 120 с); `TRADE_DETAIL_SUFFIXES` сокращены до
  `('trade-overview','tax-forecast')`; удалены неиспользуемые маршруты tax-rates/agreements;
  для trade/finance вместо полного `projection_source_api` передаются только ревизии;
  `vps/rpc_preview.py` теперь реально выводит `projection_timing` в журнал.
- Замеры после выкладки (отдельный процесс, state 1): первый finance — 7906 мс, из них
  finance_forecast 22 мс (ранее 6–16 с); первый trade — 6923 мс; повторные запросы с тёплым
  кэшем — 130–160 мс. В finance-first сценарии: indicators 1556 мс, trade_details 5186 мс,
  finance_inputs 986 мс, finance_forecast 22 мс.
- Проверки: `test_projection_sql.sql` и `test_single_source.sql` на live после миграции;
  JS `test_resource_balance_projection.mjs`, `test_province_projection.mjs`,
  `test_ui_modules.mjs`; `vps/test_state_trade_worker.mjs` (с разрешением на дочерний процесс).
  Полный набор не запускался.
- Бэкапы: БД `/var/backups/fauxlore/fauxlore_production_candidate-20261218T121708Z-pre-finance-forecast-reuse.dump`;
  кода `/var/backups/fauxlore/projection-code-20261218T121926Z-pre-finance-optimization.tar.gz`
  и `/var/backups/fauxlore/projection-code-20261218T122108Z-pre-revision-shortcut.tar.gz`.
  Обновлены `/opt/fauxlore-auth/province_projection.py` и `/opt/fauxlore-auth/rpc_preview.py`,
  `fauxlore-rpc-production` перезапущен; `/api/health` — 200. Клиентский релиз не менялся
  (`single-source-cleanup-20261218c`). Коммит не создавался.

## 2026.12.18.9 — 2026-12-18

### Последние UI-дубли убраны: база колонизации и порог повышения города

- `map-actions-ui.js`: `openColonizationDialog` стала асинхронной и получает минимальную
  ставку через `colonizationApi('modifiers')` → `gold_base` до отрисовки формы. Удалена
  локальная стартовая константа `sea ? 4800 : 2400`; при ошибке сервера показывается
  сообщение, форма не открывается. Последующий preview по-прежнему обновляет модификаторы.
- `viewer-input-ui.js`: кнопка повышения города больше не проверяет на клиенте
  `development >= 150`; для городка она доступна, а класс/развитие/лимит городов проверяет
  `fauxlore.upgrade_province_city` (пользователь увидит серверную ошибку при отказе).
- Обновлены `docs/single_source_boundary.md` (строка о серверной стоимости колонизации и
  повышении города) и `tools/test_resource_balance_projection.mjs` (guard: нет `4800/2400`,
  есть `gold_base` от сервера, нет клиентского порога 150).
- Тесты: `tools/test_ui_modules.mjs`, `tools/test_resource_balance_projection.mjs`,
  `tools/test_province_projection.mjs`, `tools/test_mobile_selection_panels.mjs`,
  `tools/test_colonization_settlement.mjs` — прошли. Полный набор не запускался.
- Релиз статики: тег `single-source-cleanup-20261218c` во всех 33 затронутых клиентских
  файлах и `vps/production-index.html`; сборка `.local/releases/single-source-cleanup-20261218c`
  (139 файлов, 56 JS, 91 модификатор) проверена `validate_release.mjs`; релиз выложен в
  `/opt/fauxlore/releases/single-source-cleanup-20261218c`, nginx переключён на него с бэкапом
  `/opt/fauxlore/nginx-configs/fauxlore-20261218T120349Z.conf` (откат — предыдущий релиз
  `single-source-cleanup-20261218b`). `/api/health` — 200, live `index.html` отдаёт тег `c`,
  live `map-actions-ui.js` содержит обращение к `gold_base`, live `viewer-input-ui.js` не
  содержит проверки `>= 150`.
- Миграций и изменений БД нет; коммит не создавался.

## 2026.12.18.8 — 2026-12-18

### Preview провинций перенесён в SQL; JS-расчёт projection удалён

- Тип: завершение переноса оставшихся JS-расчётов projection в SQL без изменения правил
  и баланса.
- Добавлены SQL-помощники `province_state_share`, `province_tax_lines`,
  `state_population_growth_factors`, `province_population_growth_rows`,
  `province_recruitment_rows` и единая функция
  `state_province_economy_preview(target_state)`, которая отдаёт production (slotLines),
  налоги, торговое влияние, прирост населения, прирост/лимит рекрутов, контроль, ценность.
  `state_tax_forecast`, `state_population_growth` и `state_recruitment` переведены на те же
  per-province помощники; на всех 16 государствах результаты совпали с прежними SQL-функциями
  (0 отличий).
- `supabase/functions/province-projection/index.js` больше не считает preview: для view
  `provinces` и для `/api/projection/province` читает готовый массив
  `projection/province-economy`. `vps/province_projection.py` наполняет этот маршрут через
  `public.state_province_economy_api` (SECURITY DEFINER-обёртка над
  `fauxlore.state_province_economy_preview`, доступна только `fauxlore_rpc`). Для одиночной
  провинции controller state выбирается по occupation/owner из `map.categories`.
- Удалены `supabase/functions/province-projection/economy.js` и `estate-demography.js`
  (`calculateProvinceEconomy`, `calculateProvinceValue`, `calculateProvinceEstateTaxes` и
  JS-демография сословий), а также устаревшие JS-тесты `test_projection_slots.mjs`,
  `test_resource_modifier_projection.mjs`, `test_livestock_population_growth.mjs`. Вместо них
  добавлен SQL-guard `tools/test_province_preview.sql` (слоты = `province_slot_output`, сумма
  налогов = `state_tax_forecast`, прирост = `state_population_growth`, рекруты =
  `state_recruitment`, обязательные поля не пусты). Обновлены
  `test_province_projection.mjs`, `test_resource_balance_projection.mjs`,
  `docs/deployment_checklist.md`, реестр и `PROJECT_MAP.md`.
- Миграция `supabase/migrations/20261218190000_province_preview_sql.sql` применена к
  `fauxlore_production_candidate` после бэкапа
  `/var/backups/fauxlore/fauxlore_production_candidate-20261218T114457Z-pre-province-preview.dump`.
- Проверки: на live прошли `test_province_preview.sql`, `test_projection_sql.sql`,
  `test_single_source.sql`, `test_trade_forecast.sql`, `test_trade_price.sql`; JS —
  `test_province_projection.mjs`, `test_resource_balance_projection.mjs`,
  `test_ui_modules.mjs`, `test_trade_route_limit_ui.mjs`,
  `test_trade_resource_balance_ui.mjs`, `vps/test_projection_adapter.mjs`. Полный набор тестов
  не запускался. Пример live: провинция 743 — production 8926, налоги 1442, value 57
  (канонические SQL-значения вместо прежних JS 10249/1731/66).
- Выложены обновлённые `/opt/fauxlore-projection/supabase/functions/province-projection/index.js`
  и `/opt/fauxlore-auth/province_projection.py`, из `/opt/fauxlore-projection` удалены
  неиспользуемые `economy.js`/`estate-demography.js`; бэкап projection-кода
  `/var/backups/fauxlore/projection-code-20261218T114606Z-pre-province-preview.tar.gz`;
  `fauxlore-rpc-production` перезапущен, `/api/health` — 200. Статический клиент не менялся,
  остаётся релиз `single-source-cleanup-20261218b`. Коммит не создавался.

## 2026.12.18.7 — 2026-12-18

### Финансовый прогноз и разбивка политики перенесены в SQL

- Тип: продолжение переноса оставшихся JS-расчётов projection в SQL без изменения игровых
  правил и баланса.
- Добавлены SQL-функции `fauxlore.state_finance_forecast(target_state)` (бюджеты сословий,
  содержание, казна, престиж, следующий остаток) и `fauxlore.state_politics_projection(target_state)`
  (estate/race/religion loyalty, influence, stability, breakdown и `system_effects`).
  `state_finance_forecast` считает только из SQL-источников (`state_tax_forecast`,
  `state_trade_forecast_summary`, `military_upkeep_summary`, договоры, колонии, казна);
  `state_politics_projection` опирается на `state_indicators` и `effective_estate_loyalties`.
- Из `supabase/functions/province-projection/` удалены `finance-projection.js`
  (`buildFinanceProjection`), `calculateStatePolitics` и JS-формулы `system_effects` в `index.js`.
  `index.js` читает готовые ответы `projection/politics` и `finance-forecast` из снимка
  projection-воркера; `vps/province_projection.py` добавляет эти данные через публичные
  SECURITY DEFINER-обёртки `public.state_finance_forecast_api` и
  `public.state_politics_projection_api` (вызов после `RESET ROLE` от `fauxlore_rpc`).
- Попутно исправлена ошибка projection в READ ONLY транзакции: `state_resource_modifier_rows`
  больше не пытается писать `state_resource_modifier_cache` при `transaction_read_only='on'`
  (из-за смены `data_revision` карта/projection получали `ReadOnlySqlTransaction`). Кэш
  модификаторов прогрет для всех 16 государств в writeable-сессии.
- Миграции: `20261218170000_finance_forecast_sql.sql`, `20261218173000_politics_projection_sql.sql`,
  `20261218180000_projection_function_grants.sql`, `20261218181000_projection_public_wrappers.sql`,
  `20261218182000_resource_modifier_cache_readonly.sql`; обновлён `supabase/schema.sql`.
  Миграции применены к `fauxlore_production_candidate` после бэкапа
  `/var/backups/fauxlore/fauxlore_production_candidate-20261218T111045Z-pre-projection-sql.dump`.
- Сверка на live: `state_finance_forecast` совпал с прежним `buildFinanceProjection` без
  отличий на государствах 1, 3, 10; `state_politics_projection` совпал с прежней
  `calculateStatePolitics` + `system_effects` без отличий по всем 16 государствам
  (с учётом `statusEffects`).
- Guard-тесты: новый `tools/test_projection_sql.sql` (полнота и арифметика финансового
  прогноза, совпадение политики с `state_indicators`/`estate_loyalties`); расширен
  `tools/test_resource_balance_projection.mjs`; обновлён `tools/test_province_projection.mjs`.
  Прошли: `tools/test_projection_sql.sql` на live; `tools/test_province_projection.mjs`,
  `tools/test_resource_balance_projection.mjs`, `tools/test_ui_modules.mjs`,
  `tools/test_projection_slots.mjs`, `tools/test_trade_route_limit_ui.mjs`,
  `tools/test_trade_resource_balance_ui.mjs`, `vps/test_projection_adapter.mjs`; ранее
  пройденные `test_trade_price.sql`, `test_single_source.sql`, `test_trade_forecast.sql`,
  `test_slot_output.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`,
  `test_runtime_contract.sql` не менялись по контракту. Полный набор тестов не запускался.
- Файлы: новые миграции, `supabase/schema.sql`, `supabase/functions/province-projection/index.js`,
  `economy.js`, удалён `finance-projection.js`, `vps/province_projection.py`,
  `tools/test_projection_sql.sql`, `tools/test_province_projection.mjs`,
  `tools/test_resource_balance_projection.mjs`, `docs/single_source_boundary.md`,
  `PROJECT_MAP.md`, `ARCHITECTURE.md`, `changes-updates.md`.
- Обновлены `/opt/fauxlore-projection` и `/opt/fauxlore-auth/province_projection.py`
  (бэкап projection-кода `/var/backups/fauxlore/projection-code-20261218T112153Z-pre-politics-finance.tar.gz`),
  `fauxlore-rpc-production` перезапущен; `/api/health` — 200. Статический клиент не менялся,
  остаётся релиз `single-source-cleanup-20261218b`. Коммит не создавался.

## 2026.12.18.6 — 2026-12-18

### Удаление оставшихся JS-дублей и guard динамической цены

- Тип: исправление единственного источника расчётов без изменения игровых правил и баланса.
- `supabase/functions/province-projection/index.js`: удалён JS-fallback налогового прогноза
  (`calculateProvinceEstateTaxes` + локальные карты статусов сословий). `taxForecast` теперь
  берётся только из готовых `buckets`/`total` ответа `state_tax_forecast_api`; при сбое RPC
  projection возвращает ошибку, а не подменяет SQL другим расчётом. Заодно убран лишний
  запрос `estate-tax-rates` из trade/finance-ветки.
- `supabase/functions/province-projection/economy.js` и `index.js`: удалены
  `calculateStateProduction` и поле `production_rows`. Потребитель таблицы «Производство»
  давно читает SQL `resource-forecast`; дубль больше не отдаётся.
- `trade-ui.js`: лимит торговой дистанции читается из готовых
  `land_trade_limit`/`sea_trade_limit` ответа `GET my/trade-agreements` вместо локальной
  формулы по Принципам; баланс ресурса торговой зоны берётся из `balance`
  `trade_zone_forecast`, а не как `local_supply - demand`.
- `economy-config-ui.js`: стоимость смены налоговой ставки и статуса группы читается из
  `rate_change_cost`/`status_change_cost` ответа SQL; локальные `×3`/`×10` и их pre-check
  удалены. `economy-ui.js` берёт готовые налоговые `buckets`/`total`, не суммируя строки
  `estates` на клиенте.
- Миграция `supabase/migrations/20261218150000_remaining_js_duplicates.sql`: `state_tax_forecast_api`
  дополнительно отдаёт готовые `buckets` и `total` (поле `estates` сохранено для
  совместимости); `estate_tax_rates_api` (GET) возвращает `rate_change_cost` и
  `status_change_cost` из `fauxlore.permanent_prestige_action_cost` (для администратора 0).
  Формулы и данные не меняются. Миграция применена к `fauxlore_production_candidate` после
  бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261218T104703Z-pre-js-cleanup.dump`.
  `data_revision` не менялся.
- Guard-тесты: новый `tools/test_trade_price.sql` — прямые проверки `trade_dynamic_price`,
  `trade_step_price`, `trade_resource_elasticity`, вызовов их в `state_trade_forecast`,
  `trade_zone_forecast`, `finish_trade_value_turn`, `clear_trade_zones_after_budget` и инварианты
  динамической цены на live-строках; расширен `tools/test_resource_balance_projection.mjs`
  (запрет JS-fallback налогов, `calculateStateProduction`/`production_rows`, локальных формул
  лимита маршрута/стоимости/баланса зоны, цены в клиенте); `tools/test_single_source.sql`
  проверяет новые поля API и `permanent_prestige_action_cost`.
- Файлы: `supabase/functions/province-projection/index.js`, `economy.js`, `trade-ui.js`,
  `economy-config-ui.js`, `economy-ui.js`, `supabase/schema.sql`, новая миграция,
  `tools/test_trade_price.sql`, `tools/test_single_source.sql`,
  `tools/test_resource_balance_projection.mjs`, `tools/test_projection_slots.mjs`,
  `tools/test_province_projection.mjs`, `vps/test_state_trade_worker.mjs`,
  `docs/single_source_boundary.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`,
  `changes-updates.md`; также тег версий клиентских модулей поднят с
  `ui-modules-20261218` на `single-source-cleanup-20261218b` (промежуточный сбор
  `single-source-cleanup-20261218` заменён после переноса длинных импортов, чтобы все
  строки клиентских модулей были не длиннее 120 символов).
- Проверки: `node --check` изменённых модулей; `tools/test_resource_balance_projection.mjs`,
  `test_province_projection.mjs`, `test_projection_slots.mjs`,
  `test_resource_modifier_projection.mjs`, `test_livestock_population_growth.mjs`,
  `test_trade_route_limit_ui.mjs`, `test_trade_resource_balance_ui.mjs`,
  `test_ui_modules.mjs`; на live после миграции прошли `test_trade_price.sql`,
  `test_single_source.sql`, `test_trade_forecast.sql`, `test_trade_route_limit.sql`,
  `test_runtime_contract.sql`, `test_slot_output.sql`, `test_resource_balance.sql`,
  `test_resource_balance_modifiers.sql`; `vps/test_state_trade_worker.mjs` переведён на
  актуальный SQL-контракт (в тестовый снимок добавлены `tax-forecast` и
  `trade_forecast.resources`) и прошёл.
- Запись в публичную историю изменений не добавлялась (правила и баланс не менялись).
  Релиз `single-source-cleanup-20261218b` (139 файлов, 56 JS, 91 модификатор) прошёл
  `tools/validate_release.mjs`; projection-файлы обновлены в `/opt/fauxlore-projection`,
  `fauxlore-rpc-production` перезапущен; nginx переключён после `nginx -t`; live отдаёт
  `viewer.js?v=single-source-cleanup-20261218b`, `trade-ui.js` с `land_trade_limit`,
  `/api/health` — 200. Откат: релиз `single-source-cleanup-20261218` + конфиг
  `/opt/fauxlore/nginx-configs/fauxlore-20261218T105934Z.conf` (крайний — релиз
  `trade-forecast-sql-20261217` + `fauxlore-20261218T105730Z.conf`) + бэкап projection
  `/var/backups/fauxlore/fauxlore-projection-20261218T105705Z-pre-js-cleanup.tar.gz`.
  Коммит не создавался.

## 2026.12.18.5 — 2026-12-18

### Второй этап разбиения: все клиентские файлы короче 1000 строк

- Тип: рефакторинг клиентского интерфейса и карты без изменения поведения, API и игровых механик.
- `ui.js` (1673 → 887 строк) разделён дальше: учётная запись, вход, профиль, анкета и
  уведомления вынесены в `account-ui.js`; `ui.js` оставлен оболочкой, меню, ретро-каркасом,
  модальными окнами, инициализацией и реестром `uiActions`. Публичные экспорты `ui.js`
  сохранены прежними.
- `viewer.js` (1208 → 650 строк после форматирования) разбит на `viewer-core.js` (объект
  состояния `viewerState` и `viewerActions`), `viewer-gl-ui.js`, `viewer-labels-ui.js`,
  `viewer-overlays-ui.js`, `viewer-draw-ui.js`, `viewer-military-ui.js`,
  `viewer-input-ui.js`, `viewer-data-ui.js` и точку входа `viewer.js`. Колбэк кадра
  `schedule` идёт через `viewerActions.draw`, который регистрирует точка входа.
- `state-ui.js` разделён на оркестратор `state-ui.js` и модули `state-dynasty-ui.js`,
  `state-panels-ui.js`, `state-modifiers-ui.js`, `state-list-ui.js`,
  `state-province-names-ui.js`. Большой блок «Власть и династия» и редактор названий
  провинций вынесены из `renderStateDetails` в отдельные функции с прежним поведением.
- `army-ui.js` разделён на `army-ui.js`, `army-formations-ui.js`, `army-siege-ui.js`,
  `army-marker-ui.js`; `admin-ui.js` — на `admin-ui.js`, `admin-modifiers-ui.js`,
  `admin-users-ui.js`; `economy-ui.js` — на `economy-ui.js` и `economy-config-ui.js`;
  `trade-ui.js` — на `trade-ui.js` и `trade-proposal-ui.js`.
- `viewer.css` (1055 строк) разбит на `viewer-base.css`, `viewer-shell.css`,
  `viewer-sections.css`; `viewer.css` оставлен точкой входа с тремя `@import` в прежнем
  порядке каскада. Содержимое CSS-правил не менялось.
- Все JS-модули интерфейса и карты отформатированы до длины строки не более 120 символов.
  После разбиения ни один клиентский файл кода (JS/CSS/Python/HTML) не превышает 1000 строк.
- Сборка: `tools/build_supabase_site.py` публикует новые модули и части CSS;
  `tools/validate_release.mjs` проверяет наличие всех модулей интерфейса, карты и частей
  `viewer.css`. `tools/test_ui_modules.mjs` проверяет графы `ui.js` и `viewer.js`, длину
  строк, достижимость и отсутствие циклов. Статические тесты читают модули через
  `tools/ui-sources.mjs`, `tools/viewer-sources.mjs`, `tools/css-sources.mjs`.
- Файлы: `ui.js`, `account-ui.js`, `viewer.js`, `viewer-core.js`, `viewer-gl-ui.js`,
  `viewer-labels-ui.js`, `viewer-overlays-ui.js`, `viewer-draw-ui.js`,
  `viewer-military-ui.js`, `viewer-input-ui.js`, `viewer-data-ui.js`,
  `viewer.css`, `viewer-base.css`, `viewer-shell.css`, `viewer-sections.css`,
  `state-ui.js`, `state-dynasty-ui.js`, `state-panels-ui.js`, `state-modifiers-ui.js`,
  `state-list-ui.js`, `state-province-names-ui.js`, `army-ui.js`, `army-formations-ui.js`,
  `army-siege-ui.js`, `army-marker-ui.js`, `admin-ui.js`, `admin-modifiers-ui.js`,
  `admin-users-ui.js`, `economy-ui.js`, `economy-config-ui.js`, `trade-ui.js`,
  `trade-proposal-ui.js`, `tools/build_supabase_site.py`, `tools/validate_release.mjs`,
  `tools/ui-sources.mjs`, `tools/viewer-sources.mjs`, `tools/css-sources.mjs`,
  `tools/test_ui_modules.mjs`, изменённые `tools/test_*.mjs`, `PROJECT_MAP.md`,
  `ARCHITECTURE.md`, `changes-updates.md`.
- Проверки: `node --check` всех модулей интерфейса и карты; jsdom-импорт и `initUI`;
  импорт `viewer.js` в jsdom (инициализация WebGL в jsdom недоступна — ожидаемая ошибка
  «требуется WebGL 2»); все 30 `tools/test_*.mjs`; `python tools/build_supabase_site.py`;
  локальный бандл `ui-modules-20261218` пересобран и прошёл `tools/validate_release.mjs` —
  139 файлов, 56 JS, 91 модификатор.
- SQL-миграции больше 1000 строк (`20261027230000_military_route_mask_validation.sql`,
  `20261028151510_military_pixel_terrain.sql`) не дробились: они уже применены и являются
  неизменяемой историей; `supabase/schema.sql` исключён по условию. Документация и данные
  (`docs/fauxlore.md`, `changes-updates.md`, `map-data/*`) — не код и не дробились.
- Миграций и изменений БД нет; запись в публичную историю изменений не добавлялась.
  Локальный бандл собран и проверен; на VPS не выкладывался, nginx не переключался;
  коммит не создавался.

## 2026.12.18.4 — 2026-12-18

### Модульный интерфейс: ui.js разбит по разделам

- Тип: рефакторинг клиентского интерфейса без изменения поведения, API и игровых механик.
- `ui.js` разбит на общее ядро `ui-core.js` и модули разделов: `economy-ui.js` (экономика),
  `trade-ui.js` (торговля), `diplomacy-ui.js` (дипломатия), `army-ui.js` (армия, гарнизоны,
  осады, набеги и военные карточки), `admin-ui.js` и `admin-map-ui.js` (Мастерская и
  редактор карты), а также `state-ui.js`, `map-ui.js` и `map-actions-ui.js` (страницы
  государства, док-панели и действия карточки провинции).
- Общее состояние и хелперы перенесены в `ui-core.js` (объект `ui`, `showStatus`, `settings`,
  проекции). Навигационные вызовы из доменных модулей в оболочку идут через `uiActions`;
  граф импортов интерфейса ацикличен. Публичные экспорты `ui.js` для `viewer.js` сохранены.
- Длинные строки отформатированы (Prettier, ширина 120; длинные шаблоны и строки разбиты на
  склеенные литералы без изменения результирующего текста). Все строки модулей интерфейса
  не длиннее 120 символов.
- Сборка и проверки: `tools/build_supabase_site.py` публикует новые модули;
  `tools/validate_release.mjs` требует их наличия. Тесты, читавшие исходник `ui.js`,
  переведены на `tools/ui-sources.mjs`; добавлен `tools/test_ui_modules.mjs` (состав
  модулей, сборка, длина строк, отсутствие циклов импортов).
- Версия ассетов в `vps/production-index.html` и импорт `ui.js` в `viewer.js` обновлены
  на `?v=ui-modules-20261218`; внутренние импорты новых модулей используют тот же тег.
- Файлы: `ui.js`, `ui-core.js`, `economy-ui.js`, `trade-ui.js`, `diplomacy-ui.js`,
  `army-ui.js`, `admin-ui.js`, `admin-map-ui.js`, `state-ui.js`, `map-ui.js`,
  `map-actions-ui.js`, `viewer.js`, `vps/production-index.html`, `tools/build_supabase_site.py`,
  `tools/validate_release.mjs`, `tools/ui-sources.mjs`, `tools/test_ui_modules.mjs`,
  изменённые `tools/test_*.mjs`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `changes-updates.md`.
- Проверки: `node --check` всех 11 модулей интерфейса; импорт и `initUI` в jsdom-стенде;
  все `tools/test_*.mjs` (30 файлов); сборка и `tools/validate_release.mjs` локального
  релиза `ui-modules-20261218` — 115 файлов, 35 JS, 91 модификатор.
- Python-тест `tools/test_site_build.py` в этом окружении не дошёл до проверок: sandbox
  запретил создать временный каталог (`WinError 5`). Локальная команда
  `python tools/build_supabase_site.py` при этом отработала успешно.
- Миграций и изменений БД нет; запись в публичную историю изменений не добавлялась
  (правила и баланс не менялись). Локальный бандл собран и проверен; на VPS не выкладывался,
  nginx не переключался. Коммит не создавался (в рабочей копии ещё нет истории Git).

## 2026.12.18.3 — 2026-12-18

### Регламент проверок без лишних циклов

- В `AGENTS.md` добавлен раздел «Проверки без лишних циклов»: точечные проверки по ходу правки, тяжёлые и полные прогоны — один раз после завершения правок; длинные проверки запускать в фоне и не дублировать; не выводить в контекст длинные логи, дампы и определения функций целиком, а сохранять их в файл и читать точечно; тяжёлые SQL-запросы выполнять на копии базы или в транзакции с откатом; перезапуск projection-сервиса, сборка релиза и переключение nginx — один раз за задачу.
- Закреплено, что при пропущенной проверке нужно честно указать это и причину, а фразу «тесты прошли» нельзя писать без перечисления, какие именно тесты прошли. Guard-тесты единственного источника нельзя удалять ради экономии.
- Файлы: `AGENTS.md`. Изменение только в правилах работы; миграций, изменений игровых механик и релиза нет.

## 2026.12.18.2 — 2026-12-18

### Реестр единственных источников и актуализация карты проекта

- В `docs/single_source_boundary.md` добавлен «Реестр единственных источников»: показатель → каноническая SQL-функция/таблица → потребители → guard-тесты. Включены производство и потребление ресурсов, `state_resource_forecast`, `state_resource_balances`, `state_trade_forecast` и `state_trade_forecast_summary`, `trade_zone_forecast`, `trade_step_price`, `state_trade_route_limit`, налоги, продовольствие и read-only preview провинции. Для динамической цены отдельного guard-теста пока нет — это отмечено явно.
- `PROJECT_MAP.md`: добавлены строки быстрого поиска для внутренней торговли/торговых зон/цен и для реестра источников; шапка теперь различает дату последней полной сверки (2026-12-12) и точечных обновлений (2026-12-18).
- `ARCHITECTURE.md`: обновлена шапка с той же формулировкой и ссылкой на реестр источников.
- Файлы: `docs/single_source_boundary.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`. Изменения только в документации; миграций, изменений игровых механик и релиза нет.

## 2026.12.18.1 — 2026-12-18

### Усиление правила единого источника и обязательного использования карты проекта

- Пункт о недопустимости дублирования расчётов в `AGENTS.md` переписан из общего принципа в обязательный порядок действий: перед изменением показателя найти его в `docs/single_source_boundary.md` и `PROJECT_MAP.md`, определить каноническую SQL-функцию/таблицу и потребителей; при обнаружении второго расчёта не исправлять и не обновлять дубль, а сообщить и устранить его; после изменения проверить поиском по репозиторию; старый тест, проверяющий дубль, не оправдывает его.
- Усилены требования к навигационной документации: перед изменением кода обязательно открыть `PROJECT_MAP.md` (для архитектурных задач — и `ARCHITECTURE.md`), а если нужного раздела нет или он устарел — обновить его в том же изменении. Обновление только счётчика миграций не считается актуализацией карты.
- Файлы: `AGENTS.md`. Изменение только в правилах работы; миграций, изменений игровых механик и релиза нет.

## 2026.12.17.4 — 2026-12-17

### Единый SQL-прогноз внутренней торговли

- Устранено дублирование расчёта: из `supabase/functions/province-projection/economy.js` удалены `calculateInternalTradeForecast`, `calculateTradeZoneForecast`, `calculateTradePrice`, `calculateTradeTargetPrice`, `distributeTradeZoneIncome` и связанные с ними константы. `province-projection/index.js` больше не считает торговые потоки, цены и доходы, а берёт готовый `overview.trade_forecast` из SQL и передаёт его клиенту.
- Добавлена `fauxlore.state_trade_forecast(state)`: `production`, `consumption`, `contract_import`, `zone_import`, `contract_export`, `zone_export`, `balance`, `available`, `keep_percent`, `base_price`, `dynamic_price`, `price_trend`, `internal_quantity`, `turnover`, `duty_income`. `balance = производство − потребление + contract_import + zone_import − contract_export − zone_export`, где импорт — фактический ввоз прошлого расчётного хода, экспорт по договорам — согласованные объёмы действующих договоров, экспорт в зоны — плановый автоэкспорт по `keep_percent` из `state_resource_forecast`. При положительном балансе `balance` совпадает с `available`. Цена считается существующей SQL-функцией `trade_step_price` через общий `trade_resource_elasticity`.
- Добавлены `fauxlore.trade_zone_forecast()` — SQL-прогноз торговых зон по последнему расчётному срезу с пересчётом цены через `trade_step_price` и долей участников по влиянию, и `fauxlore.state_trade_forecast_summary(state)` — единая сводка (`internal_income`, `estate_income_by_name`, `market_income`, `zone_income_by_estate`, `zones`). `trade_overview_api` теперь отдаёт ключ `trade_forecast`.
- `ui.js` рисует готовые строки SQL без слияния `current_resources` и `projection.resources`; колонка «Прибыль» переименована во «Внутреннюю пошлину» (это доход Казны от внутреннего потребления, а не доход от вывоза в зону), подсказка описывает формулу баланса. Исправлены жалобы Ансиенте, Рыцарей Старого Тайанора и Гемаша на нулевой/заниженный баланс при оставленных в стране ресурсах: например, у Ансиенте животноводство теперь показывает баланс 22 030 вместо 0, Соль — 2 596,72 вместо 0; у Рыцарей Лес — 5 417 вместо 2 998,62; у Гемаша Зерно — 1 013 вместо 0. У Аркаима животноводство по-прежнему вывозит 3 881 и показывает внутреннюю пошлину 4 099 G, а не прибыль от зоны.
- Миграция `20261217170000_trade_forecast_single_source.sql` применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261217T135116Z-pre-trade-forecast-sql.dump`; `data_revision` 3628 → 3629; добавлена публичная запись **«Единый торговый прогноз»** версии `2026.12.17.4` (category `fix`).
- Файлы: `supabase/migrations/20261217170000_trade_forecast_single_source.sql`, `supabase/schema.sql`, `supabase/functions/province-projection/economy.js`, `supabase/functions/province-projection/index.js`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=trade-forecast-sql-20261217`), `docs/fauxlore.md`, `docs/ui_new.md`, `docs/single_source_boundary.md`, `docs/Ресурсы и модификаторы.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `tools/test_resource_balance_projection.mjs`, `tools/test_trade_forecast.sql`, `tools/test_province_projection.mjs`.
- Тесты: все 29 `tools/test_*.mjs` прошли (включая обновлённый `test_resource_balance_projection.mjs` и `test_province_projection.mjs`); на копии базы и на live прошли `test_trade_forecast.sql`, `test_runtime_contract.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_slot_output.sql`, `test_single_source.sql`, `test_trade_route_limit.sql`.
- Выпущен релиз `trade-forecast-sql-20261217` (105 файлов), `validate_release.mjs` — OK; projection-файлы обновлены в `/opt/fauxlore-projection`, `fauxlore-rpc-production` перезапущен; nginx переключён после `nginx -t`; `/api/health` — 200. Откат: релиз `trade-range-limits-20261217` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261217T135214Z.conf`; бэкап БД до миграции — `...-20261217T135116Z-pre-trade-forecast-sql.dump`.

## 2026.12.17.3 — 2026-12-17

### Лимит торгового маршрута с модификаторами

- Исправлен выбор торгового маршрута: клиент больше не ограничивает его константой 10 провинций. `ui.js` получает от сервера `land_trade_limit` и `sea_trade_limit` для выбранного государства, использует их при добавлении провинций и показывает текущую длину к лимиту; при появлении в маршруте морской провинции переключается на морской лимит. `viewer.js` больше не обрезает отрисовку маршрута до 10 провинций.
- Добавлен единый серверный расчёт `fauxlore.state_trade_route_limit(target_state, has_sea)`: 10 + floor(сумма постоянных модификаторов `land_trade_range` или `sea_trade_range`). `trade_api` использует его и для проверки длины, и для отдачи лимитов в `GET my/trade-agreements`; `preview-route` по-прежнему возвращает вычисленный `route_limit`. Проверено на Ансиенте: действующие расчёты дают 15 провинций по суше и 12 по морю (база 10 + Соль +2 к обоим лимитам + «Содружество» +3 к сухопутному).
- Миграция `20261217160000_trade_route_limit.sql`: новая функция, замена формулы в `trade_api`, поля лимитов в ответе `GET my/trade-agreements`, увеличение `data_revision` (3627 → 3628); добавлена публичная запись **«Лимит торгового маршрута с модификаторами»** версии `2026.12.17.3` (category `fix`). Применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261217T125959Z-pre-trade-route-limit.dump`; до live проверена на копии базы.
- Файлы: `supabase/migrations/20261217160000_trade_route_limit.sql`, `supabase/schema.sql`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=trade-range-limits-20261217`), `docs/fauxlore.md`, `docs/ui_new.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, тесты `tools/test_trade_route_limit.sql`, `tools/test_trade_route_limit_ui.mjs`.
- Тесты: все 29 `tools/test_*.mjs` прошли (включая новый `test_trade_route_limit_ui.mjs`); на копии и на live прошли `tools/test_trade_route_limit.sql`, `test_runtime_contract.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_slot_output.sql`, `test_single_source.sql`.
- Выпущен релиз `trade-range-limits-20261217` (105 файлов), `validate_release.mjs` — OK; nginx переключён после `nginx -t`; проверены отданные сайтом `ui.js`, `viewer.js`, версия ассетов и `/api/health` — 200. Откат: релиз `auto-army-orders-20261217` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261217T130640Z.conf`; бэкап БД до миграции — `...-20261217T125959Z-pre-trade-route-limit.dump`.

## 2026.12.17.2 — 2026-12-17

### Автоподтверждение приказов сухопутной армии

- Добавлена серверная функция `military_order_auto_approvable(state, route)`. Приказ о передвижении сухопутной армии теперь подтверждается автоматически и сразу, если государство не участвует в активной войне и ни одна провинция маршрута (включая исходную и конечную) не принадлежит и не оккупирована другим государством, не содержит чужой активной сухопутной армии, чужого форта/крепости или ожидающего приказа чужой сухопутной армии текущего хода. Нейтральные провинции без чужих сил, приказов и укреплений допустимы.
- `military_order_api` при выполнении условий сразу перемещает формирование, переводит заказ в `approved`, заполняет `reviewed_by`/`reviewed_at` и возвращает `status: approved`, `auto_approved: true`. Иначе приказ остаётся `pending` и уходит администратору, как раньше. Preview сообщает `auto_approve` для отображения в интерфейсе. Отправка приказов и административные действия с ними сериализованы advisory-блокировкой, чтобы одновременные приказы не обходили проверки.
- Автоподтверждение относится только к сухопутным армиям; приказы флотилий по-прежнему ожидают подтверждения администратора. Городские стены и гарнизоны без форта или крепости не считаются фортами/крепостями для этой проверки; нейтральный форт/крепость считается чужим укреплением и блокирует автоподтверждение.
- Интерфейс движения показывает, будет ли приказ подтверждён автоматически, и после отправки сообщает о мгновенном перемещении либо об ожидании администратора. Для флотилий отображается ручной порядок.
- Миграция `20261217143000_auto_approve_land_army_orders.sql` применена после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261217T105424Z-pre-auto-army-orders.dump`; `data_revision` увеличена до 3626, добавлена публичная запись **«Автоподтверждение приказов армии»** версии `2026.12.17.2`.
- Файлы: `supabase/migrations/20261217143000_auto_approve_land_army_orders.sql`, `supabase/schema.sql`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=auto-army-orders-20261217`), `docs/fauxlore.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, тесты `tools/test_military_order_auto_approval.sql`, `tools/test_military_order_auto_ui.mjs`.
- Тесты: все `tools/test_*.mjs` прошли; на live прошли `test_military_order_auto_approval.sql` (все условия автоподтверждения и ручной путь при войне), `test_runtime_contract.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_slot_output.sql`, `test_single_source.sql`.
- Выпущен релиз `auto-army-orders-20261217` (105 файлов); nginx переключён после `nginx -t`, проверены отданные `ui.js` и версии ассетов, `/api/health` — 200. Откат: релиз `resource-modifiers-20261217` + `/opt/fauxlore/nginx-configs/fauxlore-20261217T105720Z.conf`.

## 2026.12.17.1 — 2026-12-17

### Ресурсные модификаторы в проекции и импорт в торговле

- Исправлена JS-проекция провинций: `provincePermanentModifier` применял только административные постоянные модификаторы и пропускал ресурсные. Теперь учитываются ресурсные модификаторы дефицита/профицита, а также trait- и глобальные административные модификаторы (`admin_global`); поддерживаются область `Ресурс:<название>` и привязка к торговой зоне. Это восстанавливает отображение бонусов/штрафов ресурсов к производству, торговому влиянию и приросту населения в таблицах провинций и прогнозах.
- Проверен серверный расчёт: `state_resource_balances` и `state_resource_modifier_rows` уже включают фактические импорт и экспорт последнего расчётного хода (импорт из договоров и торговых зон), а не только собственное производство. Добавлена проверка, что при импорте, меняющем статус ресурса, формируются модификаторы именно фактического статуса.
- В таблице «Торговля» убрана клиентская перезапись баланса как «производство − потребление»: таблица использует серверный прогнозный `balance`, который уже включает импорт и экспорт по действующим договорам и торговым зонам; фильтр «Только дефицит» также использует этот баланс. Заголовок и подсказка обновлены. Ранее интерфейс перезаписывал серверный прогнозный баланс, из-за чего импорт не был виден; новая формула на клиенте не дублируется.
- Миграция `20261217130000_resource_modifier_feedback.sql`: увеличена `data_revision` (3624 → 3625), очищен `state_resource_modifier_cache`, добавлена публичная запись **«Ресурсные модификаторы и импорт в торговле»** версии `2026.12.17.1`. Миграция применена после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261217T102400Z-pre-resource-modifiers.dump`.
- Файлы: `supabase/functions/province-projection/economy.js`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=resource-modifiers-20261217`), `supabase/migrations/20261217130000_resource_modifier_feedback.sql`, `docs/Ресурсы и модификаторы.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, тесты `tools/test_resource_modifier_projection.mjs`, `tools/test_resource_modifier_import.sql`, `tools/test_trade_resource_balance_ui.mjs`.
- Тесты: все `tools/test_*.mjs` прошли, включая новые `test_resource_modifier_projection.mjs` и `test_trade_resource_balance_ui.mjs`; на live прошли `test_resource_modifier_import.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_runtime_contract.sql`, `test_slot_output.sql`, `test_single_source.sql`.
- Выпущен релиз `resource-modifiers-20261217` (105 файлов); projection-файл обновлён с перезапуском `fauxlore-rpc-production`, nginx переключён после `nginx -t`. Откат: релиз `cost-balance-20261216` + `/opt/fauxlore/nginx-configs/fauxlore-20261217T103045Z.conf`. Проверены отданные сайтом `ui.js` и версии ассетов, `/api/health` — 200.

## 2026.12.16.5 — 2026-12-16

### Удвоение базового лимита развития и базовых затрат

- Базовый лимит развития государства увеличен с 1000 до 2000: изменено значение по умолчанию `state_profiles.development_limit` и удвоены базовые значения у всех существующих государств. Лимит с модификаторами и расчёт перегруза остались прежними по формуле.
- В `military_unit_catalog` вдвое увеличены базовые `hire_cost` и `upkeep` у всех 21 юнитов, включая флот, артиллерию, осадные орудия, а также ополченческих юнитов. Это автоматически удваивает обычное содержание армий, флотов, ополчения и гарнизонных войск, рассчитанное из каталога.
- Содержание фортов и крепостей (уровни I–IV) увеличено с 200/400/600/800 до 400/800/1200/1600 G за ход; компенсация бесплатного форта III уровня столицы увеличена с 600 до 1200 G, чтобы столичные укрепления остались бесплатными. Базовое содержание порта увеличено с 400 до 800 G за ход (в `port_upkeep` и в снимке военного API). Городские стены и стоимость строительства не менялись.
- Стоимость колонизации увеличена с 1200/2400 до 2400/4800 G (суша/море), содержание колонии — с 1000 до 2000 G за ход (в списании при смене хода и в снимке колоний). Клиентский фолбэк минимальной ставки и фолбэк finance-projection также обновлены.
- Проверено, что преступность и коррупция влияют на стоимость колонизации и содержание колоний: и запуск/предпросмотр миссии, и списание/снимок содержания умножаются на `state_cost_multiplier` (`1 + преступность + коррупция`). Это закреплено существующей проверкой `test_colonization_cost_base.sql` и новой `test_cost_balance.sql`, которая дополнительно меняет преступность/коррупцию у государства с активной колонией.
- Файлы: миграция `20261216140000_cost_balance.sql`, `supabase/schema.sql`, `ui.js`, `supabase/functions/province-projection/finance-projection.js`, `vps/production-index.html` (версии `?v=cost-balance-20261216`), `docs/fauxlore.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, тесты `tools/test_cost_balance.sql`, `tools/test_costs_dry_run.sql`, `tools/test_garrison_upkeep_wall_judge.sql`, `tools/test_colonization_cost_base.sql`, `tools/test_turn_costs_dry_run.sql`.
- Тесты: все `tools/test_*.mjs` прошли; SQL-проверки `test_runtime_contract`, `test_slot_output`, `test_resource_balance`, `test_resource_balance_modifiers`, `test_development_control`, `test_cost_balance`, `test_single_source`, `test_garrison_upkeep_wall_judge`, `test_colonization_cost_base` прошли; `test_costs_dry_run` дошёл до намеренного отката после проверки цен.
- Миграция применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261216T104944Z-pre-cost-balance.dump`; запись в публичной истории изменений: **«Базовый лимит и затраты удвоены»**, версия `2026.12.16.5`.
- Выпущен релиз `cost-balance-20261216` (105 файлов); projection-файл обновлён в `/opt/fauxlore-projection` с перезапуском `fauxlore-rpc-production`. nginx переключён после `nginx -t`; откат: `development-control-20261216` + `/opt/fauxlore/nginx-configs/fauxlore-20261216T105906Z.conf`. Проверено по отданным сайтом `ui.js`/`production-index.html` и `/api/health`.

## 2026.12.16.4 — 2026-12-16

### Лимит развития: потолок контроля вместо штрафа к коррупции

- Перегруз лимита развития больше не повышает коррупцию и не влияет на стабильность или преступность напрямую. Вклад перегруза убран из расчёта шага коррупции; коэффициенты `overloadCorruptionPerRatio` и `overloadCorruptionCapPP` удалены из конфигурации и интерфейса.
- Введён потолок контроля (КМ) с учётом перегруза. Сравнение идёт по уже существующей взвешенной нагрузке на управление (`Поселение — 0,5`, `Городок — 0,75`, `Город — 1`, `Колония` и `Столица — 0`), а не по простой сумме развития. Для периферийной провинции `Потолок КМ = Потолок типа × max(0,25, 1 / (1 + r))`, где `r` — доля перегруза. Столица и Город защищают себя и соседние сухопутные земли своего государства, Городок — только себя.
- Действующий контроль = `min(Текущий контроль, Потолок КМ)`. Он теперь используется во всех расчётах: производстве, налогах, рекрутах, ополчении и других; ранее потолок типа применялся только к производству. Для провинции добавлены отдельные серверные функции текущего контроля и потолка КМ; в карте, карточке и таблице провинций отдаются согласованные значения.
- В интерфейсе карточка провинции показывает «Текущий контроль» и «Потолок КМ», таблица — действующий контроль; в «Состоянии государства» «Нагрузка на управление» показывает взвешенную нагрузку и перегруз, а в причинах изменения состояния убран вклад перегруза в коррупцию.
- Файлы: миграция `20261216123000_development_control_ceiling.sql`, `supabase/schema.sql`, `supabase/functions/province-projection/economy.js`, `supabase/functions/province-projection/index.js`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=development-control-20261216`), `docs/fauxlore.md`, `docs/ui_new.md`, `docs/deployment_checklist.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `tools/test_development_control.sql`, обновлённые `tools/test_projection_slots.mjs` и `tools/test_province_projection.mjs`.
- Тесты: все `tools/test_*.mjs` прошли; SQL-проверки `test_runtime_contract.sql`, `test_slot_output.sql`, `test_resource_balance_modifiers.sql`, `test_resource_balance.sql`, `test_single_source.sql` и новый `test_development_control.sql` прошли. `test_costs_dry_run.sql` дошёл до намеренного отката без ошибок проверок.
- Миграция применена к `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261216T091114Z-pre-development-control.dump`; запись в публичной истории изменений: **«Контроль и перегруз развития»**, версия `2026.12.16.4`.
- Выпущен релиз `development-control-20261216` (105 файлов); projection-файлы обновлены в `/opt/fauxlore-projection` с перезапуском `fauxlore-rpc-production`. nginx переключён после `nginx -t`; откат: `state-admin-select-20261216` + `/opt/fauxlore/nginx-configs/fauxlore-20261216T095259Z.conf`. Проверено по отданным сайтом `viewer.js`/`ui.js` и `/api/health`.

## 2026.12.16.3 — 2026-12-16

### Администратор: выбор государства только из бокового списка

- В разделе «Государство» убран отдельный список государств и кнопка возврата «← Все государства» внутри карточки. Администратор выбирает просматриваемое государство только в раскрывающемся списке в верхней части бокового меню.
- При открытии раздела «Государство» администратор сразу видит государство из бокового списка (по умолчанию — первое) и вкладку «Статистика»; верхняя кнопка «Государство» всегда открывает «Статистику» выбранного государства. При смене государства в боковом списке сохраняется текущий открытый подраздел. Выбор государства синхронизируется с содержимым страницы, а список бокового меню обновляется после создания NPC-государства.
- Создание NPC-государства сохранено: кнопка «Создать NPC государство» перенесена в карточку государства, форма открывается в том же разделе с кнопкой «← Назад к государству». Если государств ещё нет, сразу показывается форма создания.
- Маршрут `#view=Государства&state=…&tab=…` сохранён; файлы: `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=state-admin-select-20261216`), `docs/ui_new.md`, `tools/test_state_admin_selection.mjs`. Миграций и изменений БД нет.
- Тесты: все `tools/test_*.mjs` прошли, включая новый `test_state_admin_selection.mjs`; `tools/validate_release.mjs .local/releases/state-admin-select-20261216` — OK.
- Выпущен релиз `state-admin-select-20261216` (105 файлов), nginx переключён после `nginx -t`; откат: `wall-verdict-drafts-20261216` + `/opt/fauxlore/nginx-configs/fauxlore-20261216T072447Z.conf`. Проверено по отданному сайтом `ui.js`: список государств и старые кнопки отсутствуют, новый выбор работает.

## 2026.12.16.2 — 2026-12-16

### Вердикт по посту: государство автора и черновики

- Вердикт теперь всегда выносится государству, написавшему пост. `wall_api` в ответе списка отдаёт `state_id` поста; `can_verdict` выставляется только для поста с государством: администратору — всегда, судье — если он назначен автору и `judge_can_review` подтверждает доступ к этому государству. Действие `verdict` берёт государство из поста и больше не использует переданный `state_id`; пост без государства вердикт не получает. Старый `wall_verdict_many` оставлен как совместимая обёртка, которая тоже выносит вердикт государству автора поста; существующие права на неё сохранены.
- Добавлены черновики вердикта: таблица `fauxlore.wall_verdict_drafts` (ключ — пост и учётная запись), действия `wall_api`: `get_verdict_draft` и `save_verdict_draft`. Права те же, что у вердикта: администратор или назначенный судья; черновик хранит текст, расходы и добавленные модификаторы и удаляется после публикации вердикта.
- Окно «Вынести вердикт» больше не предлагает выбирать государства: показывается карточка государства-автора поста. Добавлены кнопки «Сохранить черновик» и «Опубликовать вердикт»; при повторном открытии черновик загружается вместе с модификаторами. Модификаторы сохраняются как состояние строк (выбранный эффект, значение, область, объект, срок).
- Строка модификатора больше не сдвигается при поиске: у полей фиксированные ширины, выпадающие списки и поля занимают ширину своей ячейки, форма расширена до 760 px. Миграция `20261216100000_wall_verdict_state_drafts.sql` применена к live после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261216T071309Z-pre-wall-verdict.dump`, предварительно проверена на копии базы. В `changelog_entries` добавлена запись «Вердикт по посту и черновики».
- Документация: `docs/fauxlore.md` (правило о государстве-адресате и черновике), `docs/ui_new.md` (окно вердикта и стабильная строка модификатора), `PROJECT_MAP.md` и `ARCHITECTURE.md` (573 миграции).
- Файлы: `supabase/migrations/20261216100000_wall_verdict_state_drafts.sql`, `supabase/schema.sql`, `wall.js`, `viewer.css`, `ui.js`, `viewer.js`, `vps/production-index.html`, `docs/fauxlore.md`, `docs/ui_new.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, `tools/test_wall_verdict_state.sql`, `tools/test_wall_verdict_drafts.mjs`.
- Тесты: все `tools/test_*.mjs` прошли; `tools/test_wall_verdict_state.sql` прошёл на копии базы и на live, `tools/test_garrison_upkeep_wall_judge.sql` — на копии базы; `tools/validate_release.mjs` — OK.
- Выпущен релиз `wall-verdict-drafts-20261216` (105 файлов), nginx переключён после `nginx -t`; откат: `wall-empty-topic-20261216` + `/opt/fauxlore/nginx-configs/fauxlore-20261216T071346Z.conf`. Проверено по отданным сайтом `wall.js` и `ui.js`: новая логика вердикта на месте.

## 2026.12.16.1 — 2026-12-16

### Стена: открываются темы без постов

- Тема без постов не открывалась: в шаблоне пустой ленты осталась ссылка на удалённую переменную `filter` (`${filter==='all'?...}`), из-за чего отрисовка пустой темы падала с `ReferenceError`, а клик по теме с «Постов пока нет» ничего не менял. В результате игрок не мог открыть свою пустую тему и опубликовать первый пост.
- Теперь пустая тема открывается: в собственной теме показывается «Постов пока нет — напишите первый.», в остальных — «Постов пока нет.». Форма публикации, как и раньше, доступна в теме своего государства или в теме «Администратор» у администратора.
- Файлы: `wall.js`, `ui.js`, `viewer.js`, `vps/production-index.html` (версии `?v=` обновлены на `wall-empty-topic-20261216`), `tools/test_wall_forum.mjs` (регрессионные проверки на отсутствие ссылки на `filter` и на подсказку пустой темы). Миграций и изменений БД нет.
- Тесты: все `tools/test_*.mjs` прошли; `tools/validate_release.mjs .local/releases/wall-empty-topic-20261216` — OK.
- Выпущен релиз `wall-empty-topic-20261216` (105 файлов), nginx переключён после `nginx -t`; откат: `economy-model-20261214` + `/opt/fauxlore/nginx-configs/fauxlore-20261216T065852Z.conf`. Проверено по отданным сайтом `wall.js`: новая подсказка на месте, ссылки на `filter` нет.

## 2026.12.14.5 — 2026-12-14

### Новая модель производства и потребления ресурсов

- Выпуск ресурса в ячейке теперь считается как `T × население × (доля ячейки / сумма долей ячеек провинции) × множители`; прежний коэффициент ресурса на количество больше не влияет, а число ячеек определяет только состав и доли товаров. Множители сохранены: контроль с потолком типа провинции, развитие, положение рас и религий, принципы и постоянные модификаторы, оккупация, климат, рельеф, местность и почва. В конфигурацию экономики добавлен `productionBase` (текущее значение 1,88, подобрано симуляцией на живой базе под глобальное покрытие около 1,10).
- Потребление переведено на единую корзину: `население × доля ресурса`, сумма долей равна 1 на жителя. Доли заданы по потенциалу всей карты: зерно 0,2836; морепродукты 0,2178; животноводство 0,1843; фрукты 0,1312; лес 0,0886; металлы 0,0270; соль 0,0193; хлопок 0,0083; красители 0,0082; селитра 0,0058; драгоценные металлы 0,0043; жемчуг 0,0041; кофе 0,0033; сахар 0,0031; мех 0,0029; эфемера 0,0028; чай 0,0027; шёлк 0,0021; табак 0,0006. Деление на 10 убрано в балансах, прогнозе и торговых зонах; общий расчёт вынесен в `state_resource_consumption`.
- Статусы и эффекты стали относительными и плавными. Дефицит — покрытие (выпуск + импорт − экспорт) / потребление ниже 50%; профицит — 150% и выше. Значение эффекта из справочника умножается на глубину и значимость: дефицит — `min(1, max(0, (0,5 − Q) / 0,5))`, профицит — `min(1, max(0, (Q − 1,5) / 0,5))`, значимость — `min(1, P_r / (0,05 × ΣP))`; для единиц «ур.», «провинции», «ОП/ход» итог округляется до целого, иначе до 6 знаков. Сохранение констант экономики сбрасывает кэш ресурсных модификаторов.
- Преступность в производстве учитывается вполсилы: множитель `(1 − преступность / 2)` вместо `(1 − преступность)`. Шаги роста: еда 0/+1/+2/+3 вместо 0/+1/+2/+4/+6, итоговый шаг −1…+3 п.п. вместо −1…+6.
- Принципы: Работорговля +100% → +50%, Крепостничество +50% → +35%, Корсарство −20% → −10%; у Гильдий и Адмиралтейства удалён +10% к потреблению. Те же значения исправлены в JS-проекции.
- Клиент: `economy.js` считает выпуск и потребление по новой формуле; в админ-панели «Константы» вместо коэффициента производства ресурса показывается базовый выпуск на жителя и доли потребления, шаг поля потребления — 0,0001.
- Миграция `20261214230000_production_consumption_model.sql`: применена к live после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261214T204508Z-pre-economy-model.dump`, `data_revision` увеличен, кэш очищен, в `changelog_entries` добавлена запись «Новая модель производства и потребления»; проверена на полной копии базы.
- Projection-код выложен в `/opt/fauxlore-projection` (бэкап `/var/backups/fauxlore/projection-economy-20261214/economy.js`), сервис `fauxlore-rpc-production` перезапущен.
- Выпущен релиз `economy-model-20261214` (105 файлов, validate OK), nginx переключён после `nginx -t`; предыдущий релиз `p0-economy2-20261214`, конфиг для отката `/opt/fauxlore/nginx-configs/fauxlore-20261214T204647Z.conf`.
- Файлы: `supabase/migrations/20261214230000_production_consumption_model.sql`, `supabase/schema.sql`, `supabase/functions/province-projection/economy.js`, `ui.js`, `viewer.js`, `vps/production-index.html`, `docs/fauxlore.md`, `docs/Ресурсы и модификаторы.md`, `PROJECT_MAP.md`, `ARCHITECTURE.md`, тесты `tools/test_projection_slots.mjs`, `tools/test_resource_balance.sql`, `tools/test_resource_balance_modifiers.sql`, `tools/test_slot_output.sql`.
- Тесты: все `tools/test_*.mjs` прошли; на полной копии базы прошли все пять SQL-тестов (`test_slot_output.sql`, `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_single_source.sql`, `test_runtime_contract.sql`), на live — первые два контрактных и проверка ресурсных модификаторов (`test_slot_output.sql`, `test_single_source.sql`, `test_runtime_contract.sql`, `test_resource_balance_modifiers.sql`). После миграции live-показатели: выпуск 1 140 191, потребление 1 040 216, дефицитных пар 202 (из 304), покрытие 1,096.

## 2026.12.14.4 — 2026-12-14

### P0 экономики: торговля в балансе, бонусы без двойного счёта, эффективный контроль

- Статусы дефицита/профицита и баланс ресурсов теперь учитывают фактический импорт и экспорт последнего расчётного хода (`state_trade_flows` по `trade_state_resource_turns`, который строится по `trade_settlements` и `trade_market_settlements`). Доступность для новых договоров учитывает фактический ввоз и по-прежнему резервирует действующие договоры. Запрос `/resource-forecast` (вкладка «Производство») отдаёт импорт, экспорт, разбивку договор/зона и торговый баланс; колонки «Импорт» и «Экспорт» больше не пустые.
- Убран двойной учёт производственных бонусов: все бонусы принципов, структур и рас уже были в `permanent_modifier_definitions`/`state_permanent_modifier_total`, а `province_production_bonus` добавлял их повторно и применял расовый бонус ко всем ячейкам провинции. Вызов удалён из `province_slot_output` и `province_slot_output_base`, функция `province_production_bonus` удалена. Теперь Крепостничество +50%, Работорговля +100%, Корсарство −20%, Ленное право +10%, Гильдии/Консорциум +20% только в городах и столице, дварфы +20% на Металлы/Драгоценные металлы, полуэльфы +300% на Эфемеру — ровно как в правилах. Это заметно снижает производство в затронутых государствах.
- Эффективный контроль: проекция возвращает `productionControl` (минимум из эффективного контроля и потолка класса) и `controlCap`; карта отдаёт `control_cap` и `base_production_control`. Карточка провинции и таблица «Провинции» показывают контроль, который реально используется в производстве (поселение 60%, городок 80%, город и столица 100%); колонка «КМ, %» переименована в «Контроль, %».
- Исправлено устаревшее правило о колонии: после успешной миссии провинция сразу становится Поселением (а не через четыре хода).
- Миграции: `20261214190000_resource_balance_trade_flows.sql`, `20261214191000_production_bonus_single_source.sql`; применены после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261214T165344Z-pre-p0.dump`, `data_revision` увеличен, кэш ресурсных модификаторов очищен. Projection-код выложен в `/opt/fauxlore-projection` (бэкап `/var/backups/fauxlore/projection-p0-20261214/`), сервис `fauxlore-rpc-production` перезапущен.
- Файлы: `supabase/schema.sql`, `supabase/functions/province-projection/economy.js`, `index.js`, `ui.js`, `viewer.js`, `vps/production-index.html`, `docs/fauxlore.md`, `docs/ui_new.md`, тесты `tools/test_resource_balance.sql`, `test_slot_output.sql`, `test_runtime_contract.sql`, `test_projection_slots.mjs`, `test_province_projection.mjs`.
- Тесты: все `tools/test_*.mjs` (Node) прошли, `test_site_build.py` — OK; SQL `test_resource_balance.sql`, `test_resource_balance_modifiers.sql`, `test_slot_output.sql`, `test_single_source.sql`, `test_runtime_contract.sql` прошли. В `test_runtime_contract.sql` проверка делегирования доступности сокращена до одного эталонного государства: прежний перекрёстный запрос повторял расчёт по всем 16 государствам и 19 ресурсам более 300 раз и работал слишком долго.
- Публичная история: добавлены записи `2026.12.14.4` «Баланс ресурсов учитывает торговлю» и «Производственные бонусы без двойного счёта».
- Выпущен релиз `p0-economy2-20261214` (105 файлов; первый сбор `p0-economy-20261214` заменён после добавления эффективного контроля в начальную таблицу провинций), nginx переключён после `nginx -t`. Откат: `p0-economy-20261214` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261214T170804Z.conf`; крайний откат до P0 — `mobile-selection-20261214` + `/opt/fauxlore/nginx-configs/fauxlore-20261214T170623Z.conf`.

## 2026.12.14.3 — 2026-12-14

### Мобильная карточка провинции: без наложения форм и под шапкой

- Наложение при «Разграбить»: в карточке могли одновременно висеть несколько встроенных форм — «Набег», «Завоевание», «Колонизация» — каждая удаляла только себя, а сетка отводит им одну ячейку. Теперь перед открытием любой формы удаляются все прежние (`clearSelectionInlines`), а при смене провинции закрываются набег и завоевание.
- Карточка уходила под верхнюю панель: на узком экране её поднимали над масштабной линейкой (`bottom = innerHeight - scale.top + 8`), но высота не пересчитывалась. Теперь `layoutPanels` задаёт `max-height` от фактического низа карточки и низа шапки; шапка карточки закреплена (`position:sticky`), при выборе новой провинции прокрутка сбрасывается, поэтому название и крестик всегда видны.
- Карточка со встроенной формой больше не прокручивается целиком (`overflow:hidden` в ретро-теме): прокручиваются её колонки-панели, шапка остаётся на месте. Пересчёт раскладки также запускается при изменении высоты шапки.
- Файлы: `ui.js`, `viewer.js`, `retro.css`, `docs/ui_new.md`. Миграций нет.
- Добавлен `tools/test_mobile_selection_panels.mjs`, обновлены `PROJECT_MAP.md` и `changes-updates.md`.
- Выпущен релиз `mobile-selection-20261214` (105 файлов), nginx переключён после `nginx -t`. Откат: `telegram-widget-20261214` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261214T115119Z.conf`.

## 2026.12.14.2 — 2026-12-14

### Окно Telegram-чата для игроков на карте

- В правом нижнем углу карты появилось плавающее окно «Telegram-чат для игроков» со ссылкой на чат `https://t.me/+I01abVgXHTVjYTUy` (открывается в новой вкладке с `rel="noopener noreferrer"`).
- По умолчанию на широком экране окно раскрыто, на телефоне (≤760 px) — свёрнуто в круглую кнопку с иконкой Telegram. Крестик сворачивает окно в кнопку, кнопка разворачивает; выбор запоминается в `localStorage` (`fauxlore-telegram-chat-open`). Без явного выбора состояние следует ширине экрана.
- Окно показывается только на карте (`body:not([data-view="map"])` скрывает его). На телефоне при открытой карточке провинции оно поднимается над ней (`:has(#selection:not([hidden]))`).
- Иконка — путь логотипа Telegram из Simple Icons (CC0), встроен в разметку; в «Модификаторах» и других местах ничего не менялось.
- Файлы: `vps/production-index.html` (разметка), `retro.css` (стили), `ui.js` (инициализация и запоминание), `docs/ui_new.md` (описание). Миграций нет.
- Добавлен `tools/test_telegram_widget.mjs`, обновлён `PROJECT_MAP.md`.
- Выпущен релиз `telegram-widget-20261214` (105 файлов), nginx переключён после `nginx -t`. Откат: `application-limit-20261214` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261214T113702Z.conf`.

## 2026.12.14.1 — 2026-12-14

### Выбор провинций в анкете: предел из настроек регистрации, а не 10

- Игрок не мог выбрать больше 10 провинций из 15: обработчик `application:province-picked` в `ui.js` обрезал список `.slice(0,10)`. Настройка `registration.province_limit` (сейчас 15), которую показывают форма и проверяет сервер, в клиентском выборе не использовалась. Счётчик стоял на 10/15, кнопка выбора столицы оставалась недоступной.
- Теперь предел берётся из `applicationSettings.province_limit`: при попытке выбрать сверх предела показывается «Можно выбрать не более N провинций», при достижении предела выбор завершается и возвращает к анкете с доступной кнопкой столицы.
- Текст подсказки на карте приходит из анкеты событием `application:pick.message`; зашитое «Выберите десять свободных сухопутных провинций» из `viewer.js` убрано.
- Серверная часть не менялась: `registration_api` уже требует ровно `limit_value` провинций и берёт его из `registration_settings()` (15 из `_settings`).
- Добавлен `tools/test_application_limit.mjs`, обновлён `PROJECT_MAP.md`. Миграций нет.
- Выпущен релиз `application-limit-20261214` (105 файлов), nginx переключён после `nginx -t`; проверено по отданным сайтом `ui.js` и `viewer.js`. Откат: `pencil-20261213` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261214T112631Z.conf`.

## 2026.12.13.13 — 2026-12-13

### Карандаш на кнопке редактирования символики

- Кнопка редактирования флага государства показывала невнятную фигуру вместо карандаша. Иконка заменена на сплошной карандаш (диагональ, острие влево-вниз, ластик вправо-вверх) по образцу игрока: путь Material «edit».
- `.state-emblem-edit svg` теперь заливается `currentColor` без обводки — в ретро-теме карандаш получает цвет текста Gruvbox (`#ebdbb2`) и читается на тёмном круге.
- Файлы: `ui.js` (разметка кнопки), `viewer.css` (стиль иконки). Миграций нет.
- Выпущен релиз `pencil-20261213` (105 файлов), nginx переключён после `nginx -t`. Откат: `dev-growth2-20261213` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T152527Z.conf`.

## 2026.12.13.12 — 2026-12-13

### Расовые бонусы развития — сверх кэпа, кэпы помечены

- Расовые бонусы развития (Дварфы за Металлы и Драгоценные металлы, Люди +0,25, Полуэльфы +0,1) теперь применяются сверх предела прироста: кэп Гильдий/Адмиралтейства/Корсарства ограничивает только базовый прирост от принципов, админских модификаторов и религии. Прирост в Кайрнхольме после изменения: 1506 Руденвальд +2, 1531 Аргенхольм +5, 1661 Железногорье +2, 1749 Зильберфельд +5, столица 1602 +1, остальные 0 — ровно по правилам расы.
- В `state_permanent_modifier_total_ctx_source` добавлен фильтр по источнику модификатора (`source_kind`); прежняя `state_permanent_modifier_total_ctx` сохранена как обёртка с той же сигнатурой, чтобы не ломать существующие вызовы. `state_development_growth_rows` считает сумму дважды — все модификаторы и только расовые — и прибавляет расовую часть после кэпа.
- В таблице «Модификаторы» строки с условием «Максимум» помечены бейджем «потолок», значение показано как «не более 1 ед./ход», в подсказке раздела добавлено пояснение.
- Миграция `20261213200000_race_bonus_above_cap.sql` применена после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261213T144833Z-pre-racebonus.dump`. Обновлены `supabase/schema.sql` (новая функция, обёртка, помощник, ACL), `docs/fauxlore.md` (расовые бонусы сверх предела), `tools/test_development_growth.mjs`, `PROJECT_MAP.md`.
- Выпущен релиз `dev-growth2-20261213` (105 файлов: ui.js, viewer.css, обновлённые правила); первый сбор `dev-growth-20261213` заменён, потому что правка правил попала после сборки. Nginx переключён после `nginx -t`. Откат: `rules-search2-20261213` + конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T145315Z.conf`.

## 2026.12.13.11 — 2026-12-13

### Рост развития: один расчёт для хода и для таблицы

- Жалоба игрока Кайрнхольма подтвердилась: вкладка «Провинции» показывала не тот рост, который начислялся. Таблица считала ресурс по устаревшему слою `province_values` (одно значение на провинцию), а триггер хода — по слотам `province_resources_slot`. У дварфов с «Драгоценными металлами» в слоте 3 таблица показывала 0, хотя рост шёл; столица без металла, наоборот, показывала ложный бонус.
- Добавлена общая функция `fauxlore.state_development_growth_rows(target_state)`: ресурс берётся из старшего слота провинции, кэп считается по классу (Поселение/Городок), условия лояльности Знати и ключевых сословий передаются через `state_permanent_modifier_total_ctx`. На неё переведены и триггер `apply_permanent_development_on_turn`, и `state_development_growth_api` — цифры в таблице теперь совпадают с начислением.
- Проверка на Кайрнхольме (state 4): 1506 Руденвальд, 1531 Аргенхольм, 1661 Железногорье, 1749 Зильберфельд — рост 1 (дварфы + металлы/драгоценные, кэп Гильдий для городков), столица 1602 — 1 (условие лояльности ключевых сословий у Магистрата сейчас не выполнено), остальные — 0. API под сессией администратора возвращает те же значения.
- Диагностика до исправления: 1602 показывала 3 (ложный «Металлы»), 1531 и 1749 — 0 вместо 1, 1506 и 1661 — 2 вместо 1 (кэп не учитывался в показе).
- Почему дварф не видит +5: «Гильдии» ограничивают прирост развития поселений и городков до 1 ед./ход, и кэп применяется к итоговому приросту вместе с расовым бонусом. Для городов и столицы кэпа нет, но у столицы Кайрнхольма нет металла в слотах, а условие лояльности Магистрата не выполнено.
- Миграция `20261213190000_development_growth_source.sql` создаёт помощника, заменяет API и триггер, отзывает права на помощника у PUBLIC. Применена после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261213T143840Z-pre-growth.dump`. Обновлён `supabase/schema.sql` (функции и ACL), добавлен `tools/test_development_growth.mjs`, обновлён `PROJECT_MAP.md`.
- Клиент не менялся, выпуск нового фронтового релиза не требовался.

## 2026.12.13.10 — 2026-12-13

### Поиск по правилам с выбором области

- В «Правилах и механиках» появилась строка поиска: поле запроса, выбор области «Все разделы» / «Текущий раздел» и счётчик совпадений. Запрос от двух символов, задержка 180 мс, `Esc` очищает.
- Поиск идёт по тексту без разметки, не зависит от регистра и приравнивает `ё` к `е`. Глава делится на подразделы по заголовкам, поэтому результат ведёт к конкретному подразделу, а не только к началу главы.
- Результаты показывают главу и подраздел, фрагмент с подсветкой совпадения. Выбор открывает нужное место статьи, подсвечивает все совпадения на странице (`mark`) и прокручивает к первому из них.
- Содержание в «Обзоре» исключено из поиска, чтобы не дублировать названия глав. Результаты ограничены 60 блоками; пустая выдача объясняет, что делать.
- Стили: строка поиска, карточки результатов, подсветка; на телефоне поле, выбор и счётчик переносятся в три строки без горизонтальной прокрутки.
- Добавлен `tools/test_rules_search.mjs`; обновлены `docs/ui_new.md` (описание поиска) и `PROJECT_MAP.md`. Миграций нет.
- Выпущен релиз `rules-search2-20261213` (105 файлов), nginx переключён после `nginx -t`. Первый вариант `rules-search-20261213` заменён из-за содержания в выдаче и растянутого селектора; предыдущий `colony-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T142424Z.conf` сохранены.

## 2026.12.13.9 — 2026-12-13

### Колонизированная провинция сразу становится Поселением

- После успешной миссии провинция получала тип «Колония» и оставалась им четыре хода. Теперь `advance_colonization_missions` при завершении ставит `province_class='Поселение'` и `colony_turns_remaining=null`; уведомление говорит «Поселение основано… стала поселением».
- Тип «Колония» остаётся только у провинций с ещё идущей миссией (код старта миссии не менялся): другие государства не могут занять провинцию, налогов и рекрутов она не даёт.
- Миграция `20261213180000_colony_is_settlement.sql` меняет функцию через `pg_get_functiondef` + `replace` и переводит уже созревающие колонии в Поселение. Применена к live-базе `fauxlore_production_candidate` после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261213T140933Z-pre-colony.dump`: 42 колонии стали поселениями (4387 → 4429), осталось 29 провинций с классом «Колония» — все с активными миссиями, `colony_turns_remaining` у них пуст.
- Обновлены `supabase/schema.sql`, `docs/fauxlore.md` (правило «сразу становится Поселением», тип «Колония» — только на время миссии), `PROJECT_MAP.md`; добавлен статический тест `tools/test_colonization_settlement.mjs`.
- Выпущен релиз `colony-20261213` (105 файлов, обновлён `docs/fauxlore.md` для страницы правил), nginx переключён после `nginx -t`; предыдущий `icons-legend-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T133724Z.conf` сохранены.

## 2026.12.13.8 — 2026-12-13

### Иконки ресурсов и кнопка легенды на карте

- Иконки казны, престижа и рекрутов в шапке были чёрными на тёмном фоне: фильтр `grayscale(1) brightness(1.4)` не осветляет чёрный SVG. Заменён на `invert(72%) sepia(61%) saturate(514%) hue-rotate(2deg) brightness(100%) contrast(98%)` — иконки стали акцентного золотого (по пикселям 252, 206, 48 при целевом `#fabd2f`).
- Кнопка «Легенда» в доке больше не перекрывает карточку провинции: пока карточка открыта, кнопка скрыта, а легенда вытеснена. После закрытия карточки кнопка возвращается (если легенда не открыта заново). Раньше кнопка висела поверх карточки и открывала легенду прямо на ней.
- Проверено: легенда закрыта → кнопка видна (`display: grid`); карточка открыта → `display: none`, легенда скрыта; карточка закрыта → кнопка снова видна.
- Обновлён `tools/test_map_corners.mjs` (цвет иконок, скрытие кнопки под карточкой). Миграций нет.
- Выпущен релиз `icons-legend-20261213` (105 файлов), nginx переключён после `nginx -t`; предыдущий `retro-only-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T133724Z.conf` сохранены.

## 2026.12.13.7 — 2026-12-13

### Ретро-интерфейс стал единственным

- Класс `retro-ui` теперь стоит прямо в разметке `<body>`: оформление применяется с первого кадра, без переключения и вспышки обычной темы.
- Удалены переключатель и его обвязка: ключ `fauxlore_retro`, функция `applyRetroTheme`, вкладка «Интерфейс» в Мастерской с чекбоксом. Ограничение «только администратор» тоже убрано — каркас с боковым меню видят все пользователи и гости.
- Легенда карты и карточка объекта всегда делят левый нижний угол: ветка раскладки для «обычной темы» удалена.
- Мастерская теперь без вкладки «Интерфейс» (Анкеты, Игроки, Модификаторы, События, Военное, Экономика, Трейты, Карта).
- Проверено: у аккаунта с сохранённым значением `fauxlore_retro=0` интерфейс всё равно ретро; гость получает ту же оболочку — на Стене лента, в «Государстве» приглашение войти; шапка ретро-цвета, переключателя в DOM нет.
- Обновлены `docs/ui_new.md` (один интерфейс), `PROJECT_MAP.md` (описание `retro.css` и `retro-shell.css`), `tools/test_retro_nav.mjs` (нет ключа и переключателя), `tools/test_map_corners.mjs` (легенда без условия). Миграций нет.
- Выпущен релиз `retro-only-20261213` (105 файлов), nginx переключён после `nginx -t`; предыдущий `fix-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T123423Z.conf` сохранены.

## 2026.12.13.6 — 2026-12-13

### Шрифт, подвкладки, таблицы и список разделов

- **Шрифт.** В ретро-теме добавлена локальная копия IBM Plex Mono — 8 файлов woff2 (400 и 700, latin/latin-ext/cyrillic/cyrillic-ext) в `assets/fonts/` и `OFL.txt` рядом. Семейство `Fauxlore Mono` стоит первым в стеке. Раньше на Android Cascadia Mono и Consolas отсутствуют, и кириллица подменялась системным шрифтом — латиница и русский текст выглядели разными. Сетевой загрузки нет, шрифт лежит в релизе.
- **Подвкладки «Военного дела»** (Обзор, Армии и флот, Гарнизоны, Ополчение, Наёмники, Полководцы, Каталог) снова видны в ретро и на телефоне: правило скрывало все `.state-subtabs`, включая военные. Теперь у навигации разделов государства свой класс `state-section-tabs`, и скрывается только она.
- **Выпадающий список разделов** на телефоне синхронизирован с открытой вкладкой. Раньше он сравнивал пункты с `activeMenuSection`, а у государства там всегда «Государства», поэтому в списке оставался «Обзор» даже на «Торговле».
- **«Матрица отношений»** удалена из «Дипломатии» (кнопка, панель, рендерер и импорт `diplomacyMatrixApi`). Остались «Государства» и «Дипломатическая сводка».
- **Таблицы.** `.table-scroll` получил `min-width:0`, а дети сетки раздела — `min-width:0`: широкая таблица (например, «Рейтинг») прокручивается внутри себя, а не растягивает страницу. Проверено: при ширине 390 таблица 453 px прокручивается на месте, страница остаётся 390.
- **Шапка «Название провинции»** переносится на две строки и больше не выходит за плашку; первая колонка таблицы 150 px.
- Обновлены `tools/test_retro_nav.mjs` (класс вкладок, отсутствие матрицы, шрифт, `min-width` таблиц), `docs/ui_new.md` (шрифт, дипломатия, подразделы военного дела). Миграций нет.
- Выпущен релиз `fix-20261213` (105 файлов с шрифтами), nginx переключён после `nginx -t`; предыдущий `mobile3-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T122334Z.conf` сохранены.

## 2026.12.13.5 — 2026-12-13

### Телефон: шапка, выпадающие разделы и темы Стены

- **Шапка.** На телефоне сетка не вмещала «Историю» и «Мастерскую»: они не были расставлены и падали в третий ряд, а дата наезжала на логотип. Теперь шапка — два ряда: логотип, игровая дата (с многоточием при нехватке места) и все утилиты в первом, четыре раздела во втором. Правка действует в обеих темах, а не только в ретро.
- **Высота шапки.** `syncHeaderHeight` измерял высоту только в ретро и писал переменную лишь в `:root`, поэтому медиазапрос `body:not(.has-state-resources)` перекрывал её для потомков: каркас начинался с 70 px при шапке 116 px. Теперь высота измеряется в обеих темах и пишется и в `:root`, и в `body`.
- **Разделы государства и Мастерской** на телефоне выбираются выпадающим списком рядом с выбором государства вместо прокручиваемой ленты кнопок. Активный раздел подставляется в список, выбор сразу открывает вкладку.
- **Темы Стены** на телефоне — выпадающий список вместо ленты карточек; кнопка «Запретить публикации игрокам» осталась видимой и больше не растягивается на всю ширину.
- Проверено на 576×1280 и 390×844: элементы шапки не пересекаются, «Мастерская» на месте, списки переключают раздел (`Провинции`), государство и тему Стены.
- Обновлены `tools/test_retro_nav.mjs`, `tools/test_wall_forum.mjs`, `tools/test_map_corners.mjs` и `docs/ui_new.md`. Миграций нет.
- Выпущен релиз `mobile3-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `mobile2-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T120022Z.conf` сохранены. Промежуточные `mobile-20261213` и `mobile2-20261213` остались в каталоге релизов.

## 2026.12.13.4 — 2026-12-13

### Мобильная адаптация ретро-интерфейса

- **Боковое меню на телефоне** (≤ 760 px) разворачивается в горизонтальную полосу под шапкой: слева выбор государства, дальше разделы, которые листаются вбок. Пункты «Сайт» и заголовки групп скрыты — сайтовые разделы уже есть в шапке. Активный раздел прокручивается в зону видимости. До этого сайдбар занимал 160 из 390 px и сжимал содержимое до нечитаемого.
- **Сброс прокрутки.** В ретро-режиме страница прокручивается в `.retro-main`, а сбрасывался только `#app-page`; при смене раздела и вкладки государства экран открывался на прошлой позиции. Теперь прокрутка сбрасывается в обоих контейнерах.
- **Профиль** больше не показывает меню государства — как Стена и Правила.
- **Карта.** Фон за границей карты заливается цветом моря вместо почти чёрного: на вертикальном экране сверху и снизу были чёрные поля. Масштаб и охват не менялись.
- **Стена:** темы в горизонтальной полосе стали компактными карточками (одна-две строки, высота ~42 px) вместо высоких плиток.
- **Ретро на телефоне:** области нажатия 32 px, плотнее поля панелей и таблиц, шрифт 12 px.
- Проверено на 320×568, 390×844 и 768×1024: горизонтальной прокрутки страницы нет; широкие таблицы прокручиваются внутри своего блока, как и предусмотрено спецификацией.
- Обновлены `tools/test_retro_nav.mjs` (полоса меню, сброс прокрутки, цвет фона карты) и `docs/ui_new.md` (мобильный ретро-режим и карта). Миграций нет.
- Выпущен релиз `mobile-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `ui-polish4-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T111627Z.conf` сохранены.

## 2026.12.13.3 — 2026-12-13

### Визуальная полировка ретро-интерфейса и структура экранов

- **Одна верхняя полоса.** Ретро-каркас больше не рисует собственный appbar: видна общая шапка сайта (Карта · Стена · Государство · Правила, ресурсы, Ход, уведомления, Мастерская, профиль). Каркас начинается под шапкой через `--app-header-height`. Состав пунктов и вид теперь одинаковы на карте и в разделах; удалены `buildRetroToolbar`, разметка `.retro-appbar` и её стили.
- **Кнопки в панелях** больше не растягиваются на всю ширину сетки: «Сохранить настройки», «Открыть мастерскую» и подобные имеют ширину по тексту и выровнены влево. В Мастерской убрана дублирующая кнопка «Назад в мастерскую» — вкладки переключает боковое меню.
- **Удаление государства в «Игроки»** — спокойная текстовая кнопка: серый текст, красная рамка только при наведении. Пустой блок «Государства без игрока» свёрнут в одну строку.
- **Графики лимитов хода** подписаны «снимок хода N» и показывают деньги с точностью панели государства, поэтому «Казна» на графике не путается с текущей казной.
- **Дипломатия:** государства выводятся сеткой в 2–3 колонки вместо одной ленты.
- **«Власть и династия»:** принципы собраны в сетку 2×2, добавлен плейсхолдер загрузки семьи, таблица семьи появляется сразу под браками.
- **Провинции:** имя провинции отображается как текст, рамка — при наведении и фокусе; кнопка «Сохранить названия» появляется только при изменённых названиях; стрелки сортировки видны у активного столбца.
- **Торговля:** доля ресурса — тонкая полоса с маленьким квадратным ползунком; минус в числах — «−»; заголовок «Тенденция» получил подсказку.
- **Стена:** даты без секунд (`12.12.2026 11:49`).
- **Правила:** убрана карточка «Материалы проекта», дублировавшая заголовок страницы.
- **Типографика ретро:** заголовки таблиц 11 px, надписи-«eyebrow» 10 px.
- Обновлены `tools/test_retro_nav.mjs` (проверяет единую шапку вместо второй полосы), `docs/ui_new.md` (порядок «Обзора», подписи графиков, сетка Дипломатии, кнопки в панелях). Миграций нет.
- Несколько сборок подряд: `ui-polish-20261213` → `ui-polish2` → `ui-polish3` → итоговый `ui-polish4-20261213`. Причина — правки после первой выкладки (кэш `rules.js`, ползунки, кнопка сохранения названий). Предыдущий `ui-polish3-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T103231Z.conf` сохранены для отката. Проверка live: шапка одна на карте и в разделах, `rules.js?v=rules-20261213` без карточки «Материалы проекта», в таблице игроков спокойные кнопки, графики подписаны снимком хода.

## 2026.12.13.2 — 2026-12-13

### «Обзор» государства: панель государства выше лимитов хода

- Вкладка «Обзор» начинается с панели государства: флаг, текущий правитель и форма правления, официальные раса и религия, казна и престиж. Под ней идут «Лимиты хода» с графиками динамики и кнопкой «Итоги хода», затем карточки «Состояние государства» и «Население».
- Панели поменяны местами в общей разметке, поэтому порядок одинаков в обычной и ретро-теме; правок расчётов нет.
- Убран лишний нижний отступ панели государства на странице раздела: расстояние до следующего блока задаёт сетка `state-detail` (16 px), отступы стали ровными.
- Новый `tools/test_state_overview_order.mjs`: панель государства первая, лимиты хода ниже, карточки состояния и населения — ещё ниже.
- Обновлены `docs/ui_new.md` (порядок блоков «Обзора») и `PROJECT_MAP.md`. Миграций нет.
- Выпущен релиз `overview-order-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `state-admin-20261213` и его конфиг сохранены. Проверка live: отдаётся `viewer.js?v=overview-order-20261213`, в `ui.js` панель государства идёт перед `[data-turn-limits]`.

## 2026.12.13.1 — 2026-12-13

### Ретро-интерфейс: «Обзор» без формул, удаление государства в «Мастерской»

- «Государство → Обзор»: убраны блок «Формулы и источники» и админское поле «Базовый лимит развития» с кнопкой «Сохранить». Значения показателей больше не выглядят кнопками: раскрывать формулы им нечего, объяснения остаются в «Правилах и механиках».
- Побочно исправлена ошибка «Не удалось загрузить показатели: number is not defined»: строка синхронизации поля лимита обращалась к необъявленной функции `number`. После удаления обвязки показатели, отметки «за прошлый ход» и бонус коррупции снова заполняются.
- Кнопка «Удалить государство» убрана из карточки государства (была в конце каждой вкладки). Удаление перенесено в «Мастерская → Игроки»: в таблице «Пользователи и государства» появилась колонка «Действие» напротив государства, у игрока с несколькими государствами — своя кнопка на каждое. Ниже добавлен блок «Государства без игрока» (NPC и бесвладельные) с теми же кнопками, чтобы не осталось государств, которые нельзя удалить из интерфейса.
- Подтверждение и последствия прежние: провинции становятся нейтральными, назначения игрокам удаляются, маркеры остаются без государства. После удаления обновляются таблица и карта.
- Правка «Базового лимита развития» перенесена в «Мастерская → Экономика»: выбор государства, текущий базовый лимит и итог с модификаторами (считает сервер), поле и «Сохранить». Клиент не дублирует формулу лимита.
- Удалены стили `.state-formulas*` из `viewer.css`; удалённое поле убрано из проверки несохранённых правок.
- Новый `tools/test_state_admin_cleanup.mjs`: панелей «Обзора» больше нет, DELETE вызывается ровно из одного места, кнопки и блоки «Игроков» на месте, лимит правится через PATCH indicators.
- Обновлены `docs/ui_new.md` (обзор государства, вкладка «Игроки», «Экономика») и `PROJECT_MAP.md`. Миграций нет.
- Выпущен релиз `state-admin-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `wall-hint-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T094041Z.conf` сохранены. Проверка live: отдаётся `viewer.js?v=state-admin-20261213`, в `ui.js` нет `state-formulas`, есть `data-master-delete-state`, `renderUnownedStates` и `renderAdminDevelopmentLimit`.

## 2026.12.12.19 — 2026-12-12

### Убрана подсказка «Администратор пишет только в теме „Администратор“»

- В теме без формы поста администратору больше не показывается пояснение, что писать он может только в своей теме: строка убрана полностью, вместе с пустым абзацем — когда подсказки нет, разметка её не выводит.
- Остальные подсказки сохранены: гостю — «Войдите в аккаунт, чтобы публиковать посты», игроку в чужой теме — «Писать в этой теме может только её государство», при выключенных публикациях — сообщение об ожидании нового хода.
- Проверка: `tools/test_wall_forum.mjs` дополнен двумя утверждениями (фразы нет, пустая подсказка не выводится пустым абзацем).
- Миграций нет. Выпущен релиз `wall-hint-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `wall-topics-20261213` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T001738Z.conf` сохранены. Проверка live: в отдаваемом `wall.js` фразы нет, остальные подсказки на месте, Стена открывается на теме «Администратор» без ошибок в консоли.

## 2026.12.12.18 — 2026-12-12

### Стена: темы в левом меню и плотные посты

- Темы Стены переехали из общей страницы в левое меню навигации. При входе в раздел сразу открыта тема «Администратор», список тем слева остаётся видимым; активная тема подсвечена акцентом, у каждой показаны число постов и дата последнего.
- Экран со списком тем и кнопка «← Все темы» удалены: переключение идёт из меню, тема по-прежнему пишется в адрес (`#view=Стена&topic=…`). Переключатель публикаций игроков у администратора перенесён под список тем.
- Разрывы между постами внутри темы сокращены: лента с 14 → 8 px, убран двойной отступ `application-panel + application-panel` (было 26 px суммарно), свёрнутая карточка стала плотнее.
- Раскладка: две колонки 240 px + остальное, страница до 1200 px. На экранах уже 900 px меню становится горизонтальной прокручиваемой полосой над лентой.
- Обновлены `docs/ui_new.md` (устройство Стены и отступы), `tools/test_wall_forum.mjs` и `tools/test_retro_nav.mjs`.
- Миграций нет. Выпущен релиз `wall-topics-20261213` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `wall-forum-20261212` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T001437Z.conf` сохранены. Проверка live: 16 тем, по умолчанию активна `admin`, 5 постов свёрнуты, разрыв между карточками 8 px, переключение темы и раскрытие поста работают, ошибок в консоли нет.

## 2026.12.12.17 — 2026-12-12

### Стена как форум: темы, свёрнутые посты и названия

- Стена разделена на темы: «Администратор» и государства карты. Администраторская тема всегда первая, остальные сортируются по времени последнего поста; пустые темы остаются видимыми («Постов пока нет»), у остальных показано число постов и дата последнего.
- Внутри темы посты свёрнуты: название (если его нет — начало текста), автор, дата, бейдж «Ожидает вердикта» и судья для постов игроков. Раскрыт одновременно только один пост, изображения и комментарии загружаются при раскрытии — лента стала легче.
- У постов появилось необязательное название до 200 символов. Поле добавлено в форму публикации и в форму редактирования; если название пустое, в свёрнутой карточке показывается начало текста.
- Писать можно только в свою тему: администратор — в «Администратор», игрок — в тему своего государства. Форма поста показывается только в этой теме.
- Тема хранится в адресе (`#view=Стена&topic=…`), кнопка «Стена» в шапке возвращает к списку тем.
- Миграция `20261212190000_wall_forum.sql` (колонка `title` с ограничением, `wall_api`: название в `create`/`edit_post`/`list`, темы с `post_count` и `last_post_at` в `filters`) применена после бэкапа `/var/backups/fauxlore/fauxlore_production_candidate-20261212T210448Z-pre-wallforum.dump`. Обновлён `supabase/schema.sql`.
- Добавлен `tools/test_wall_forum.mjs`: связка миграции, снимка схемы, клиента и маршрутизации. Обновлены `PROJECT_MAP.md`, `ARCHITECTURE.md` (565 миграций), `docs/ui_new.md`.
- Выпущен релиз `wall-forum-20261212` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `retro-nav-20261212` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261213T000755Z.conf` сохранены. Проверка live: 16 тем, «Администратор» первым, 5 постов в теме свёрнуты, раскрывается один, ошибок в консоли нет.

## 2026.12.12.16 — 2026-12-12

### Ретро-каркас: порядок разделов, боковое меню по разделам, без кота

- Порядок кнопок в верхней строке каркаса приведён к шапке карты: Карта · Стена · Государство · Правила. Раньше каркас ставил «Государство» перед «Стеной», поэтому при переходе с карты кнопки менялись местами.
- Боковое меню каркаса теперь зависит от раздела: у государства — его подразделы, в Мастерской — вкладки мастерской, на Стене и в Правилах меню убрано совсем (их навигация уже есть в верхней строке), и рабочая область занимает всю ширину.
- Вкладки Мастерской переехали в боковое меню в его стиле и скрыты в самой странице. Переключение идёт через те же кнопки, поэтому подтверждение несохранённых правок и запись вкладки в адрес сохранились.
- Лента Стены расширена: предел читаемой колонки 640 → 900 px (по `docs/ui_new.md` допустимо 800–900).
- Кот со Стены удалён полностью: `wall-cat.js`, его вызов в `wall.js`, события `wall:cat`, след в рейтингах и CSS-блок. Тег версии `?v=wall-cat-costume-20261202` в импортах оставлен: это общий ключ кэша нескольких модулей, его смена создала бы вторые экземпляры модулей.
- Добавлен `tools/test_retro_nav.mjs`: порядок кнопок каркаса сверяется с шапкой, проверяются режимы бокового меню, скрытие вкладок Мастерской, ширина ленты и отсутствие кота.
- Миграций нет. Выпущен релиз `retro-nav-20261212` (96 файлов, 25 JS), nginx переключён после `nginx -t`; предыдущий `retro-fit-20261212` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261212T235109Z.conf` сохранены. Проверка live: порядок `map, wall, state, rules`, лента 900 px, постов 5, следов кота нет, ошибок в консоли нет.

## 2026.12.12.15 — 2026-12-12

### Ретро: шапка по высоте, новый знак, панели растут вверх

- Шапка: убрано сужение по длине — это была ошибочная трактовка. Теперь она снова на всю ширину, а по высоте сжимается под содержимое (`height:auto`), правые элементы остались на своих местах. Реальная высота измеряется в `ui.js` и передаётся раскладке через `--app-header-height`, поэтому док-панели карты, статус и верх страниц идут следом за шапкой.
- Знак проекта: полоса с ромбами теперь залита акцентом, а ромбы стали вырезами (один путь с `fill-rule="evenodd"`); континент внутри щита залит цветом, а не обведён контуром. Знак увеличен: 34 px в обычной теме, 28 px в ретро.
- `assets/favicon.svg` перерисован по той же схеме: без чёрной подложки за знаком, полоса с вырезами, залитый континент.
- Легенда и карточка провинции прижаты низом и растут вверх под содержимое: предел — свободное место над панелью (`100dvh - var(--app-header-height) - 24px`). Прокрутка остаётся только на случай, когда содержимое выше этого места.
- `tools/test_map_corners.mjs` обновлён под новые правила: высота шапки вместо ширины, заливка знака и вырезы в favicon, рост панелей.
- Миграций нет. Выпущен релиз `retro-fit-20261212`, nginx переключён после `nginx -t`; предыдущий `retro-polish-20261212` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261212T233747Z.conf` сохранены для отката. Проверка live в ретро-режиме: высота шапки 38 px, `--app-header-height: 38px`, легенда выросла до 591 px без прокрутки, предел карточки 746 px.

## 2026.12.12.14 — 2026-12-12

### Ретро-интерфейс: знак проекта, светлые иконки, углы карты

- Иконки панелей карты в ретро-режиме больше не чёрные на тёмном фоне: внутри `<img>` цвет `currentColor` не наследуется, поэтому чёрный stroke осветляется фильтром до палитрового `#ebdbb2`. Активная кнопка сохраняет акцентное правило `viewer.css`.
- Знак проекта заменён на присланный щит с рядом ромбов и контуром карты. В шапке он вставлен инлайновым SVG в `currentColor` и получает акцент темы (`--ui-accent`), поэтому в ретро-палитре он золотой `#fabd2f`, а в обычной теме — `#e7c667`. `assets/favicon.svg` перерисован по тому же знаку с акцентом проекта и читается на 16 px.
- У плашки хода убрана вложенная «выпирающая» рамка: кнопка календаря больше не наследует внутреннюю тень общей кнопочной темы.
- На карточке объекта убран надзаголовок «Выбранный объект», название провинции перенесено на его место — в строку заголовка рядом с кнопкой закрытия. Правка разметки общая для обеих тем, стили заголовка вынесены в `.selection header h2`.
- Легенда перенесена в левый нижний угол с прежними отступами 12 px. Легенда и карточка объекта теперь делят этот угол: при выделении провинция вытесняет легенду, а закрытие карточки возвращает легенду, если та была открыта. Правило включено только для ретро-режима: в обычной теме легенда стоит сверху слева и карточке не мешает.
- Шапка в ретро-режиме сжимается по содержимому (`width:max-content`) вместо растягивания на всю ширину окна, но ограничена `max-width:calc(100vw - 16px)`. Верхние вкладки при нехватке места уходят в собственную прокрутку, элементы остаются внутри шапки; проверено на 1440, 1024, 700 и 390 px.
- Добавлен `tools/test_map_corners.mjs`: держит связку разметки, стилей и поведения карты, чтобы правки не разошлись по файлам.
- Убраны два «мёртвых» селектора `.selection.colonization-open>#selection-title`: после переноса названия внутрь `header` они ссылались на прежнее положение. Раскладка колонизации проверена стендом до и после правки — с иконками и без них она не изменилась.
- Миграций нет. Выпущен релиз `retro-polish-20261212`, nginx переключён после `nginx -t`; предыдущий релиз `retro-shell-20261212e` и конфиг `/opt/fauxlore/nginx-configs/fauxlore-20261212T232730Z.conf` сохранены для отката. Проверка live: страница отдаёт `viewer.js?v=retro-polish-20261212`, карта, легенда и шапка со знаком отрисовываются, ошибок в консоли нет.

## 2026.12.12.13 — 2026-12-12

### Архив старых stash и чистка `.local`

- Три записи `git stash` сохранены патчами в `.local/legacy-stashes/` вместе с `README.md` и списком коммитов, после чего удалены из `git stash list`. Содержимое: старая версия `docs/fauxlore.md`, дорефакторный каталог `server/` и заметка о рельефе в удалённом `ДЛЯ CODEX.md`.
- Из `.local` удалены восстановимые данные: профили браузера `edge-terrain-check` и `edge-icon-preview{,-2,-3}`, две копии Supabase CLI (`.local/supabase-cli`, `.local/tools/supabase-cli-2.122.0`), каталоги `__pycache__` и 10 старых логов. Освобождено 1152 МБ, размер `.local` уменьшился с 1689 до 537 МБ.
- Дампы БД, архивы релизов и `vps-backups` не тронуты: из Git они не восстанавливаются.
- В репозитории изменений нет, кроме этой записи; клиентский релиз не требовался.

## 2026.12.12.12 — 2026-12-12

### Карта проекта и архитектура сверены с состоянием на 2026-12-12

- `PROJECT_MAP.md` и `ARCHITECTURE.md`: шапка «Сверено …» переведена с `colonization-cost-20261206` на действующий релиз `retro-shell-20261212e`. Проверено: `root` в nginx указывает на `/opt/fauxlore/releases/retro-shell-20261212e`, а live-страница отдаёт те же версии модулей.
- Счётчик миграций исправлен с 532 на 564 файла (`supabase/migrations/*.sql`, по 2026-12-12).
- Число таблиц схемы `fauxlore` исправлено с 112 на 116 (проверено по `information_schema` на живой БД).
- Описан маршрутизатор `public.fauxlore_api(path, method, body)`: часть путей (`changelog`, `admin/changelog`, `my/raids/*`, `admin/traits*`) обслуживается им и не требует отдельного имени в `ALLOWED_RPC`. Раньше в документации этого механизма не было.
- В `PROJECT_MAP.md` добавлены строки быстрого поиска «История изменений» и «Набеги», а `changelog` упомянут в описании `ui.js` и в разделе базы данных.
- Миграций и клиентского релиза нет: изменены только документы.

## 2026.12.12.11 — 2026-12-12

### Фикстура теста проекций приведена к `province_class`

- `tools/test_province_projection.mjs` падал на утверждении «City modifier must affect a city»: фикстура задавала только `province_type`, а расчёт ключуется по `province_class`, и для `Городская`/`Регион` в `PROVINCE_SLOT_FACTORS` нет коэффициентов слотов — производство получалось 0 в обоих сравниваемых вариантах.
- Фикстура получила реальные классы: `province_class:'Поселение'` для региона и `province_class:'Город'` для города. Проверено на живой БД: все 4596 сухопутных провинций имеют `province_class` (NULL нет), а `province_type='Городская'` в данных не встречается вовсе.
- Следующее падение — «Reduced control must lower production» — вскрыло заявленное поведение: производственный вклад контроля ограничен потолком класса (`PROVINCE_CONTROL_CAPS`, для `Поселение` — 60). Фикстура переведена на контроль 50, чтобы снижение до 40 было видно; ожидания `effectiveControl` исправлены с 90 на 40.
- Расчёты в `supabase/functions/province-projection/economy.js` не менялись, правка только в тесте.
- Набор `tools/test_*.mjs`: 12 из 12 проходят. Клиентского релиза нет: `tools/` не входит в поставку.

## 2026.12.12.10 — 2026-12-12

### Навигация ретро-режима перенесена в верхнюю строку

- Кнопки «Карта / Государство / Стена / Правила / История / Мастерская» перенесены из отдельной панели инструментов в верхнюю строку справа от надписи Fauxlore.
- Отдельная строка панели инструментов удалена; дата осталась справа, кнопка «История» теперь одна — в навигации.
- Добавлены стили `.retro-navbar`; на узких экранах навигация прокручивается горизонтально.
- Выпущен релиз `retro-shell-20261212e`, nginx переключён; предыдущий `retro-shell-20261212d` сохранён.

## 2026.12.12.9 — 2026-12-12

### Убрана вторая навигация внутри раздела «Государство»

- В ретро-режиме скрыта внутренняя панель `.state-subtabs` (Обзор/Провинции/Экономика/…) и кнопка «← Все государства»: навигация остаётся только в левом дереве.
- Под-вкладки конкретного раздела (например, «Казна / Сословия / Займы») не затронуты.
- Выпущен релиз `retro-shell-20261212d`, nginx переключён; предыдущий `retro-shell-20261212c` сохранён.

## 2026.12.12.8 — 2026-12-12

### Чистка ретро-каркаса

- Убрано верхнее меню «Файл / Вид / Переход / Справка»: это программная условность, а не веб-сайт.
- Убрана нижняя статусная строка вместе с дублирующей датой справа; дата осталась только в верхней правой части.
- Скрыта верхняя панель вкладок разделов государства в ретро-режиме: навигация остаётся в левом дереве, внутренние под-вкладки раздела (например, «Казна / Сословия / Займы») не тронуты.
- Удалён текст «Ретро-режим. Доступен только администратору.».
- Выпущен релиз `retro-shell-20261212b`, nginx переключён; предыдущий `retro-shell-20261212` сохранён.

## 2026.12.12.7 — 2026-12-12

### Ретро-каркас, а не только тема

- Ретро-режим получил собственную структуру: верхнее меню (Файл/Вид/Переход/Справка), панель инструментов, боковое дерево разделов с выбором государства, основную область и статусную строку. Это не окна Windows и не рабочий стол — оболочка сайта.
- Существующий `#app-page` переносится внутрь ретро-оболочки; данные, обработчики и серверная логика не дублируются.
- На карте оболочка скрывается, чтобы не закрывать карту; шапка и карта остаются в ретро-палитре. При возврате в разделы оболочка снова собирается.
- В Мастерской → «Интерфейс» тот же переключатель; ретро-каркас включается только у администратора (`user.role === 'admin'`).
- Файлы: `retro-shell.css`, `ui.js`; релиз `retro-shell-20261212`, nginx переключён; предыдущий `retro-ui-20261212` сохранён.

## 2026.12.12.6 — 2026-12-12

### Ретро-интерфейс (Gruvbox), только для администратора

- Добавлен отдельный слой оформления `retro.css`: палитра Gruvbox, плотная сетка, квадратные рубленые рамки и компактные контролы. Это именно тема сайта, без «рабочего стола», окон и декоративных панелей.
- Тема включается классом `body.retro-ui`; разметка и игровая логика не меняются.
- В Мастерской появилась вкладка «Интерфейс» с переключателем «Ретро-интерфейс (Gruvbox)». Вкладка доступна только администратору; выбор хранится в `localStorage` этого браузера и применяется при загрузке.
- Для игроков ничего не изменилось: они не видят вкладку и не получают класс темы.
- Выпущен релиз `retro-ui-20261212`, nginx переключён; предыдущий `siege-suspend-20261212` сохранён. Обновлены `PROJECT_MAP.md`, `vps/production-index.html`, `tools/build_supabase_site.py`.

## 2026.12.12.5 — 2026-12-12

### Осады приостановлены

- Активная осада 71 (провинция 1978, атакующий — Царство Луншэнь) переведена в статус `cancelled`; выделенные резервы возвращены полностью: 7 ОП в престиж и 15 000 G в Казну Короны.
- В `siege_campaigns` добавлен статус `cancelled`; запись остаётся в истории, журнал осады дополнен записью об отмене и возврате.
- Новые осады игрокам запрещены флагом `_settings.sieges_locked = true`; проверка добавлена в `siege_api` при создании. Администратор может начинать осады по-прежнему.
- Добавлен `GET my/sieges/lock`; в карточке маркера игроку вместо формы старта показывается сообщение «Осады временно отключены администратором».
- Миграции `20261212172000_siege_suspend.sql` и `20261212173000_siege_lock_route.sql` применены после бэкапа `...-20261212T123126Z-pre-siegesuspend.dump`; HTTP-проверка: `lock: true`, старт игроком отклонён с «Осады временно отключены администратором».
- Выпущен релиз `siege-suspend-20261212`, nginx переключён; предыдущий `neutral-transport-20261212` сохранён. Обновлены `supabase/schema.sql`, `docs/fauxlore.md`; в публичную историю добавлена запись «Осады приостановлены».

## 2026.12.12.4 — 2026-12-12

### Перевозка нейтральных армий

- `military_transport_api` теперь поддерживает нейтральные силы: армия и флотилия должны быть обе без государства; погрузка разрешена в нейтральном порту с нейтральной территории, высадка — на нейтральный берег рядом с флотилией.
- В панели «Нейтральные силы» у флотилии появились выбор армии и кнопка «Погрузить», у пассажиров — выбор провинции и «Высадить». Лимит вместимости и проверки общие с обычной перевозкой.
- Миграция `20261212170000_neutral_transport.sql` применена после бэкапа `...-20261212T122559Z-pre-neutraltransport.dump`; тест в транзакции проверил погрузку и высадку (армия 115, тестовая флотилия в порту 3017).
- Выпущен релиз `neutral-transport-20261212`, nginx переключён; предыдущий `raids-20261212c` сохранён. Обновлены `supabase/schema.sql`, `docs/fauxlore.md`; в публичную историю добавлена запись (миграция `20261212171000_changelog_neutral_transport.sql`).

## 2026.12.12.3 — 2026-12-12

### Приказы нейтральных армий

- Ошибка `null value in column "state_id" of relation "military_orders"` возникала потому, что у нейтральной армии `state_id` пустой, а колонка приказа была `NOT NULL`.
- Ограничение снято миграцией `20261212160000_neutral_orders.sql`; вставка приказа нейтральной армии проверена в транзакции.
- В публичную историю добавлена запись «Приказы нейтральных армий» (миграция `20261212161000_changelog_neutral_orders.sql`).
- Клиентских изменений нет, релиз не требовался.

## 2026.12.12.2 — 2026-12-12

### Нейтральные армии в интерфейсе набегов

- Администратору в карточке провинции теперь показываются и нейтральные армии: кнопка «Разграбить» появляется, если в провинции стоит нейтральное формирование.
- Нейтральные армии выбираются в том же суб-окне; расчёт идёт через `admin/raids/*`, лут им не начисляется.
- Клиент импортирует `neutralForcesApi` и объединяет формирования государства с нейтральными; для игроков поведение не изменилось.
- Выпущен релиз `raids-20261212c`, nginx переключён; предыдущий `raids-20261212b` сохранён.

## 2026.12.12.1 — 2026-12-12

### Набеги

- Добавлена система набегов: армия в сухопутной провинции может разграбить свою, нейтральную или чужую провинцию, не объявляя войну.
- Лимит — 3 успешных набега за ход на армию; провал обнуляет лимит и запрещает повторные набеги этой армии до конца хода. Штрафы к движению не добавлялись.
- Шанс считается на сервере: местность, рельеф, укрепления (форт и стены, до −25%), владелец (+20/0/−10), соотношение боевой силы (±30 по весам категорий) и модификаторы `raid_success_pp`/`raid_defense_pp`. Полевые армии защитника входят в силу и несут потери 1–5%.
- Успех: развитие −5–15% (не более 20 уровней, не ниже 10), лут 1 000–5 000 G за уровень эмиссией, на своей провинции 50%. Нейтральным армиям лут не начисляется. Гарнизон теряет 1–10%; при провале армия теряет 1–20%.
- Миграции `20261212150000_raids.sql` и `20261212151000_raids_route.sql` применены после бэкапа `fauxlore_production_candidate-20261212T115125Z-pre-raids.dump`; `tools/test_raids.sql` проверяет расчёт, исполнение, лимит и потери.
- В карточке провинции появилась кнопка «Разграбить» с суб-окном: состав сил, гарнизон, полевые армии, шанс, факторы и остаток лимита.
- Выпущен релиз `raids-20261212b`, nginx переключён; предыдущие `raids-20261212` и `trade-cost-fix-20261211` сохранены. Обновлены `supabase/schema.sql`, `docs/fauxlore.md`, `PROJECT_MAP.md`; в публичную историю добавлена запись (миграция `20261212152000_changelog_raids.sql`).

## 2026.12.11.8 — 2026-12-11

### Исправление отправки торгового договора

- Причина ошибки `trade_agreements_proposal_cost_check`: ограничение допускало только 0 или 3 ОП, а у Лоранта тариф предложения снижен модификатором до 2 ОП. Сервер считал 2 ОП и не мог вставить строку.
- Ограничение заменено на `proposal_cost >= 0`; стоимость в API ограничена диапазоном 0–32767 и больше не может уйти в минус. Сообщение о нехватке престижа показывает фактическую стоимость.
- Клиент больше не пишет фиксированные «3 ОП» на кнопке: показана подсказка, что стоимость зависит от модификаторов, а фактическая сумма выводится после отправки.
- Миграция `20261211180000_trade_cost_fix.sql` применена после бэкапа `fauxlore_production_candidate-20261211T171313Z-pre-tradecost.dump`; тест подтвердил вставку договора со стоимостью 2 ОП.
- Выпущен релиз `trade-cost-fix-20261211`, nginx переключён; предыдущий `spouse-panel-fix-20261211` сохранён. В публичную историю добавлена запись (миграция `20261211181000_changelog_trade_fix.sql`).

## 2026.12.11.7 — 2026-12-11

### Исправление вкладки «Власть и династия»

- При разделении реестра семьи на две таблицы правка поглотила объявление `const spousePanel=`, из-за чего вкладка показывала «spousePanel is not defined» вместо реестра и браков.
- Объявление восстановлено; `ui.js` проверен через `node --check`, в выложенном файле присутствует `const spousePanel=`.
- Выпущен релиз `spouse-panel-fix-20261211`, nginx переключён; предыдущий `changelog-20261211` сохранён.
- В публичную историю изменений добавлена запись об исправлении (`20261211173000_changelog_spouse_fix.sql`).

## 2026.12.11.6 — 2026-12-11

### История изменений для игроков

- В шапке рядом с уведомлениями добавлена иконка «История изменений». Она открывает окно с записями простым языком: что изменилось в механиках, правилах и балансе.
- Записи хранятся в `fauxlore.changelog_entries` и отдаются публичным `GET changelog`; администратор может добавлять и удалять записи через `POST admin/changelog` и `DELETE admin/changelog/{id}`. Клиентский релиз для новой записи не нужен.
- Засеяны записи о последних изменениях: трейты, реестр семьи, выборы после смерти правителя, регистрация, ассимиляция, имена и скорость хода.
- Миграции `20261211170000_changelog.sql`, `20261211171000_changelog_route.sql`, `20261211172000_changelog_self.sql` применены после бэкапа `fauxlore_production_candidate-20261211T134204Z-pre-changelog.dump`; HTTP-проверка вернула записи.
- Выпущен релиз `changelog-20261211`, nginx переключён; предыдущий `character-traits-20261211` сохранён. Обновлён `supabase/schema.sql`.

## 2026.12.11.5 — 2026-12-11

### Трейты персонажей

- Добавлены таблицы `trait_definitions` (каталог: ключ, название, категория, шансы, эффекты, несовместимость) и `character_traits` (персонаж, трейт, источник). Каталог: 26 трейтов — 12 генетических и 14 личностных.
- Генетические трейты видны при рождении и наследуются: шанс зависит от наличия трейта у одного или обоих родителей; вредные и опасные получают штраф за близкое родство (общие родители +20 п.п., деды/прадеды +10 п.п., двое и более общих предков ещё +5 п.п., итог не выше 50%). Кровоточивость реализована по X-сцепленной модели: больной отец передаёт носительство всем дочерям, мать-носитель — 50% сыновей и 50% дочерей.
- Личностные трейты при рождении отсутствуют; каждые 10 лет (шанс 35%) персонаж получает один трейт, максимум 4 и без несовместимых пар. Генетических максимум 2, опасных — не больше 1.
- Бесплодие исключает зачатие в паре. Шанс смерти вынесен в `character_death_chance` и учитывает трейты для персонажей от 16 лет.
- Эффекты правителя попадают в `state_permanent_modifiers_base` отдельной веткой `trait`, поэтому налоги, лояльность, рекруты, престиж и развитие считаются существующими формулами без дублирования.
- `state_characters_payload` возвращает трейты персонажа; в «Власти и династии» добавлена колонка «Трейты».
- API: GET/POST/DELETE `admin/traits` и PATCH `admin/characters/{id}/traits`. В Мастерской появилась вкладка «Трейты» с таблицей каталога и редактором (название, категория, шансы, эффекты JSON, несовместимость, активность).
- Существующим персонажам трейты сгенерированы миграцией: 31 из 40 персонажей получили 61 трейт; генетические — по базовым шансам, личностные — по возрастным рубежам.
- Миграции `20261211160000_traits_core.sql`, `20261211161000_traits_functions.sql`, `20261211162000_traits_integration.sql` применены после бэкапа `fauxlore_production_candidate-20261211T131608Z-pre-traits.dump`. Тест `tools/test_traits.sql` пройден; HTTP-проверка `admin/traits` вернула 26 трейтов.
- `20261211163000_trait_new_rulers.sql`: избранный после смерти правитель получает трейты при вступлении в должность.
- Выпущен релиз `character-traits-20261211`, nginx переключён; предыдущий `family-registry-20261211` сохранён. Обновлены `supabase/schema.sql`, `docs/fauxlore.md` (раздел «Трейты персонажей»), `PROJECT_MAP.md`.

## 2026.12.11.4 — 2026-12-11

### Фэнтезийные имена людей

- Людские пулы в `fauxlore.generate_character_name` заменены с реальных славянских имён на фэнтезийные (в духе Толкина и D&D): 30 мужских имён (Аранар, Брандор, Валериан, Годрик, Дарен, Элдрин…), 30 женских (Арания, Каэлин, Даэна, Элара, Фэйрин…) и 28 фамилий (Драконье Пламя, Серебряный Клинок, Ветрокрыл, Тёмная Гавань…).
- Пулы дварфов, эльфов, полуэльфов и зверолюдей не менялись. Существующие персонажи сохраняют прежние имена.
- Миграция `20261211150000_human_fantasy_names.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261211T090912Z-pre-humannames.dump`. Тест `tools/test_character_name_pools.sql` пройден: 30 различных женских имён и 28 фамилий на 500 генераций, пустых значений нет.
- `supabase/schema.sql` обновлён. Клиент не менялся, релиз не выпускался.

## 2026.12.11.3 — 2026-12-11

### Расширенные пулы имён персонажей

- `fauxlore.generate_character_name` — единственный источник имён для местных супругов, кандидатов на выборах, регентов и персонажей, которым имя назначает игра (все они получают имя через этот генератор в триггерах). Пулы расширены:
  - Люди — 30 мужских, 30 женских имён, 28 фамилий;
  - Дварфы — 30/30 имён, 20 фамилий;
  - Эльфы — 30/30 имён, 20 фамилий;
  - Полуэльфы — 30/30 имён, 20 фамилий;
  - Зверолюди — 30/30 имён, 20 фамилий.
  Раньше в пулах было 6–10 имён и 5–8 фамилий, из-за чего совпадения вроде двух «Ариэн Звёздный Предел» были обычным делом.
- Существующие персонажи не переименовываются; новые имена применяются к новым кандидатам, супругам, регентам и детям.
- Миграция `20261211140000_character_name_pools.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261211T090620Z-pre-namepools.dump`. Тест `tools/test_character_name_pools.sql` пройден: для каждой расы не меньше 25 различных имён каждого пола и 18 фамилий, пустых значений нет, мужские и женские пулы не пересекаются.
- `supabase/schema.sql` обновлён. Клиент не менялся, релиз не выпускался.

## 2026.12.11.2 — 2026-12-11

### Окно выбора кандидата при смерти правителя

- Причина мгновенных выборов в Ансиенте: в `turn_api` цикл старения персонажей идёт **до** сдвига календаря. Смерть правителя создавала событие с `resolves_turn = cal.turn + 1`, где `cal.turn` — ещё старый ход; следующий же `update game_calendar` (ход +1) запускал `game_calendar_resolve_succession` и разрешал только что созданное событие в той же транзакции. `install_succession_candidate` при пустом выборе сам брал кандидата с максимальным `support_weight` (Ариэн, 2,96 против 0).
- Исправление: во время расчёта хода `turn_api` выставляет маркер `fauxlore.turn_advance`, а `start_ruler_succession` при смерти правителя в этом режиме ставит `resolves_turn = cal.turn + 2`. Событие больше не разрешается тем же сдвигом календаря: у игрока есть ход на выбор, при отсутствии выбора система решает автоматически на следующем ходу.
- Смерти и отречения вне расчёта хода сохраняют прежнее поведение (`resolves_turn = текущий ход + 1`).
- Миграция `20261211130000_succession_window.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261211T084912Z-pre-succwindow.dump`. Тест `tools/test_succession_window.sql` пройден на проде: без маркера `resolves_turn` = текущий+1, с маркером — текущий+2.
- Уже разрешённое событие Ансиенте (14) не пересматривалось; исправление действует для будущих смертей правителей. Клиент не менялся, релиз не выпускался.

## 2026.12.11.1 — 2026-12-11

### Реестр семьи: родственники правителя и связанные с государством

- Разбор жалобы Ансиенте: ребёнок от династического брака (персонаж 76, событие рождения 16) существует, но не отображался ни у одного из родителей. Причина — `state_characters_payload` показывал только ближайших родственников **текущего** правителя и только внутри его государства. После выборов 2026-12-06 мать (45) перестала быть правителем, а новый правитель (64) с ней не связан; у отца (61) не показывались дети супруги из другого государства.
- `fauxlore.state_characters_payload` переписан: родственники текущего правителя собираются связным графом (родители, дети, братья/сёстры, супруги и их родня) **независимо от государства**; добавлены поля `related_to_ruler` и `in_state`. Остальные персонажи государства возвращаются отдельно с родством «Не родственник правителя».
- Клиент: вкладка «Власть и династия» делит реестр на две таблицы — «Правитель и семья» и «Связанные с государством» (с явной пометкой, что они не родственники текущего правителя). Назначение наследника ограничено детьми внутри государства; админское редактирование работает в обеих таблицах.
- Миграция `20261211120000_characters_family_registry.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261211T080742Z-pre-familyregistry.dump`. Тест `tools/test_family_registry.sql` пройден.
- Проверка смены правителя в Ансиенте: правитель Вондетуаль умер 2026-12-06 08:54 (возраст 103), уведомления 883 (требуется передача власти), 884 (смерть правителя) и 919 (выборы прошли без участия) отправлены аккаунту 33 и прочитаны в 09:23. Событие выборов 14 было создано и разрешено в одну и ту же секунду — окна для выбора кандидата игрок не получил. Это отдельное UX-замечание, в этой задаче не менялось.
- Выпущен релиз `family-registry-20261211` (validate OK, nginx переключён, предыдущий `registration-settings-20261210` сохранён). Обновлены `supabase/schema.sql`, `docs/fauxlore.md`, `PROJECT_MAP.md`.

## 2026.12.10.5 — 2026-12-10

### Настройки регистрации государства

- Стартовый лимит провинций поднят с 10 до **15**. Число провинций, стартовая казна и престиж теперь хранятся в `_settings` (ключ `registration`) и редактируются в Мастерской → «Анкеты»; поля заполняются текущими значениями (15 / 15 000 G / 10 ОП).
- `fauxlore.registration_settings()` — единый источник настроек (значения по умолчанию 15 / 15 000 / 10). `registration_api` проверяет количество провинций по настройке, создаёт государство с казной и престижем из настроек, отдаёт их в уведомлении и ответе; добавлены GET `registration/settings` и GET/PATCH `admin/registration/settings` (валидация: провинций 1–100, казна 0–1 000 000 000, престиж 0–1 000 000).
- `validate_state_application_connectivity` проверяет связность по тому же лимиту; ограничение `state_applications_province_ids_check` расширено до 1–100 (исторические анкеты с 5 провинциями сохранены).
- Публичный маршрутизатор `public.fauxlore_api` пропускает новые пути.
- Клиент: анкета показывает «X из N», выбор на карте останавливается на N, тексты и подсказки динамические. В Мастерской на вкладке «Анкеты» появился блок «Регистрация государства» с тремя полями и сохранением через `admin/registration/settings`.
- Миграции `20261210170000_registration_settings.sql`, `20261210171000_registration_limit_15.sql`, `20261210172000_registration_api_route.sql` применены к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261210T134911Z-pre-regsettings.dump`.
- Тест `tools/test_ten_province_applications.sql` (переписан под настройки) пройден: PATCH 7/12345/3, чтение игроком, отказ анкете с 6 провинциями при лимите 7. HTTP-проверка `registration/settings` возвращает 15 / 15000 / 10.
- Выпущен релиз `registration-settings-20261210`: `tools/validate_release.mjs` — OK, каталог выложен в `/opt/fauxlore/releases`, nginx переключён после `nginx -t`; предыдущий релиз `garrison-verdict-20261208` сохранён для отката.
- Обновлены `supabase/schema.sql`, `docs/fauxlore.md`, `PROJECT_MAP.md`. Клиент изменён, релиз выпущен.

## 2026.12.10.4 — 2026-12-10

### Вкладки раздела «Государство»: рейтинг и проекции

- Вкладка «Рейтинг» не открывалась: `state_rankings()` выполнялась ~45 с, мост `/api/rpc` обрывал запрос по таймауту и отдавал 502. Причина — два вызова полных `state_indicators()` на каждое государство (30 вызовов по 2–4 с).
- Добавлена функция `fauxlore.state_land_totals(state)` — единый источник населения, развития, числа провинций и городского населения. Её используют и `state_indicators_base_cached_loyalties` (вместо собственного агрегата), и `state_rankings` (один вызов на государство вместо двух полных индикаторов).
- Проверка: хеши `state_indicators` для всех 15 государств и JSON `state_rankings` до и после совпадают. Рейтинг: 45 с и 502 → **~6 с**, HTTP 200.
- Проекции экономики и торговли: торговые детали (`trade-overview`, `trade-duty`, `estate-tax-rates`, `resource-forecast`, `tax-forecast`) кэшируются в сервисе на 120 с по ревизии, как индикаторы и источник карты. Тёплая загрузка: экономика 6–10 с → **0,36 с**, торговля 6 с → **0,39 с**. Первая загрузка после смены ревизии остаётся ~10 с.
- Осталось тяжёлым: производство в рейтинге (`province_slot_output` для 295 слотов — 5,85 с) и холодная сборка проекции (по-провинциальные `province_slot_output`/`province_value_for_state`). Следующий шаг — оптимизация этих функций.
- Миграция `20261210160000_state_rankings_perf.sql` применена после бэкапа `fauxlore_production_candidate-20261210T112101Z-pre-rankingperf.dump`. `vps/province_projection.py` выложен в `/opt/fauxlore-auth`, сервис `fauxlore-rpc-production` перезапущен (active).
- `supabase/schema.sql` обновлён. Клиент не менялся, новый web-релиз не выпускался: изменение только в RPC-сервисе и БД.

## 2026.12.10.3 — 2026-12-10

### Ускорение содержания гарнизонов и портов

- `charge_garrison_before_turn`: стоимость каждого объекта считается один раз (раньше `garrison_site_upkeep` вызывался до трёх раз на объект), начисления собираются в массивы и применяются пакетно. Отчёт `turn_economy_reports` больше не перезаписывается целиком для каждого государства — один общий `UPDATE` с патчами.
- `charge_port_upkeep_before_turn`: расходы считаются без записи, казна, журнал и профиль обновляются пакетно, отчёт — одним `UPDATE`. Проверка наличия казны перенесена до записей.
- Замеры на копии: гарнизоны 7,6 → **1,84 с**, порты 2,5 → **0,23 с**. Суммарно по замеренным триггерам ход ускорился с ~154 с до ~11 с.
- Проверка данных: за ход создаются 5 записей `garrison_charges` и 5 патчей отчёта (гарнизон, укрепления, плательщики, `army_upkeep`), 8 портов получают `port_upkeep` и `closing_treasury`.
- Миграция `20261210150000_turn_performance_3.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261210T110446Z-pre-turnperf3.dump`.
- `supabase/schema.sql` обновлён. Клиент не менялся, релиз не выпускался.

## 2026.12.10.2 — 2026-12-10

### Ускорение обработки хода

- Причина: каждый `UPDATE` внутри циклов сбрасывал кэш планов, и следующий вызов `state_permanent_modifier_total` (→ `state_permanent_modifiers` → `state_permanent_modifiers_base`) пересобирал план ~300 мс. Замеры на копии базы: 188 вызовов без записи — 0,55 с, те же вызовы с `UPDATE` после каждого — 63 с.
- `state_permanent_modifier_total` разделена на обёртку и `state_permanent_modifier_total_ctx`: проверка лояльности считается один раз на государство, а не на каждую провинцию. Развитие считает рост без записи и применяет одним `UPDATE`.
- `process_province_assimilation` переписана в два прохода: расчёт решений без записи, затем пакетное обновление провинций и конверсий.
- `advance_colonization_missions` заранее считает стоимость и срок миссий, затем применяет изменения.
- `apply_permanent_prestige_on_turn` собирает изменения и обновляет государства одним `UPDATE`.
- Замеры на копии: развитие 75,5 → 3,8 с; ассимиляция 41,6 → 0,8 с; колонизация 21,3 → 4,1 с; престиж 4,5 → 0,09 с. Остались гарнизоны (~7,6 с) и порты (~2,5 с) — следующий шаг.
- Миграции `20261210130000_turn_performance.sql` и `20261210140000_turn_performance_2.sql` применены к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261210T105905Z-pre-turnperf.dump`.
- Тест `tools/test_assimilation_status_recalc.sql` пройден на проде; `process_province_assimilation` на проде — 0,88 с.
- `supabase/schema.sql` обновлён. Клиент не менялся, релиз не выпускался.

## 2026.12.10.1 — 2026-12-10

### Смена статуса расы/религии влияет на идущую ассимиляцию

- Причина: `process_province_assimilation` задавал срок один раз при старте (`assimilation_duration(status)`), а `group_status_api` менял только `state_group_politics.status`. Поэтому «Истребление» (5 ходов) не ускоряло ассимиляцию, начатую под «Невмешательством» (30 ходов).
- Добавлены служебные поля `race_assimilation_duration_applied` / `religion_assimilation_duration_applied`. Каждый ход срок сверяется с текущим статусом; при изменении остаток сдвигается на разницу `новый_срок − старый_срок` (минимум 1), прошедшие ходы засчитываются. Работает для рас и религий и для любого пути смены статуса (игрок, событие, смена правителя).
- Ручная установка срока администратором (`set_province_assimilation`) сбрасывает сохранённый срок: следующий ход инициализирует его по текущему статусу без сдвига.
- Разовая миграция восстановила старый срок по остатку и пересчитала данные: провинции под «Истреблением» (6 религиозных, включая 1286 и 1402) получили остаток 1 ход, «Невмешательство» и «Признание» не изменились.
- Миграция `supabase/migrations/20261210120000_assimilation_status_recalc.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261210T100928Z-pre-assimilation.dump`.
- Тест `tools/test_assimilation_status_recalc.sql` пройден: «Истребление» ускоряет, «Признание» замедляет, при остатке 1 религия ассимилируется.
- `supabase/schema.sql`, `docs/fauxlore.md` обновлены.
- Клиентский код не менялся, поэтому новый релиз не выпускался: изменение целиком серверное и уже применено миграцией.

## 2026.12.08.1 — 2026-12-08

### Содержание укреплений, Судья на Стене и окно вердикта

- Базовое содержание удвоено: форты 100/200/300/400 → **200/400/600/800 G**, городские стены 300/500/700 → **600/1000/1400 G**, порт 200 → **400 G за ход**. Компенсации `free_fort`/`free_wall` тоже удвоены (300 → 600), поэтому стартовые бесплатные укрепления остались бесплатными.
- Если гарнизон провинции типа «Регион» заполнен меньше чем на 30% от `garrison_capacity`, содержание её форта и стен растёт в 1,5 раза. Городские и столичная крепости надбавку не платят; содержание войск не меняется. Расчёт остаётся в `garrison_site_upkeep`, поэтому надбавка автоматически попадает в финансовый прогноз и военный снимок.
- `wall_api('list')` возвращает для каждого поста `judge` (назначенный судья, а если его нет — администратор) и `judge_is_admin`. В шапке поста справа показывается «Судья: …» или «Администратор: …»; для постов администратора плашка не выводится.
- В окне вердикта модификаторы сгруппированы по смыслу эффекта (государство и экономика, сословия, расы и религии, военное дело, гарнизоны и укрепления, торговля и ресурсы, престиж и займы, колонизация) через `optgroup`, внутри группы — по алфавиту. В каждой строке эффекта добавлен поиск по названию.
- В карточке государства при вердикте показывается Престиж (ОП), а под полем расхода Престижа — доступный запас для выбранного государства.
- Миграция `supabase/migrations/20261208120000_garrison_upkeep_and_wall_judge.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261208T085425Z-pre-garrison.dump`.
- Тесты `tools/test_garrison_upkeep_wall_judge.sql` и `tools/test_modifier_groups.mjs` пройдены.
- `supabase/schema.sql`, `docs/fauxlore.md`, `PROJECT_MAP.md` обновлены.
- Релиз `garrison-verdict-20261208`.

## 2026.12.06.7 — 2026-12-06

### Панель колонизации больше не сжимается после открытия

- Настоящая причина обрезки: `layoutPanels()` в `ui.js` через `ResizeObserver` ставил панели inline `style.width = min(310px, …)`, если она пересекается со шкалой масштаба. Открытая форма колонизации (720 px) пересекается со шкалой всегда, поэтому через мгновение после открытия панель сжималась до 310 px, а колонка формы обрезалась `overflow: hidden`.
- Исправление: `layoutPanels()` больше не подгоняет ширину панели, пока у неё есть класс `colonization-open` (форма колонизации и завоевания). Шкала масштаба на это время скрывается правилом `.selection.colonization-open~#map-scale`, чтобы не конфликтовать с формой.
- Проверка на живой странице через DevTools-протокол: до фикса сразу после открытия панель 720 px, через 1,5 с — 310 px (форма 280 px, обрезана); после фикса и через 1,5 с панель остаётся 720 px, форма 418 px, `inlineWidth` пустой. На 700 px — один столбец, панель 612 px, форма 610 px.
- Релиз `colonization-panel-20261206`.

## 2026.12.06.6 — 2026-12-06

### Панель колонизации больше не выходит за правый край

- Ширина панели больше не считается через `100vw`: она привязана к `left:12px` и `right:76px` с `width:auto` и `max-width:720px`. Даже если браузер считает `100vw` больше видимой области, панель физически не может выйти за правый край; `right:76px` сохраняет зазор под правый док.
- Порог перехода в один столбец поднят с 650 до 760 px: на окнах 650–760 форма теперь занимает всю ширину панели, а не сжимается в узкую колонку.
- Проверка на стенде с точной шириной viewport: 360, 500, 700, 760, 800, 1000, 1280 — панель и форма целиком внутри окна, крестик не перекрыт доком.
- Релиз `panel-fit-20261206`.

## 2026.12.06.5 — 2026-12-06

### Карточка провинции и тайлы карты для Safari

- Панель колонизации больше не обрезается на невысоких окнах: `max-height: calc(100dvh - 24px)` вместо `60dvh`, снят внутренний предел `56dvh` у колонки формы. На 1280×500 кнопка «Отправить миссию» теперь видна без прокрутки.
- Панель провинции и панель колонизации оставляют место правому доку (`width: min(…, calc(100vw - 76px))`). На узких телефонах (360–375 px) кнопки дока больше не перекрывают крестик закрытия — это же требуется правилом `docs/ui_new.md` «раскрытая панель не закрывает управление».
- Тайлы карты на WebKit (Safari, Chrome iOS) декодируются через `<img>` вместо `createImageBitmap`: WebKit премножит RGB на альфу и игнорирует `premultiplyAlpha`, из-за чего пиксели с `alpha=0` превращаются в id 0 — море становится чёрным, а часть суши получает цвет моря. Chromium остаётся на быстром `createImageBitmap`; `UNPACK_PREMULTIPLY_ALPHA_WEBGL` явно выключен перед загрузкой.
- Проверка: headless-тест подтвердил, что оба пути загрузки сохраняют RGBA при `alpha=0` (Chromium); вёрстка проверена скриншотами 360/375/1280×500; live-карта в Chromium рендерится без ошибок консоли.
- Релиз `safari-tiles-20261206`.

## 2026.12.06.4 — 2026-12-06

### Убрано дублирование проверки морского маршрута

- Из `ui.js` удалена клиентская функция `seaColonizationReachable` и её вызов: BFS по морским провинциям с лимитом 40 шагов дублировал серверное правило и мог ошибочно скрывать кнопку. Все 1065 морских провинций карты образуют один связный компонент, поэтому проверка не давала полезного результата, кроме ложных отказов.
- Кнопка «Морская колонизация» теперь показывается по отображаемым данным: береговая нейтральная провинция и свободная флотилия с адмиралом. Выполнимость маршрута проверяет только `colonization_api` на сервере.
- Удалён `docs/server-boundary.md`: его формулировки (Edge Function, `service_role`) устарели, а правило границы клиент/сервер уже закреплено в `AGENTS.md` и `ARCHITECTURE.md`.
- `docs/single_source_boundary.md`: исключение переписано под фактическое состояние — расчёт `calculateProvinceEconomy` выполняется серверным projection-воркером, браузер получает готовые значения.
- `PROJECT_MAP.md` и `ARCHITECTURE.md` обновлены: убран удалённый документ, раздел расхождений сокращён до фактического состояния.
- Релиз `colonization-sea-20261206`. Проверено: `index.html`, `ui.js` и `viewer.js` отдают 200, в live-`ui.js` нет `seaColonizationReachable`, все production-сервисы активны; на VPS остались текущий и предыдущий релизы, `/tmp` очищен.

## 2026.12.06.3 — 2026-12-06

### Чистка устаревших файлов и хранилищ

- Из репозитория удалены исторические документы, расходившиеся с live-состоянием: `README.md`, `ДЛЯ CODEX.md`, `CODEX_НА_ДРУГОМ_УСТРОЙСТВЕ.md`, `VPS_ПЛАН_ЗАПУСКА.md`, `docs/Fauxlore_Mechanics_2026-11-29.docx`, а также неиспользуемый `map-preview.png`.
- `PROJECT_MAP.md` и `ARCHITECTURE.md` обновлены: убраны ссылки на удалённые документы, раздел расхождений переписан под фактическое состояние; действующими описаниями назначены `PROJECT_MAP.md`, `ARCHITECTURE.md`, `AGENTS.md`, `docs/fauxlore.md`, `docs/ui_new.md`.
- Локальный `.local/` очищен полностью (1,29 ГБ, 8811 файлов): старые сборки, архивы релизов, одноразовые SQL/SH-скрипты, стенд Playwright `.local/pw` вместе со служебными скриптами (при необходимости стенд собирается заново; см. `AGENTS.md`).
- На VPS удалены: 130 старых релизов (оставлены `colonization-cost-20261206` и `siege-formations-20261205` для отката, 483 → 8 МБ), 692 временных файла из `/tmp` (299 МБ), `.bak`-копии кода в `/opt/fauxlore-auth` и `/opt/fauxlore-projection`, старые копии конфига nginx (оставлена последняя); дампы БД 8 → 3 (283 → 110 МБ).
- Проверка после чистки: `https://sixiemeterre.ru/`, `ui.js` и `viewer.js` отдают 200, все четыре production-сервиса активны, текущий релиз и конфиг nginx не тронуты.

## 2026.12.06.2 — 2026-12-06

### Карта проекта, архитектура и правила документации

- Добавлен `PROJECT_MAP.md`: файлы клиента, сервера, БД, инструментов и документации, экспорты модулей, прямые зависимости, быстрый поиск по задачам, отметки «прод / тест / история».
- Добавлен `ARCHITECTURE.md`: схема «браузер → nginx → сервисы → PostgreSQL», потоки RPC, проекций и входа, модель доступа, выпуск релизов и список проверенных расхождений документации с live-состоянием.
- В `AGENTS.md` добавлены разделы «Документация» (изучать карту до правок, не перечитывать проект целиком, проверять существующие реализации, обновлять документы, не писать предположения как факты, сообщать о противоречиях) и «Чистота репозитория, локального хранилища и сервера».
- Проверка: сверка с live-конфигом nginx, unit-файлами systemd, конфигом PostgREST, схемами БД, составом релиза и `git ls-files`.

## 2026.12.06.1 — 2026-12-06

### Минимальная ставка колонизации приходит с сервера

- Диалог колонизации жёстко зашивал базу 1 200 / 2 400 G, а сервер считает её с модификатором `colonization_cost` («Металлы» +20% у 10 государств). Предпросмотр уходил с 1 200 G и получал `22023` → 400 «Минимум для миссии: 1 440 G и 50 рекрутов».
- `colonization_api('modifiers')` теперь возвращает `gold_base`, `gold_cost`, `recruits_min` и `sea`; расчёт остаётся на сервере.
- `ui.js`: поле «Золото» и подсказка «Минимум … G» берут значение из ответа сервера; полный предпросмотр запускается только после получения базы; введённое игроком значение не перетирается, если оно не ниже минимума.
- `admin_modifiers_api('snapshot')` для игрока без роли судьи возвращает пустой снимок вместо `42501`, поэтому проверка судейского доступа при загрузке страницы больше не даёт 403 и ошибку в консоли. Остальные действия по-прежнему требуют роль.
- Миграция `supabase/migrations/20261206120000_colonization_gold_base_and_judge_snapshot.sql` применена к `fauxlore_production_candidate` после бэкапа `fauxlore_production_candidate-20261206T102309Z-pre-colonization.dump`.
- Тест `tools/test_colonization_cost_base.sql` проверяет базу 1 440 G, отказ на 1 200 G, пустой снимок для игрока и снимок для судьи — пройден.
- `supabase/schema.sql` обновлён.
- Релиз `colonization-cost-20261206`.

## 2026.12.05.78 — 2026-12-05

### Формирования в карточке осады

- Список формирований раньше брался только из `visibleFormations`, которые приходят с карты; у игрока он мог быть пуст.
- Теперь при пустом списке карточка запрашивает `militaryApi('snapshot', stateId)` и берёт активные сухопутные формирования оттуда.
- Если формирований действительно нет, показывается сообщение «Нет доступных сухопутных формирований» и подсказка сформировать армию.
- Релиз `siege-formations-20261205`.
- Проверено: live-`ui.js` содержит fallback и запрос snapshot.

## 2026.12.05.77 — 2026-12-05

### Игрок может открыть карточку крепости

- Раньше маркер открывался только через `canRenameMarker`: нейтральная крепость и чужая крепость были недоступны игроку.
- Теперь маркеры `fortress`, `capital` и `city` открываются любому авторизованному игроку.
- Карточка показывает гарнизон и блок осады; старт осады доступен, если у игрока есть государство и формирования.
- Релиз `siege-click-20261205`.
- Проверено: сайт отдаёт этот тег, `viewer.js` содержит `canOpenMarker`.

## 2026.12.05.76 — 2026-12-05

### Описание текущих осад в fauxlore.md

- Раздел «Гарнизоны и осады» переписан под фактическую реализацию.
- Убраны четыре сезонные фазы и множители старой версии.
- Описаны:
  - старт осады игроком и выбор формирований;
  - 12 осадных месяцев и перенос года;
  - БД, снабжение, погода и события;
  - стоимости и условия действий;
  - снаряжение и орудия;
  - три этапа штурма;
  - потери и обнуление гарнизона при захвате.
- Файл: `docs/fauxlore.md`, раздел «Гарнизоны и осады».

## 2026.12.05.75 — 2026-12-05

### Гарнизон не переходит атакующему

- При успешном захвате `garrison_units` провинции удаляются.
- `garrison_sites` остаётся и переходит атакующему как крепость без гарнизона.
- Тест захвата проверяет, что гарнизон обнулён.
- Шесть тестов и schema-тесты проходят.
- `supabase/schema.sql` обновлён.

## 2026.12.05.74 — 2026-12-05

### Игрок начинает осаду, захват передаёт крепость

- Игрок с государством может открыть карточку нейтральной крепости и начать осаду.
- В стартовой форме выбираются свои сухопутные формирования.
- Без выбранных формирований старт блокируется.
- API действий проверяет сторону: атакующий должен владеть государством атаки, защитник — государством защиты; нейтральный защитник доступен только судье.
- При захвате:
  - маркер крепости переходит атакующему;
  - провинция получает государство атакующего;
  - `garrison_sites` переходит атакующему;
  - пишется запись в журнал.
- Добавлен `tools/test_siege_capture.sql`.
- Шесть тестов и schema-тесты проходят.
- `supabase/schema.sql` обновлён.
- Релиз `siege-player-final-20261205`.

## 2026.12.05.73 — 2026-12-05

### Последние расхождения

- Фаерболы ограничены тремя применениями на год осады; счётчик сбрасывается при смене года.
- Событие 16 при выборе вылазки наносит 1–15 потерь БД, как вылазка.
- Несколько действий за месяц сохраняются в `attacker_actions` и `defender_actions`, а не только в истории.
- Добавлен тест нескольких действий.
- Пять тестов и schema-тесты проходят.
- `supabase/schema.sql` обновлён.

## 2026.12.05.72 — 2026-12-05

### Условия действий и орудия защиты

- «Закопать ров» накапливает +10 за неудачу; успех при броске + накопление ≥85.
- «Контрподкоп» накапливает +5 за неудачу; успех при броске + накопление ≥90.
- «Отравить источники воды» требует реку.
- «Зажечь стены» ограничено фортом и крепостями 1–2 уровня.
- «Ограбить местных» запрещён после выжигания и после двух применений.
- У осады появились `ditch_progress`, `counter_progress`, `loot_count`, `burned`.
- Добавлены `defender_engines` и API `admin/sieges/{id}/engines`.
- Орудия защиты дают +200 мощи к обороне и настраиваются судьёй в карточке.
- Все четыре теста и schema-тесты проходят.
- `supabase/schema.sql` обновлён.
- Релиз `siege-defender-20261205`.
- Остались редкие ограничения вроде лимита фаерболов по годам.

## 2026.12.05.71 — 2026-12-05

### Реальные потери и история действий

- Добавлена `siege_actions`: каждое действие стороны сохраняется отдельно, без перезаписи месячной записи.
- `siege_casualties` получила `unit_id`.
- Потери штурмового этапа применяются к реальным `garrison_units` и `military_formation_units`.
- Осадные и артиллерийские орудия исключены из мощи штурма.
- Магическая болезнь сохраняется в `mage_disabled` и блокирует повторные фаерболы.
- Исправлена вставка потерь с `unit_id`.
- Все четыре теста и schema-тесты проходят.
- Остались отдельные условия действий (река, уровень крепости, лимиты грабежа) и орудия защитника.

## 2026.12.05.70 — 2026-12-05

### Финальный прогон после новых действий

- Прогнаны все четыре теста:
  - 12-месячный цикл — PASS;
  - три этапа штурма — PASS;
  - события и пороги снабжения — PASS;
  - снаряжение и условия — PASS.
- Schema-тесты — PASS.
- Все транзакции откатились, live-данные не изменены.
- Проверен релиз `siege-fireball-20261205`.

## 2026.12.05.69 — 2026-12-05

### Расплавление стен фаерболами

- Действие стоит 1 ОП.
- Требует чистокровных магов или чаромагов в формированиях атакующего.
- Бросок +5 за каждого чистокровного мага и +1 за чаромага.
- При результате 90+ пробивается брешь.
- При результате 10 и меньше маги страдают от магической болезни.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-fireball-20261205`.
- Осталась финальная сверка с документом и полный прогон тестов.

## 2026.12.05.68 — 2026-12-05

### Починка осадных орудий

- У снаряжения появился счётчик `damaged`.
- Уничтоженное орудие переходит в повреждённые, а не исчезает.
- Действие «Починить осадные орудия» стоит 300 G и восстанавливает одно орудие.
- Без повреждённых орудий действие отклоняется.
- Добавлено в карточку осады.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-repair-20261205`.
- Осталось расплавление стен фаерболами и финальная сверка.

## 2026.12.05.67 — 2026-12-05

### Заражение и санитарные меры

- «Заразить крепость» стоит 2 ОП и требует требушет.
- Бросок >50 заражает крепость: −10 снабжения и +1% потерь в ход.
- Бросок <10 заражает лагерь атакующего.
- «Санитарные меры» стоят 5 ОП и 1 500 G, снимают заражение лагеря, но дают −3 БД.
- Заражение добавляет +1% потерь в ход при утверждении месяца.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-disease-20261205`.
- Остались починка орудий и расплавление стен.

## 2026.12.05.66 — 2026-12-05

### Децимация

- Добавлено действие «Децимация» за 6 ОП.
- Доступно только при БД атаки ниже 40%.
- Даёт +15 БД атаки.
- При БД 40% и выше сервер отклоняет действие.
- Добавлено в карточку осады.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-decimation-20261205`.
- Остались заражение, санитарные меры и починка орудий.

## 2026.12.05.65 — 2026-12-05

### Финальный прогон осад

- Одновременно пройдены четыре теста:
  - 12-месячный цикл;
  - три этапа штурма;
  - события и пороги снабжения;
  - снаряжение и условия бреши/ворот.
- Все транзакции откатились, live-данные не изменены.
- Schema-тесты проходят.
- Записи и миграции серии осад сведены в `changes-updates.md`.

## 2026.12.05.64 — 2026-12-05

### Тест снаряжения и условий

- Добавлен `tools/test_siege_equipment.sql`.
- Проверяется:
  - закупка требушета;
  - бросок бреши и запись в журнал;
  - закупка тарана и выбивание ворот;
  - запрет выбивания ворот без тарана.
- Тест пройден, транзакция откатывается.

## 2026.12.05.63 — 2026-12-05

### Порог бреши по типу орудия

- Добавлены `siege_breach_threshold` и `siege_breach_bonus`.
- Порог:
  - бомбарда — 30;
  - кулеврина — 50;
  - требушет — 70.
- Бонус к броску: требушет +1, кулеврина +3, бомбарда +10 за единицу.
- `siege_api` использует эти функции вместо фиксированного >70.
- Сквозной тест 12 месяцев пройден; schema-тесты проходят.
- `supabase/schema.sql` обновлён.
- Остались точные потери остальных действий и условия событий.

## 2026.12.05.62 — 2026-12-05

### Полный прогон тестов осады

- Одновременно прогнаны:
  - `test_siege_cycle.sql`;
  - `test_siege_assault.sql`;
  - `test_siege_events.sql`.
- Результаты:
  - 12-месячный цикл — PASS;
  - три этапа штурма — PASS;
  - ограничения действий и пороги снабжения — PASS.
- Все транзакции откатились, live-данные не изменены.
- Остались точечные формулы потерь и финальная сверка с документом.

## 2026.12.05.61 — 2026-12-05

### Тест событий и ограничений

- Добавлен `tools/test_siege_events.sql`.
- Проверяется:
  - запрет действия при нуле доступных действий;
  - запись вылазки в журнал с бонусом события;
  - срабатывание порога снабжения 15% при утверждении месяца.
- Все проверки пройдены, транзакция откатывается.
- Остались точные формулы потерь и полные условия событий.

## 2026.12.05.60 — 2026-12-05

### Урон орудиям при вылазке

- Успешная вылазка с результатом 90+ повреждает одно осадное орудие атакующего.
- Повреждается требушет, кулеврина или бомбарда.
- Событие пишется в журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полные условия событий 8/10/16 и точные потери остальных действий.

## 2026.12.05.59 — 2026-12-05

### Потери ночной вылазки и поджога

- Ночная вылазка бросает куб: при результате ниже 70 защита теряет 2 БД.
- При 70+ снабжение атаки снижается на 3.
- Поджог стен сразу наносит атаке 0–2 потери БД.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались события 8/10/16 и урон орудиям защитников.

## 2026.12.05.58 — 2026-12-05

### Потери от вылазки

- Вылазка учитывает бонус события 8.
- 90+ — потери атаке 1–15.
- 80+ — 1–10.
- 50+ — 1–5.
- Провал — защита теряет 5 БД.
- Результат пишется в журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались ночная вылазка, поджог, события и урон орудиям.

## 2026.12.05.57 — 2026-12-05

### Потери от конкретных действий

- «Закопать ров» бросает потери атаке 0–3 и защите 0–1.
- «Ограбить местных» даёт 1–3 потери атаке.
- «Выжигание окрестностей» даёт 1–10 потерь атаке.
- Потери сразу снижают БД соответствующей стороны.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные проценты остальных действий и условия событий.

## 2026.12.05.56 — 2026-12-05

### Сквозной тест штурма и фикс финансирования

- Исправлена неоднозначность `balance` в `siege_fund_api`: перевод золота из казны снова работает.
- Добавлен `tools/test_siege_assault.sql`:
  - создание осады;
  - финансирование;
  - закупка лестниц, мантелетов и требушета;
  - прохождение трёх этапов штурма;
  - проверка потерь и журнала.
- Тест пройден, транзакция откатывается.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь и условия событий.

## 2026.12.05.55 — 2026-12-05

### Расход тарана и мантелетов

- При провале выбивания ворот с броском 10 и меньше ломается таран.
- При провале штурмового этапа теряются и лестницы, и мантелеты.
- Потери снаряжения пишутся в журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь и полные условия событий.

## 2026.12.05.54 — 2026-12-05

### Снабжение от местности и реки

- `siege_supply_cost` считает пассивное снабжение по провинции:
  - крепость −3%, город −8%;
  - река +3% обеим сторонам;
  - пустыня −3% защите и −6% атаке;
  - горы −2% / −3%;
  - болота −1% / −3%.
- Утверждение месяца использует расчёт вместо фиксированных 1/3.
- Исправлен тип возврата функции (numeric).
- Сквозной тест 12 месяцев пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь, условия действий и расход снаряжения.

## 2026.12.05.53 — 2026-12-05

### Недостающие действия осады

- «Укрепить лагерь» даёт +5 БД атаки.
- «Закопать ров» бросает куб и пишет результат.
- «Ограбить местных» даёт 1–15 снабжения атаки.
- «Выжигание окрестностей» снижает снабжение защиты на 3 и атаки на 1.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь и условия действий.

## 2026.12.05.52 — 2026-12-05

### Поломка осадных орудий

- При провале «Пробить брешь» с броском 10 и меньше уничтожается одно осадное орудие.
- Уничтожается самое доступное орудие из требушета, кулеврины или бомбарды.
- Событие пишется в журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь, условия действий и расход мантелетов/тарана.

## 2026.12.05.51 — 2026-12-05

### Осадные орудия

- В закупку добавлены требушет, кулеврина и бомбарда.
- Цены: требушет 2 500 G, кулеврина 1 500 G, бомбарда 3 000 G.
- «Пробить брешь» требует хотя бы одно осадное орудие.
- Снаряжение показывается в карточке с правильными названиями.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-artillery-20261205`.
- Остались поломка орудий, точные формулы потерь и условия действий.

## 2026.12.05.50 — 2026-12-05

### Бонусы событий к вылазке и штурму

- Событие 8 даёт +20 к броску вылазки защитников.
- Событие 10 даёт +15 к броску штурма.
- Бонусы хранятся в кампании и обнуляются следующим событием.
- Вылазка и штурм учитывают эти бонусы.
- Сквозной тест 12 месяцев пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы потерь, условия действий и поломка орудий.

## 2026.12.05.49 — 2026-12-05

### Потери в ход от низкого снабжения

- После срабатывания порога снабжения сторона получает постоянный процент потерь в ход:
  - 50% и 30% — +1%;
  - 15% — +2%;
  - 0% — +3%.
- Потери добавляются к потерям события и погоды при утверждении месяца.
- Сквозной тест 12 месяцев пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные формулы, условия действий и поломка орудий.

## 2026.12.05.48 — 2026-12-05

### Пороги снабжения

- Добавлены `attack_supply_stage` и `defense_supply_stage`.
- При падении снабжения ниже 50/30/15/0 применяется штраф БД один раз за осаду:
  - 50% — −10 БД;
  - 30% — −10 БД;
  - 15% — −15 БД;
  - 0% — −30 БД.
- Каждый порог фиксируется отдельно для атаки и защиты.
- Записи пишутся в журнал осады.
- Сквозной тест 12 месяцев пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались потери в ход от порогов, точные формулы и условия действий.

## 2026.12.05.47 — 2026-12-05

### Потеря лестниц при провале

- При провале второго или третьего этапа штурма теряется одна единица лестниц.
- Потеря пишется в журнал.
- В блоке потерь карточки показывается номер этапа.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-steploss-ui-20261205`.
- Остались точные формулы потерь, поломка орудий и условия действий.

## 2026.12.05.46 — 2026-12-05

### Потери на этапах штурма

- `siege_casualties` получила номер этапа.
- Каждый этап штурма записывает потери атакующего и защитника по типам войск.
- Проценты: подход 3%, прорыв 8%, захват 12% при успехе и 18% при провале.
- Потери видны в общем блоке потерь карточки.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались точные проценты по документу и полные условия действий.

## 2026.12.05.45 — 2026-12-05

### Пошаговый штурм

- У кампании появился `assault_stage` от 0 до 3.
- Добавлен API `my/sieges/{id}/assault-step` с этапами:
  1. подход;
  2. прорыв;
  3. захват.
- Этапы проходятся по порядку; провал откатывает на предыдущий и снижает БД атаки.
- На прорыв влияют бреши, ворота и лестницы.
- Успешный третий этап переводит осаду в `captured`.
- В карточке появилась кнопка следующего этапа.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-assault-steps-20261205`.
- Остались точные формулы потерь и полные условия действий.

## 2026.12.05.44 — 2026-12-05

### Потери от погоды

- `siege_weather` получила потери атаки и защиты по месяцам.
- Утверждение месяца добавляет погодные потери к потерям события.
- Сквозной тест 12 месяцев повторно пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались пошаговый штурм и точные потери по войскам.

## 2026.12.05.43 — 2026-12-05

### Таблица погоды осады

- Добавлена `siege_weather` для трёх климатов и 12 месяцев.
- Значения штрафов БД атаки взяты из документа.
- Утверждение месяца берёт погодную дельту по климату и фактическому месяцу.
- Сквозной тест 12 месяцев повторно пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались потери от погоды, пошаговый штурм и точные формулы потерь.

## 2026.12.05.42 — 2026-12-05

### Условия применения снаряжения

- «Выбить ворота» требует закупленный таран.
- Штурм без брешей и пробитых ворот требует лестницы.
- При отсутствии снаряжения сервер отклоняет действие или штурм.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались пошаговый штурм и точные таблицы потерь.

## 2026.12.05.41 — 2026-12-05

### Закупка снаряжения в карточке

- В карточке активной осады атакующий и администратор видят закупку снаряжения.
- Можно выбрать лестницы, мантелеты или таран и количество.
- Покупка списывает золото из резерва осады и обновляет карточку.
- Добавлены стили для мобильной раскладки.
- Релиз `siege-equipment-ui-20261205`.
- Остались условия применения снаряжения, пошаговый штурм и точные потери.

## 2026.12.05.40 — 2026-12-05

### Осадное снаряжение

- Добавлена `siege_equipment`: лестницы, мантелеты, таран.
- API `my/sieges/{id}/equipment` покупает снаряжение из резерва золота:
  - лестницы — 800 G;
  - мантелеты — 800 G;
  - таран — 1 500 G.
- Мантелеты дают +5 к штурму.
- Снимок осады и карточка показывают закупленное снаряжение.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-equipment-20261205`.
- Остались условия применения снаряжения, пошаговый штурм и точные потери.

## 2026.12.05.39 — 2026-12-05

### Сезон и климат осады

- У кампании появились `start_month` и `climate`.
- Климат определяется по провинции крепости.
- При старте можно выбрать месяц начала.
- В утверждении месяца учитываются сезонные штрафы:
  - холодный климат, ноябрь–март: −10 БД атаки;
  - тропический климат, июнь–сентябрь: −10 БД атаки.
- Карточка показывает климат и месяц старта.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-season-20261205`.
- Остались полные таблицы погоды/потерь, орудия и этапы штурма.

## 2026.12.05.38 — 2026-12-05

### UI бюджета осады

- При старте осады администратор может сразу выделить ОП и золото.
- Выделенные суммы переводятся в резерв осады через `.../fund`.
- В карточке осады показываются резерв и израсходованные ОП/золото.
- Снимок осады отдаёт `reserved_prestige`, `reserved_gold`, `spent_prestige`, `spent_gold`.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-budget-ui-20261205`.
- Остались орудия, этапы штурма, точные потери и погода/климат.

## 2026.12.05.37 — 2026-12-05

### Стоимости действий и лимиты

- Действия теперь списывают ОП/золото из резерва осады через `siege_action_cost`.
- Без достаточного резерва действие отклоняется.
- Проверки лимита действий атакующего/защитника реально применяются перед записью месяца.
- Месяц действия сохраняется с годом осады.
- После успешного штурма возвращается 50% зарезервированных ОП.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Осталось: стартовое финансирование в UI, орудия, этапы штурма и полные формулы потерь.

## 2026.12.05.36 — 2026-12-05

### Бюджет осады

- У кампании появились `reserved_prestige`, `reserved_gold`, `spent_prestige`, `spent_gold`.
- Добавлена `siege_action_cost`: ОП и золото для подкопа, поджога, отравления, грабежа, выжигания и укрепления лагеря.
- Добавлен API `my/sieges/{id}/fund`: переводит ОП и золото из государства в резерв осады, проверяет остаток и пишет журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Осталось списывать стоимости действий из резерва автоматически и возвращать до 50% ОП после успеха.

## 2026.12.05.35 — 2026-12-05

### Событие «Страшный сон коменданта»

- При событии 16 сервер случайно выбирает одно из доступных действий защитника и применяет его:
  - вылазка — −5 БД атаки;
  - ночная вылазка — −3 снабжения атаки;
  - контрподкоп — отменяет подкоп;
  - усиление обороны — +5 БД защиты.
- Результат пишется в журнал.
- Сквозной тест 12 месяцев повторно пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.

## 2026.12.05.34 — 2026-12-05

### Пьянство блокирует действия

- Событие 8 обнуляет действия атакующего на следующий месяц.
- Событие 10 обнуляет действия защитника.
- События 18 и 20 по-прежнему дают два действия соответствующей стороне.
- Сквозной тест 12 месяцев повторно пройден.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались событие 16 и точные ограничения остальных событий.

## 2026.12.05.33 — 2026-12-05

### Сквозной тест 12 месяцев осады

- Добавлен `tools/test_siege_cycle.sql`.
- Тест создаёт осаду, проводит 12 утверждённых месяцев и проверяет:
  - 12 записей месяцев;
  - переход на год осады 2;
  - месяц 1 после перехода;
  - сохранение кампании.
- Все проверки пройдены, транзакция откатывается.
- Коммит с тестом и записью журнала.

## 2026.12.05.32 — 2026-12-05

### Лимит действий в осаде

- Добавлены `attacker_actions_left` и `defender_actions_left`.
- Обычно у стороны одно действие за месяц.
- Событие 18 даёт защитникам 2 действия, событие 20 — атакующим.
- После действия счётчик уменьшается; при нуле сервер отклоняет новое действие.
- В карточке осады показывается остаток действий обеих сторон.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-actions-20261205`.
- Остались сквозной тест 12 месяцев и уточнение событий/потерь.

## 2026.12.05.31 — 2026-12-05

### Журнал особых событий

- События 16, 18, 20 и 25 теперь пишутся отдельными записями в журнал осады:
  - страшный сон коменданта;
  - защитники могут совершить 2 действия;
  - атакующие могут совершить 2 действия;
  - ничего не произошло.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались фактическое ограничение/удвоение действий и сквозной тест 12 месяцев.

## 2026.12.05.30 — 2026-12-05

### Фикс вставки месяца осады

- После добавления года осады вставка `siege_months` не включала `siege_year`, из-за чего утверждение месяца падало.
- Колонка добавлена; утверждение снова работает.
- Проверка: создание осады на 1433 и утверждение месяца вернули запись месяца с годом 1, событием 22, потерей атаки 5 и переходом к месяцу 2.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Коммит `...` (см. Git), запись журнала.

## 2026.12.05.29 — 2026-12-05

### Потери в карточке осады

- В карточке осады появился блок «Потери».
- Показываются потери по каждой стороне и типу войск: сколько потеряно из исходного количества.
- Данные берутся из `siege_casualties` в снимке осады.
- Релиз `siege-loss-ui-20261205`.
- Остались полный перечень событий и ограничений действий.

## 2026.12.05.28 — 2026-12-05

### Потери по типам войск

- Добавлена `siege_casualties`: по каждой стороне, юниту, исходному количеству и потерям.
- Штурм записывает потери по каждому типу войск атакующего и защитника.
- Снимок осады отдаёт `casualties` вместе с журналом.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полный перечень событий и отображение потерь в UI.

## 2026.12.05.27 — 2026-12-05

### Завершение подкопа

- При утверждении месяца прогресс подкопа увеличивается.
- Когда прогресс достигает цели (2 + уровень крепости), осада получает брешь, а подкоп сбрасывается.
- Успешный контрподкоп по-прежнему отменяет подкоп.
- Запись о завершении пишется в журнал осады.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полный перечень событий и точное распределение потерь по войскам.

## 2026.12.05.26 — 2026-12-05

### Специальные действия осады

- «Начать подкоп» задаёт цель по уровню крепости и запускает прогресс.
- «Зажечь стены» бросает куб: >50 — брешь, >90 — две бреши и −5 БД защиты.
- «Отравить источники воды»: −5 снабжения защиты, −1 снабжения атаки.
- «Ночная вылазка»: −3 снабжения атаки.
- «Контрподкоп»: при ≥90 отменяет подкоп.
- «Усилить оборону»: +5 БД защиты.
- Добавлены поля `undermine_progress` и `undermine_target`.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались завершение подкопа в утверждении месяца и полный перечень событий.

## 2026.12.05.25 — 2026-12-05

### Немедленные эффекты действий осады

- «Пробить брешь» бросает куб: >70 добавляет брешь, иначе пишет неудачу.
- «Выбить ворота» бросает куб: >50 ломает ворота.
- «Совершить вылазку» бросает куб: ≥50 снижает БД атаки на 5.
- Результаты пишутся отдельными записями в журнал осады.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полный перечень событий, подкоп/поджог/отравление воды и точные потери по юнитам.

## 2026.12.05.24 — 2026-12-05

### Мощь юнитов в штурме

- Добавлена `unit_siege_power` со значениями из документа: копейщик 2, лучник 3, арбалетчик 4, пищальник 5, пикинёр 3, тяжёлый пехотинец 4, лёгкий всадник 2, конный лучник 3, жандарм 5, чистокровный маг 40, чаромаг 20, осадные/арт. орудия 150–500.
- Штурм считает мощь атакующих и гарнизона по этим коэффициентам, а не по численности.
- Защитники получают +20% мощи.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полный перечень событий/ограничений и отдельные эффекты действий.

## 2026.12.05.23 — 2026-12-05

### Перенос осады на следующий год

- У кампании появился `siege_year`; месяцы осады теперь учитывают год.
- После 12-го месяца осада не завершается автоматически, а переходит на следующий год с сохранением БД, снабжения, брешей и потерь.
- Уникальность месяцев — по году и номеру месяца.
- В карточке осады отображается год и месяц.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-year-20261205`.
- Остались полный перечень событий/ограничений и точный расчёт мощи.

## 2026.12.05.22 — 2026-12-05

### Панель судьи по осадам

- В «Мастерской → Военное дело» добавлен блок «Осады».
- Судья видит все активные осады: провинцию, месяц, БД атаки/защиты и статус.
- Кнопка «Утвердить» проводит месяц с серверными бросками и обновляет список.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-judge-20261205`.
- Остались перенос осады на следующий год и полный перечень событий/ограничений.

## 2026.12.05.21 — 2026-12-05

### События осады

- Утверждение месяца учитывает дополнительные события:
  - непогода: −8 БД атаки, −4 БД защиты;
  - крысы в амбаре: −5 снабжения защиты;
  - фураж в болоте: −5 снабжения атаки;
  - пьянство и старцы: изменения БД;
  - пожары: +5% потерь соответствующей стороне.
- Пассивное снабжение вынесено в отдельные дельты и больше не дублируется в обновлении.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались полный перечень событий, панель судьи и перенос осады на следующий год.

## 2026.12.05.20 — 2026-12-05

### Ограничение действий осады

- Сервер принимает только действия из списка документа:
  - атакующий: укрепить лагерь, закопать ров, пробить брешь, выбить ворота, подкоп, поджог стен, отравление воды, грабёж, выжигание окрестностей;
  - защитник: вылазка, ночная вылазка, контрподкоп, усиление обороны.
- Неизвестное действие отклоняется до записи в месяц и журнал.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остались события/потери по полному документу, панель судьи и перенос осады на следующий год.

## 2026.12.05.19 — 2026-12-05

### Штурм крепости

- Добавлен API `siege_assault_api`.
- Штурм доступен атакующей стороне и администратору.
- Учитываются бреши и ворота, численность атакующих формирований и гарнизона.
- Сервер бросает куб, применяет бонусы, потери и меняет БД.
- Успех переводит осаду в `captured`, неудача оставляет `active`.
- Результат пишется в журнал осады.
- В карточке осады появилась кнопка «Штурм» с подтверждением.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `siege-assault-20261205`.
- Осталось: полный набор действий/событий по документу, панель судьи со всеми осадами, перенос незавершённой осады на следующий год.

## 2026.12.05.18 — 2026-12-05

### UI осады в карточке крепости

- В карточке маркера крепости/города/столицы появился блок осады.
- Администратор может начать осаду, выбрать действие стороны и утвердить месяц.
- Атакующий/защитник видят БД, снабжение, бреши, ворота и последние записи журнала.
- Действия сохраняются на текущий месяц; утверждение судьи запускает броски и меняет состояние.
- Добавлены адаптивные стили для мобильной карточки.
- Релиз `siege-ui-20261205`.
- Проверка: развёрнутый `ui.js` содержит панель осады; создание осады через API проверено ранее.
- Следующий этап: штурм (бреши/ворота/лестницы/мощь) и отдельная панель судьи.

## 2026.12.05.17 — 2026-12-05

### API осад

- Добавлен `siege_api`: создание осады, получение снимка, действие стороны, утверждение хода судьёй.
- Создание фиксирует провинцию, атакующего, защитника, формирования, гарнизон, уровень крепости, год и ход.
- Действия атакующего/защитника сохраняются на текущий месяц; повторный ход обновляет свою сторону.
- Утверждение судьёй бросает событие и БД, меняет мораль и снабжение, фиксирует потери и пишет подробный лог.
- Осада завершается при БД защиты ниже 20% (взята) или БД атаки ниже 30% (отбита).
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Проверка: создание осады на провинции 1433 вернуло кампанию с уровнем 1 и пустым гарнизоном.
- Следующий этап: UI осады/штурма в карточке крепости и панель судьи.

## 2026.12.05.16 — 2026-12-05

### Фундамент осад и штурмов

- Добавлены таблицы `siege_campaigns`, `siege_months`, `siege_log`.
- Кампания хранит крепость, атакующего, защитника, 12 месяцев, БД, снабжение, бреши, ворота, статус и утверждение судьи.
- `siege_months` фиксирует действия сторон, броски событий/БД, потери и детали каждого месяца.
- `siege_log` — отдельный журнал действий, событий, потерь и изменений параметров.
- Активная осада — одна на провинцию; журнал и месяцы удаляются вместе с кампанией.
- Миграция: `20261205220000_siege_foundation.sql`.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Следующие этапы: API осады, броски/снабжение/события, штурм, UI и лог для судьи.

## 2026.12.05.15 — 2026-12-05

### Администрирование нейтральных крепостей

- В карточке маркера нейтральной крепости у администратора появился блок редактирования:
  - уровень крепости 0–4;
  - гарнизон по юнитам с отображением лимита.
- Лимит проверяется и на клиенте, и на сервере; превысить его нельзя даже администратору.
- При первом сохранении создаётся нейтральный `garrison_sites` с `state_id = null`; содержание таких крепостей и гарнизонов не начисляется, потому что расчёт содержания идёт только по государствам.
- API: `neutral_fortress_api`, маршрут `admin/provinces/{id}/neutral-fortress`.
- Миграции: `20261205210000_neutral_fortress_admin.sql`, `20261205211000_neutral_fortress_site.sql`.
- Проверки: GET и POST на провинции 1433 — уровень 1, гарнизон 5 копейщиков, лимит 200; schema-тесты PASS.
- Релиз `neutral-fortress-admin-20261205`.

## 2026.12.05.14 — 2026-12-05

### Граница единого источника

- SQL-функции закреплены как единственный источник для всех расчётов, влияющих на игровое состояние.
- Карта и карточка провинции оставлены read-only preview на JS: они не пишут в БД, не участвуют в расчёте хода и не используются для налогов, ресурсов или торговли.
- Решение и правило на будущее описаны в `docs/single_source_boundary.md`.

## 2026.12.05.13 — 2026-12-05

### Projection читает SQL-прогноз

- `province_projection.py` добавляет в снимок `resource-forecast` и `tax-forecast`.
- `province-projection/index.js` для режимов trade/finance берёт производство из `resource-forecast`, а налоги — из `tax-forecast`; JS-формулы остаются только как fallback.
- Проверка state 13: projection вернул SQL-налоги — всего 38 411, Корона 36 038, Знать 1 430, Горожане 740, Духовенство 203.
- Projection-сервис перезапущен; `status 200`, 2 зоны, ресурсные строки на месте.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остался JS-расчёт для карты/провинциального просмотра (`calculateProvinceEconomy`).

## 2026.12.05.12 — 2026-12-05

### Торговый итог хода: только положительные строки

- `finish_trade_value_turn` теперь берёт производство и потребление из `state_resource_forecast`.
- В выборку попадают только ресурсы с ненулевым производством или потреблением, чтобы не создавать пустые строки по всем 19 ресурсам.
- Guard-тест проверяет, что функция использует прогноз и не вызывает `province_slot_output`.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остался projection-сервис с JS-расчётом производства/налогов для карты и вторичных прогнозов.

## 2026.12.05.11 — 2026-12-05

### Торговый итог хода из прогноза

- `finish_trade_value_turn` больше не собирает производство и потребление провинций вручную.
- Обе величины берутся из `state_resource_forecast`; торговые договоры и зональные остатки по-прежнему накладываются отдельно.
- Guard-тест проверяет, что функция использует прогноз и не вызывает `province_slot_output`.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Остался только projection-сервис, который всё ещё считает производство/налоги на JS.

## 2026.12.05.10 — 2026-12-05

### Продовольственный отчёт из данных хода

- `report_food_security_after_turn` больше не пересчитывает производство, потребление и торговые потоки.
- Отчёт читает готовые `production`, `consumption`, `contract_import/export`, `zone_import/export` из `trade_state_resource_turns` за текущий ход.
- `test_single_source.sql` дополнен проверкой: отчёт использует данные хода и не вызывает `province_slot_output`.
- Guard-тест пройден, `supabase/schema.sql` обновлён.
- Остались `finish_trade_value_turn` с повторной сборкой и JS-производство в projection.

## 2026.12.05.9 — 2026-12-05

### Налоги из SQL

- Добавлен `state_tax_forecast` — SQL-разбивка налогов по Казне и сословиям.
- Добавлен API `.../tax-forecast`.
- Экономика государства берёт налоги из этого API, а не из JS-проекции.
- Разбивка учитывает раздачу Казне через `estateTaxGreed` и статусы сословий.
- Проверка state 13: SQL и JS дают одинаковые значения — 38 411 всего, Корона 36 038, Знать 1 430, Горожане 740, Духовенство 203, Крестьяне 0.
- `supabase/schema.sql` обновлён; schema-тесты и `test_runtime_contract.sql` проходят.
- Релиз `single-source-tax-20261205`.
- Остались JS-производство в projection и повторный расчёт хода в `finish_trade_value_turn`/`report_food_security_after_turn`.

## 2026.12.05.8 — 2026-12-05

### Guard-тест единого источника

- Добавлен `tools/test_single_source.sql`: проверяет, что `trade_resource_surplus` делегирует в `state_resource_forecast`, доступность совпадает с прогнозом, таблица торговых долей существует и `clear_trade_zones_after_budget` учитывает `keep_percent`.
- Проверка выборочная (3 государства), чтобы не сканировать все 15 государств на каждом прогоне.
- Тест пройден.
- Остались дубли налогов в JS и повторный расчёт в `finish_trade_value_turn`/`report_food_security_after_turn`.

## 2026.12.05.7 — 2026-12-05

### Производство из серверного прогноза

- Вкладка «Производство» больше не запрашивает JS-проекцию: она получает готовые строки из `state_resource_forecast`.
- Добавлен API `state_resource_forecast_api` (`.../resource-forecast`) с ресурсом, категорией, производством, потреблением, балансом и доступным остатком.
- Удалён клиентский пересчёт торговых потоков поверх таблицы производства (`renderProductionTradeBalance`).
- `state_resource_forecast` остаётся единственным источником производства/потребления/доступности для этой таблицы.
- `supabase/schema.sql` обновлён; schema-тесты проходят.
- Релиз `single-source-production-20261205`.
- Остались дубли в JS-налогах, `finish_trade_value_turn` и `report_food_security_after_turn`.

## 2026.12.05.6 — 2026-12-05

### Единый источник прогноза ресурсов

- `state_resource_forecast` стал каноническим: отдаёт `production`, `consumption`, `available`, `keep_percent`, `zone_export`.
- `trade_resource_surplus` больше не повторяет формулу, а читает `available` из прогноза.
- UI берёт `keep_percent` и `zone_export` из сервера и не пересчитывает экспорт в зоне.
- `test_runtime_contract.sql` пройден; `supabase/schema.sql` обновлён.
- Релиз `single-source-resource-20261205`; бэкап `...-20261205-131823-before-canonical-forecast.dump`.
- Остались дубли: JS-производство/налоги и повторный расчёт в `finish_trade_value_turn`; они в следующих шагах.

## 2026.12.05.5 — 2026-12-05

### Отображение доли излишка

- Причина расхождения: UI подставлял в колонку «Экспорт: зоны» всё значение `available`, поэтому при 100% «Остаётся» выглядело как 100% в зону.
- Теперь экспорт в зону = производство − потребление − договорный экспорт − оставленная доля; при 100% он равен 0.
- Серверный расчёт не менялся: доля применяется символом `100 − keep_percent` при отправке в зону.
- Релиз `trade-zone-share-20261205c`.

## 2026.12.05.4 — 2026-12-05

### Доля излишка и актуальная схема

- В «Внутреннюю торговлю» добавлена колонка **«Остаётся, %»** с ползунком для каждого ресурса. По умолчанию **100%** излишка остаётся внутри государства; остальное уходит в торговую зону. Изменение не стоит ОП.
- Добавлена таблица `state_resource_trade_policies` и API `trade_zone_share_api` (`GET/POST .../trade-zone-share`).
- `clear_trade_zones_after_budget` применяет долю к положительным остаткам после договоров.
- `trade_resource_surplus` и `state_resource_forecast` учитывают оставленную долю, поэтому «Доступно для договора» и прогноз совпадают.
- Интерфейс проверен на мобильную ширину: таблица прокручивается, ползунок имеет отдельный адаптивный размер.
- `supabase/schema.sql` заменён актуальным pg_dump-снимком без `trade_interzone` и с новыми торговыми политиками; schema-тесты обновлены и проходят.
- Миграции: `20261205150000_trade_zone_share.sql`, `20261205151000_fix_trade_share_rounding.sql`, `20261205152000_forecast_trade_share.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261205-123925-before-zone-share.dump`.
- Проверки: `test_runtime_contract.sql` пройден; API `trade-zone-share` отвечает; state 6 сохранил доли 51/30/49/72/76%.
- Рулбук: `rules-20261205c`.
- Релиз `trade-zone-share-20261205b`.

## 2026.12.05.3 — 2026-12-05

### Полное удаление таблицы межрыночных потоков

- Переписаны без межрыночных ссылок: `finish_trade_value_turn`, `report_food_security_after_turn`, `trade_overview_api`, `turn_snapshot_payload`.
- `trade_overview_api` больше не возвращает `flows`; доход зоны считается только по `local_income`.
- Таблица `fauxlore.trade_interzone_settlements` удалена физически.
- Почищены тесты `test-state-indicators.sql`, `test_turn_costs_dry_run.sql` и тест bridge.
- Проверки: таблицы нет, ссылок `trade_interzone` в функциях нет, `turn_snapshot_payload()` работает, `test_runtime_contract.sql` пройден.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261205-122912-before-interzone-drop.dump`.
- Миграция: `20261205140000_drop_interzone_table.sql`.

## 2026.12.05.2 — 2026-12-05

### Удаление межрыночных потоков

- Из вкладки «Торговля» убрана подвкладка **«Межрыночные потоки»** и таблица поставок между зонами.
- Из таблиц торговых зон убраны колонки «Ввоз из других зон» и «Прибыль вывоза»; баланс зоны снова считается только как местное производство − потребление.
- Удалены клиентские вызовы `my/trade-interzone`, серверный API `trade_interzone_api`, маршрут в `fauxlore_api` и функция генерации `clear_trade_interzone_after_budget`.
- `clear_trade_zones_after_budget` больше не создаёт межрыночные поставки.
- Накопленные записи очищены; таблица `trade_interzone_settlements` оставлена пустой оболочкой, потому что на неё ещё ссылаются исторические отчётные функции `finish_trade_value_turn`, `report_food_security_after_turn`, `trade_overview_api` и `turn_snapshot_payload`.
- Обновлены рулбук, тест bridge и grant-скрипт.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261205-122106-before-interzone-removal.dump`.
- Проверки: 0 записей, 0 вызовов генерации, 0 маршрутов, API отсутствует, `test_runtime_contract.sql` пройден.
- Рулбук: `rules-20261205b`.
- Релиз `interzone-removal-20261205`.

## 2026.12.05.1 — 2026-12-05

### Удаление сословных расходов и спонсорства гарнизонов

- Из интерфейса «Экономика → Сословия» удалены блоки **«Развитие провинций»**, **«Поддержка сословий»** и **«Общественные расходы»**.
- Удалены клиентские API `estateInvestmentApi`, `estateSocialApi`, `estateFiscalApi` и их разрешения в клиенте и bridge.
- Удалены серверные API, триггеры расчёта хода, функции и таблицы:
  - `estate_investment_api`, `estate_social_api`, `estate_fiscal_api`;
  - `settle_estate_investments`, `advance_estate_social_actions`, `advance_estate_fiscal_events`;
  - `estate_investment_events`, `estate_investment_policies`, `estate_social_actions`, `estate_fiscal_events`.
- Вместе с блоком поддержки удалён и **военный налог**; восстановление лояльности после него больше не требуется.
- Сословное спонсорство гарнизонов удалено: все гарнизоны снова финансирует Корона, действие `garrison_api('sponsor')` отклоняется, форма выбора плательщика убрана.
- Обновлены рулбук, тесты, `turn_snapshot_payload`; исторические миграции оставлены как аудит.
- Бэкап перед удалением: `/root/fauxlore-backups/fauxlore_production_candidate-20261205-113121-before-estate-removal.dump`.
- Проверки: таблицы и API отсутствуют, `turn_snapshot_payload()` работает, `garrison_api('sponsor')` отклоняется, `test_runtime_contract.sql` пройден, релиз собран и выложен.
- Рулбук обновлён, версия документа `rules-20261205a`.
- Релиз `estate-removal-20261205b`.

## 2026.12.04.3 — 2026-12-04

### Защитный контур расчётов

- Добавлен live-контракт `tools/test_runtime_contract.sql`: коэффициенты ресурсов, правила классов, полнота `state_resource_forecast`, совпадение доступности с `trade_resource_surplus` и обязательные маркеры торговых функций.
- `stateProjectionCache` очищается при `map:refreshed`, чтобы старые projection-ответы не переживали смену ревизии карты.
- Добавлен [deployment_checklist.md](docs/deployment_checklist.md): бэкап, миграция, projection, статика, кеши, parity-проверки, откат и повторная индексация.
- Проверки: `test_runtime_contract.sql` — пройден.
- Релиз: `runtime-guardrails-20261204`.

## 2026.12.04.2 — 2026-12-04

### Текущий прогноз ресурсов из сервера

- Таблица ресурсов теперь получает производство, потребление и доступное количество из серверного `state_resource_forecast`, а не из отдельной JS-проекции.
- «Баланс до рынка» = производство − потребление; «Доступно для договора» = остаток после потребления и уже принятых договоров.
- Это устраняет случай, когда таблица показывала баланс 0 после автоэкспорта, а модификатор — дефицит.
- Миграция: `supabase/migrations/20261203230000_state_resource_forecast.sql`.
- Релиз: `trade-resource-forecast-20261204`.

## 2026.12.04.1 — 2026-12-04

### Согласование ресурсов и торговли

- Projection-расчёт теперь применяет те же потолки контроля по классам, что и сервер: поселение 60%, городок 80%, город/столица 100%. Ранее интерфейс показывал завышенное производство, из-за чего не совпадали таблица ресурсов, модификаторы и доступность договоров.
- В таблицу ресурсов добавлена колонка **«Доступно для договора»**: остаток до автоматического экспорта в торговую зону.
- `trade_resource_surplus` теперь вычитает поставки по уже принятым торговым договорам, чтобы нельзя было задвоить экспорт.
- Старые 4 торговых договора не восстанавливались: они были отменены миграцией `2026.12.02.1`.
- Миграция: `supabase/migrations/20261203220000_trade_surplus_contracts.sql`.
- Проверки: `tools/test_projection_slots.mjs`; SQL-значения по государству 6.
- Релиз: `trade-consistency-20261204`.

## 2026.12.03.4 — 2026-12-03

### Регистрация государств

- Новые игроки выбирают **10 провинций** вместо 5.
- Обновлены серверные проверки:
  - ровно 10 уникальных сухопутных провинций;
  - все 10 должны иметь торговую зону и быть связными напрямую или через одну морскую провинцию.
- Обновлены клиентский лимит выбора, счётчик `выбрано/10`, тексты и активация выбора столицы.
- Исторические принятые заявки с 5 провинциями сохранены без изменений; constraint допускает 5 или 10.
- Миграция: `supabase/migrations/20261203210000_ten_province_applications.sql`.
- Релиз: `ten-province-applications-20261203`.

## 2026.12.03.3 — 2026-12-03

### Модификаторы ресурсов

- Статус дефицита/профицита ресурсов теперь всегда считается по текущему прогнозу, а не по последнему записанному расчётному ходу.
- Причина расхождения: `state_resource_balances()` брала последний глобальный ход (`trade_state_resource_turns`), а карточка ресурсов показывала текущий прогноз; на live это давало 16 расхождений.
- Текущий прогноз строится через base-расчёт слотов, контроля и преступности без самих ресурсных модификаторов — это исключает рекурсию.
- Порог остался прежним: −100 и ниже — дефицит, +500 и выше — профицит.
- Миграции: `20261203190000_current_resource_balance_modifiers.sql`, `20261203200000_fix_resource_balance_base_control.sql`, `20261203201000_fix_resource_balance_base_social_rate.sql`, `20261203202000_optimize_current_resource_balances.sql`, `20261203203000_cache_current_resource_modifiers.sql`, `20261203204000_fix_resource_modifier_null_state.sql`.
- Релиз: `current-resource-modifiers-20261203`.

## 2026.12.03.2 — 2026-12-03

### Производство ресурсов

- Обновлены базовые коэффициенты:
  - Зерно — 0,40;
  - Лес — 0,20;
  - Морепродукты — 0,25;
  - Животноводство — 0,15;
  - Фрукты — 0,10;
  - Селитра — 0,05.
- Коэффициенты обновлены в `fauxlore.economy_parameters` (SQL-расчёт производства) и в `province-projection/economy.js` (расчёт карточки и прогнозов).
- Заодно синхронизированы множители ячеек projection-сервиса с актуальными правилами типов провинций.
- Миграция: `supabase/migrations/20261203180000_resource_production_coefficients.sql`.
- Проверка: `tools/test_projection_slots.mjs`; SQL-проверки слотов.
- Релиз: `resource-balance-20261203`.

## 2026.12.03.1 — 2026-12-03

### Колонии и ячейки ресурсов

- Обновлены множители `province_type_rules`:
  - Колония — 0,50 / 0 / 0, контроль 20%;
  - Поселение — 1,00 / 0,35 / 0,35, контроль 60%;
  - Городок — 1,00 / 0,70 / 0,50, контроль 80%;
  - Город — 1,00 / 1,00 / 0,70, контроль 100%;
  - Столица — 1,00 / 1,00 / 1,00, контроль 100%.
- 33 активные колонии переведены в класс `Колония`.
- Исторические 73 завершённые миссии не переклассифицированы: 64 остаются Городками, 9 — Поселениями.
- При старте новой миссии провинция получает класс `Колония`; при провале возвращается в `Поселение`.
- После успешного завершения провинция получает класс `Колония` и 4 хода до перехода в `Поселение`.
- Уведомление об успехе исправлено: «стала колонией».
- Миграция: `supabase/migrations/20261203120000_colony_class_and_slot_multipliers.sql`.
- Проверки: правила обновлены; активные миссии — 33 Колонии; завершённые — 64 Городка и 9 Поселений; функции содержат обработку старта, успеха, провала и четырёхходового перехода.
- Релиз: `colony-balance-20261203`.

## 2026.12.02.13 — 2026-12-02

### Котик: финальные связки

- Вердикт модератора отправляет `wall:cat` с печатью `✔`.
- Ответ администратора на Стене вызывает второго котика.
- Открытие вкладки «Рейтинг» оставляет флаг, и при следующем открытии Стены котик рассыпает рыбок.
- Добавлено мурчание через Web Audio при каждом пятом поглаживании (только после клика пользователя).
- Настроение по активности: пустая Стена — котик спит, три и более постов — танцует.
- Шапка администратора и зимний шарф вынесены на отдельную строку над головой; прогулка по Стене стала заметнее (сдвиг вправо и плавный переход).
- Проверки: `node --check` для `wall.js`, `wall-cat.js`, `ui.js`; `validate_release.mjs` — 94 файла, 26 JS; в развёрнутых файлах есть `purr`, `adminReply`, `wall-cat-fish`.
- Релиз `wall-cat-costume-20261202`.

## 2026.12.02.12 — 2026-12-02

### Полноценный ASCII-котик

- Котик вынесен в `wall-cat.js`: сон и пробуждение, взгляд за курсором, клик-фразы, поглаживание, счётчик поглаживаний, танец, сердечки, рыбки, следы лапок, ночной режим, зимний шарф, шапка админа.
- Реакции на события `wall:cat`: лайк, новый пост, вердикт, повышение рейтинга, ответ админа, чтение поста.
- Секретный код «мяу» запускает дискотеку и конфетти из рыбок.
- Кнопка «×» прячет котика, лапка возвращает; состояние в `localStorage`.
- Учитываются `prefers-reduced-motion`, мобильные экраны и отсутствие перехвата кликов по контенту.
- Хуки лайка и нового поста уже отправляются из `wall.js`; вердикт, рейтинг и ответ админа ждут событий от соответствующих разделов.
- Релиз `wall-cat-full-20261202` (94 файла, 26 JS).

## 2026.12.02.11 — 2026-12-02

### ASCII-котик на Стене

- В правом нижнем углу раздела «Стена» появился анимированный ASCII-котик.
- Четыре кадра меняются каждые 260 мс; контейнер покачивается CSS-анимацией.
- Котик не перехватывает клики, скрыт на экранах до 700 px и уважает `prefers-reduced-motion`.
- Релиз `wall-cat-20261202`.

## 2026.12.02.10 — 2026-12-02

### Рейтинг: разрешение в bridge

- 404 `Unknown RPC` давал не PostgREST, а `postgrest_bridge.py`: `state_rankings` отсутствовал в `ALLOWED_RPC`.
- Функция добавлена в allowlist bridge; сервис `fauxlore-postgrest-bridge-production` перезапущен.
- Проверка: без сессии маршрут отвечает 401 `permission denied for function state_rankings` (ожидаемо), а не 404; с сессией роль `authenticated` имеет execute.
- Файл: `vps/postgrest_bridge.py`.

## 2026.12.02.9 — 2026-12-02

### Рейтинг: public-обёртка

- После разрешения RPC вкладка показывала «Не удалось выполнить запрос»: PostgREST открывает схему `public`, а `state_rankings` лежала только в `fauxlore`.
- Добавлена `public.state_rankings()` с `SECURITY DEFINER`, доступ роли `authenticated`.
- PostgREST перечитал кэш: 43 RPC, функция доступна.
- Миграция: `supabase/migrations/20261202171000_public_state_rankings.sql`.

## 2026.12.02.8 — 2026-12-02

### Рейтинг: разрешение RPC

- Вкладка «Рейтинг» показывала «Функция ещё не проверена»: `state_rankings` отсутствовал в белом списке `vps-postgrest-client.js`.
- Функция добавлена в список; серверная `fauxlore.state_rankings()` уже была выдана роли `authenticated`.
- Релиз `state-rankings-fix-20261202`; проверено, что развёрнутые клиенты содержат `state_rankings` и `renderStateRatings`.

## 2026.12.02.7 — 2026-12-02

### Вкладка «Рейтинг»

- В разделе «Государство» после «Журнала» добавлена вкладка **«Рейтинг»**.
- Подвкладки: Общие доходы, Престиж, Налоги, Производство, Торговля, Развитие, Рекруты, Армия, Население. Второй «Престиж» из запроса заменён населением.
- Таблица показывает только **Место / Государство / Игрок**, без значений.
- Серверная функция `state_rankings()` считает места по всем государствам; значения наружу не отдаются.
- Доходы = налоги + доход торговли за последний расчётный ход; производство — стоимость всех ячеек; армия — численность активных формирований; рекруты — текущий пул.
- Миграция: `supabase/migrations/20261202170000_state_rankings.sql`.
- Релиз `state-rankings-20261202`.

## 2026.12.02.6 — 2026-12-02

### Бонусы развития дварфов и ресурсы ячеек

- Причина: `apply_permanent_development_on_turn` и `province_production_bonus` читали ресурс из устаревшего слоя `province_values.resources`, а не из занятых ячеек. Поэтому Драгоценные металлы в третьей ячейке не давали дварфам бонус развития, а удалённые Металлы продолжали его давать.
- Обе функции теперь берут ресурс из самой высокой занятой ячейки провинции.
- Проверка провинции 205 (Квод-Калорский патронаж, Дварфы, Драгоценные металлы): модификатор развития по ячейке **5,25**, по старому слою было **0,25**.
- Миграции: `20261202160000_development_slot_resource.sql`, `20261202161000_province_production_bonus_slots.sql`.
- Бэкап: `...-20261202-155825.dump`.

## 2026.12.02.5 — 2026-12-02

### Пустая вторая ячейка и «недоступная» Эфемера

- Причина: `resource_slots` передавался сжатым массивом без пустых слотов. У провинции 2983 (Городок) ресурсы `[Морепродукты, Эфемера]` соответствовали 1-й и 3-й ячейкам, но проекция считала Эфемеру второй ячейкой и давала 820 фантомного производства; договорный остаток при этом был 0.
- `resource_slots` и `public.fauxlore_resource_slots()` теперь отдают массив фиксированной длины 3 с `null` для пустых слотов: `[Морепродукты, null, Эфемера]`.
- Проекция, карточка и таблица пропускают `null` и сохраняют правильные номера ячеек.
- Проверка государства 6: производство Эфемеры 0, остаток 0 — фантомный профицит устранён.
- Миграция: `supabase/migrations/20261202150000_slot_array_padding.sql`.
- `data_revision` поднят до 3384.
- Релиз `slot-gap-fix-20261202`.

## 2026.12.02.4 — 2026-12-02

### Лимит городов в «Обзоре»

- Строка «Города» убрана из карточки провинции и из подсказки кнопки повышения.
- В «Государство → Обзор» добавлен показатель «Города»: занято / лимит, данные берутся из `state_cities` снимка карты.
- `state_cities` прикрепляется к провинциям в `hydrateUI` и `map:refreshed`.
- Релиз `city-limit-overview-20261202`.

## 2026.12.02.3 — 2026-12-02

### Лимит городов в интерфейсе

- В снимок карты добавлен `state_cities`: по каждому государству количество городов и лимит `max(1, floor(провинций/5))`.
- Карточка провинции показывает строку «Города: X / Y» для своей провинции; кнопка повышения города дублирует лимит в подсказке.
- Нейтральные и чужие провинции лимит не показывают.
- Проверка: государство 1 — `{"count":1,"limit":1}`.
- Миграция: `supabase/migrations/20261202140000_map_state_cities.sql`.
- `data_revision` поднят до 3383.
- Релиз `city-limit-ui-20261202`.

## 2026.12.02.2 — 2026-12-02

### Обновление рулбука

- `docs/fauxlore.md` приведён к текущим механикам: пять типов провинций, их контроль, ячейки, налоги, прирост и вес лимита развития.
- Обновлены доли сословий и налоговая эффективность; добавлены три ячейки ресурсов, формула производства с климатом, рельефом, местностью и почвой; убраны пустоши как ресурсы, добавлены правила назначения и редкости.
- Колонизация теперь завершается Поселением, а не Регионом; таблица рекрутских коэффициентов переведена на пять классов; добавлено право любой стороны расторгнуть торговый договор.
- `rules.js` переведён на версию документа `rules-20261202a`.
- Релиз `rulebook-20261202`; в развёрнутом файле есть раздел «Типы провинций».
- Word-снимок `docs/Fauxlore_Mechanics_2026-11-29.docx` не пересобирался и остаётся устаревшим.

## 2026.12.02.1 — 2026-12-02

### Налоги, торговые договоры и зоны

- Причина «сломанных налогов» и пропавших торговых зон: в `economy_parameters.provinceModifiers` не было ключей пяти новых классов. Проекция получала `type=undefined`, из-за чего налоги и торговое влияние были `null`, а зоны отфильтровывались.
- В конфиг добавлены `provinceModifiers`, `recruitGrowthModifiers`, `recruitLimitModifiers` для колонии, поселения, городка, города и столицы; `setEconomyConfig` теперь сливает вложенные карты с дефолтами.
- `calculateTradeZoneForecast` считает выпуск зоны по `slotLines` (по одному расчёту экономики на провинцию) и суммирует единицы ресурсов.
- Все 4 торговых договора переведены в `cancelled`; возвращено ОП (престиж) отправителям: государство 12 — 6, государства 2 и 6 — по 3, всего 12.
- Права на расторжение: сервер разрешает и отправителю, и получателю; в интерфейсе кнопка «Отозвать / расторгнуть» теперь показывается обеим сторонам, а «Принять/Отклонить» — получателю.
- Проверка торговой проекции государства 1: статус 200, 2 торговые зоны, налоги 16 945, производство ненулевое.
- Миграции: `20261202120000_economy_class_modifiers.sql`, `20261202130000_cancel_trade_agreements_refund.sql`.
- Бэкапы: `...-20261202-131206.dump`, `...-20261202-131244.dump`.
- Релиз `trade-fixes-20261202`.

## 2026.12.01.27 — 2026-12-01

### Сертификаты Google ID token

- После исправления часов появилась ошибка `Certificate for key id ... not found`.
- Причина: `google.auth.jwt.decode` получал сертификаты с `oauth2/v3/certs`, который отдаёт `{keys:[...]}`, а модуль ожидает словарь `{kid: cert}`.
- Переключено на `id_token._GOOGLE_OAUTH2_CERTS_URL` (v1), который отдаёт нужный формат.
- Проверено: загружаются 2 сертификата, включая `943a3a5d...`; `fauxlore-auth-production` перезапущен.

## 2026.12.01.26 — 2026-12-01

### Вход через Google

- Причина: системные часы VPS отставали от Google на 2–3 секунды, Google ID token приходил «из будущего», и `google-auth` отклонял его с `Token used too early`.
- Установлен и включён `systemd-timesyncd`, часы синхронизированы (`System clock synchronized: yes`, `NTP service: active`).
- Проверка ID token переведена на `google.auth.jwt.decode` с допуском 10 секунд; issuer проверяется вручную.
- Добавлены логи причины отказа callback и проверки токена.
- Файлы `auth_router.py` и `google_identity.py` выложены на VPS, `fauxlore-auth-production` перезапущен.

## 2026.12.01.25 — 2026-12-01

### Ошибка загрузки торговых показателей

- Причина 500: `province_projection.py` обращался к `fauxlore.province_resources_slot` напрямую, а сервисная роль не имеет доступа к схеме `fauxlore`.
- Добавлена public-обёртка `public.fauxlore_resource_slots()` (SECURITY DEFINER), доступ выдан `fauxlore_rpc` и `fauxlore_postgrest`.
- `province_projection.py` теперь получает карту слотов через обёртку.
- Сквозной тест торговой проекции: статус 200, производство ненулевое (например, 7369 и 719 по первым ресурсам).
- Миграция: `supabase/migrations/20261201270000_public_resource_slots.sql`.

## 2026.12.01.24 — 2026-12-01

### Нулевое производство в торговом прогнозе

- Причина: `projection_source`, из которого считается прогноз следующего хода, не содержал `slots`; `calculateStateProduction` после перехода на ячейки получал пустой список и возвращал 0.
- `cached_projection_source` теперь прикрепляет `slots` к провинциям из `province_resources_slot` перед кешированием.
- В `calculateProvinceEconomy` добавлен запасной вариант: если `slots` нет, используется старый `layers.resources`, чтобы прогноз не обнулялся.
- `province_projection.py` и `economy.js` выложены на VPS, `fauxlore-rpc-production` перезапущен.
- Журнал хода при этом считался корректно: у государств есть ненулевое производство (например, государство 1 — 7385).

## 2026.12.01.23 — 2026-12-01

### Проекция на три ячейки

- `calculateProvinceEconomy` считает каждую ячейку отдельно: население, коэффициент ресурса, доля ячейки по классу, контроль, развитие, преступность, групповые и государственные модификаторы, климат, рельеф, местность и почва.
- «Производство» в проекции теперь суммарная стоимость всех ячеек в золоте; в карточке и таблице подписано «Производство, G».
- `calculateStateProduction` суммирует ячейки по каждому ресурсу, а не один старый слой.
- Налоги, сословия и рекруты переведены на `province_class`.
- `province_projection.py` прикрепляет `slots` к провинциям в снимке (из `resource_slots`).
- Тест `tools/test_projection_slots.mjs`: зерно 489, лес 160, соль 0, итог 649 G — пройден.
- `economy.js` и `province_projection.py` выложены на VPS, `fauxlore-rpc-production` перезапущен.
- Релиз `projection-slots-20261201`; валидатор OK.

## 2026.12.01.22 — 2026-12-01

### Климат, рельеф, местность и почва в производстве

- В `province_slot_output` добавлены множители: климат (холодный 0.8, умеренный 1.0, тропический 1.2), рельеф (равнины 1.0, холмы 0.95, горы 0.85, высокие горы 0.75), местность (нет 1.0, лес 0.85, болото 0.6, эфемерная пустошь 0).
- Почва влияет только на первую ячейку и только на зерно и фрукты: чернозём 1.65, луговая 1.0, скудная 0.8, каменистая 0.6. Морепродукты и животноводство не затрагиваются.
- Старый множитель эфемерной пустоши 0.1 заменён на 0 — производство отсутствует.
- Пример: провинция 1500 (умеренный, равнины, лес, скудная почва, зерно) — было 505, стало 344.
- `economy.js` проекции обновлён теми же множителями; сервис `fauxlore-rpc-production` перезапущен.
- Миграция: `supabase/migrations/20261201260000_production_terrain_factors.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-175036.dump`.

## 2026.12.01.21 — 2026-12-01

### Ресурсы в таблице провинций

- В таблице раздела «Государство → Провинции» колонка «Ресурсы» показывает до трёх ячеек: `1. Зерно · 2. Лес · 3. Соль`.
- У провинций без видимых слотов (нейтральные, чужие) остаётся прочерк.
- Релиз `state-table-slots-20261201`; валидатор OK, сайт отдаёт `viewer.js?v=state-table-slots-20261201`.

## 2026.12.01.20 — 2026-12-01

### Иконки ресурсов в карточке

- В карточке провинции ряд иконок больше не берёт один старый `layers.resources`; ресурсы рисуются из `p.slots` — до трёх иконок.
- Подсказки пронумерованы: «1. Зерно», «2. Лес», «3. Соль».
- Нейтральные и чужие провинции иконок ресурсов не показывают, потому что сервер не отдаёт им слоты.
- Релиз `card-resource-icons-20261201`; валидатор OK, сайт отдаёт `viewer.js?v=card-resource-icons-20261201`.

## 2026.12.01.19 — 2026-12-01

### Видимость ресурсов

- `map_payload` теперь отдаёт `resource_slots` только для провинций своих государств и оккупированных провинций; нейтральные и чужие провинции слоты не получают.
- У нейтральных и чужих провинций из `layers` удаляется `resources`, поэтому заливка и карточка не раскрывают ресурс.
- Администратор по-прежнему видит все 4596 провинций; анонимный клиент не видит ни одной.
- Проверено: аноним — 0 слотов, игрок — 6 слотов своего государства, нейтральных с ресурсами — 0, админ — 4596.
- Миграция: `supabase/migrations/20261201250000_resource_visibility.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-165201.dump`.

## 2026.12.01.18 — 2026-12-01

### Заливка провинции по трём ресурсам

- На слое «Ресурсы» заливка провинции делится на 1–3 диагональные полосы: одна граница при двух ресурсах, две границы при трёх.
- Деление считается в координатах bbox провинции: `t = ((x-minX)/width + (y-minY)/height) / 2`; полосы идут под 45° и обрезаются контуром провинции.
- Шейдер получает три текстуры цветов слотов, счётчик слотов и bbox; при одном ресурсе заливка сплошная.
- Иконки над провинциями убраны — осталась только заливка.
- Релиз `resource-split-fill2-20261201`; валидатор OK, сайт отдаёт `viewer.js?v=resource-split-fill2-20261201`.

## 2026.12.01.17 — 2026-12-01

### Три ресурса на карте

- На слое ресурсов при приближении (`view.scale >= 2.4`) над центром провинции рисуются до трёх иконок ячеек в ряд.
- Иконки берутся из `assets/icons/province-icons.svg`: спрайт загружается один раз, символы превращаются в data-URI изображения.
- На малом зуме иконки скрыты, чтобы не засорять карту; тематическая заливка и подпись остаются по основному ресурсу.
- Релиз `resource-three-icons-20261201`; валидатор OK, сайт отдаёт `viewer.js?v=resource-three-icons-20261201`; в развёрнутом файле есть `resourceIconImages` и блок отрисовки.

## 2026.12.01.16 — 2026-12-01

### Баланс редких ресурсов

- Красители сокращены с 287 до 120 провинций, драгоценные металлы — с 25 до 15.
- Освободившиеся третьи ячейки оставлены пустыми, без замены другими ресурсами.
- В игровой зоне осталось 34 провинции с красителями и 14 с драгоценными металлами.
- Миграция: `supabase/migrations/20261201240000_trim_dyes_precious.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-150132.dump`.
- Остальные ресурсы третьей ячейки не менялись: соль 312, металлы 255, хлопок 243, сахар 181 и т.д.

## 2026.12.01.15 — 2026-12-01

### Карточка ресурсов, второй фикс

- Причина, почему после первого исправления строка оставалась пустой: начальная загрузка карты строила `provinces` отдельно от `installMapData` и не прикрепляла слоты; исправление действовало только при обновлении карты.
- Добавлен общий `buildProvinceMap`, который прикрепляет `resource_slots` и в начальной загрузке, и при обновлении.
- `data_revision` поднят до 3366, чтобы клиенты сбросили кеш карты и получили снимок со слотами.
- Релиз `resource-slots-fix2-20261201`, сайт отдаёт `viewer.js?v=resource-slots-fix2-20261201`; в развёрнутом файле есть `buildProvinceMap` и три точки использования.

## 2026.12.01.14 — 2026-12-01

### Исправление карточки ресурсов

- Причина пустой строки «Ресурсы»: `map_payload` отдавал `resource_slots`, но `viewer.js` при сборке `provinces` не прикреплял их к провинциям, поэтому `p.slots` был пуст.
- `installMapData` теперь прикрепляет слоты к каждой провинции; карточка показывает все три ячейки.
- Слой ресурсов на карте показывает основной ресурс: третья ячейка, иначе вторая, иначе первая.
- Проверено: в базе 4596 первых ячеек, 587 вторых, 1813 третьих; `fauxlore.api('map')` отдаёт `resource_slots`; развёрнутый `viewer.js` содержит новую логику.
- Релиз `resource-slots-fix-20261201`, сайт отдаёт `viewer.js?v=resource-slots-fix-20261201`, HTTP 200.

## 2026.12.01.13 — 2026-12-01

### Релиз

- Релиз `province-growth-20261201b` собран и проверен: 93 файла, 25 JS, 91 модификатор.
- Кнопка «Повысить до города» в карточке провинции вызывает серверную `upgrade_province_city` через `db.rpc`.
- Исправлена инициализация клиента в `upgradeProvinceCityApi`: клиент создаётся внутри функции, как в остальных API-хелперах.
- Nginx переключён на новый каталог после `nginx -t`; предыдущий конфиг сохранён.
- Сайт отдаёт `viewer.js?v=province-growth-20261201b`, HTTP 200.

## 2026.12.01.12 — 2026-12-01

### Рост и повышение типов

- Добавлен бесплатный авто-рост: поселение +1 развития за ход до 125 и автоматический переход в городок; городок +0,5 за ход до 150.
- Город и столица автоматически не растут. Городок становится городом только по кнопке.
- Добавлена `upgrade_province_city`: проверяет права игрока на государство, класс «Городок», развитие 150 и лимит `max(1, floor(провинций/5))`; столица занимает слот города.
- Маркер города поднимает класс до города, столицы — до столицы; снятие маркера класс не понижает.
- В карточке провинции появилась кнопка «Повысить до города» для готового городка.
- Тест `tools/test_province_class_growth.sql` пройден на копии и на живой базе: 124→125 с переходом в городок, 149,5→150 без автоповышения, ручное повышение с проверкой лимита.
- Миграция: `supabase/migrations/20261201230000_province_class_growth.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-143822.dump`.

## 2026.12.01.11 — 2026-12-01

### Релиз и интерфейс

- Релиз `resource-slots-20261201` собран и проверен: 93 файла, 25 JS, 91 модификатор.
- В снимок карты добавлен `resource_slots`, карточка провинции показывает занятые ячейки, таблица и карточка — новый класс провинции.
- Nginx переключён на новый каталог после `nginx -t`; предыдущий конфиг сохранён рядом с резервной копией.
- Сайт отдаёт `viewer.js?v=resource-slots-20261201`, HTTP 200.
- Тест `tools/test_slot_output.sql` на живой базе пройден: 300 провинций, нарушений нет.
- Итог этапа 2: производство, еда, налоги, население и лимит развития считаются по ячейкам и `province_class`; пустынные ресурсы удалены; типы применены; интерфейс показывает класс и ячейки.

## 2026.12.01.10 — 2026-12-01

### Проекции и интерфейс

- `map_payload` и `map_payload_unfiltered` отдают `province_class` в снимке карты.
- Таблица провинций, карточка и админ-форма показывают новый класс, если он есть, иначе старый тип.
- Миграция: `supabase/migrations/20261201210000_map_payload_class.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-142328.dump`.
- Релиз не выпускался: статика изменилась, но три ячейки в карточке ещё не добавлены.

## 2026.12.01.9 — 2026-12-01

### Проекции и интерфейс

- `estate-demography.js`: добавлены доли сословий и налоговые поправки для пяти классов (колония, поселение, городок, город, столица); старые типы оставлены для совместимости.
- `economy.js`: удалены пустынные ресурсы, добавлены модификаторы типов и рекрутов для новых классов, бонусы принципов и области действия модификаторов принимают и старые, и новые названия.
- `ui.js`, `garrison-ui.js`, `viewer.js`: столица определяется по обоим названиям, тип по умолчанию — поселение.
- Проверка JS: городок даёт 15/25/192/768 сословий, эффективность 0,5; поселение 0,3; столица 0,7.
- Релиз не выпускался: сначала переключение типов в базе и слоты в снимке провинции.

## 2026.12.01.8 — 2026-12-01

### База данных

- Удалены ресурсы `Магическая пустошь` и `Эфемерная пустошь`: 41 запись слоя `resources`, две категории и две записи в конфиге экономики.
- Местность `ephemeral_wastes` сохранена у всех 41 провинции; ячейки у них уже были без 2/3 слота.
- Производство не затронуто: оно считается по `province_resources_slot`.
- Миграция: `supabase/migrations/20261201200000_remove_wasteland_resources.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-141723.dump`.
- Остаются: переключение `province_type` на новые типы, SQL-проверки старых названий, `economy.js`, интерфейс и релиз.

## 2026.12.01.7 — 2026-12-01

### База данных

- Перегрузка и коррупция считаются по взвешенной нагрузке развития: поселение 0.5, городок 0.75, город 1. Общая сумма развития остаётся для отображения, добавлен показатель `development_load`. Пример: Луншэнь — развитие 1112, нагрузка 756, перегрузка 0.
- `province_tax_efficiency` и `estate_population` поддерживают пять классов; вызовы в налоговых и сословных функциях переведены на `coalesce(province_class, province_type)`.
- Проверено: городок получает 19,2% горожан и эффективную ставку 0,68–0,76 с поправками; `province_estate_gross_tax` считает знать/духовенство/горожан/крестьян по новым долям.
- Миграции: `20261201180000_development_load.sql`, `20261201190000_tax_population_class.sql`.
- Бэкапы: `...-20261201-141439.dump`, `...-20261201-141606.dump`.
- Остаются: удаление пустынных ресурсов, переключение `province_type` на новые типы, колонизация, `economy.js` и интерфейс, релиз.

## 2026.12.01.6 — 2026-12-01

### База данных

- Отчёт о еде `report_food_security_after_turn` переведён на `province_slot_output`: продовольствие считается по первой ячейке, как и журнал хода.
- Проверено: функция компилируется и содержит новый расчёт.
- Миграция: `supabase/migrations/20261201170000_food_report_slots.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-141235.dump`.
- Остаются налоги, население, лимит развития, удаление пустынных ресурсов и переключение типов.

## 2026.12.01.5 — 2026-12-01

### База данных

- Живое производство переключено на три ячейки: `clear_trade_zones_after_budget` и `finish_trade_value_turn` считают выпуск через `province_slot_output`, `trade_resource_surplus` также читает ячейки.
- Тип берётся из `province_class`, старый `province_type` пока остаётся для налогов, населения и лимита развития.
- Проверено на копии базы: функции компилируются, пробный расчёт зон проходит без ошибок.
- Пример: Царство Луншэнь — зерно 14 500, Рыцари Старого Тайанора — лес 808.
- Миграция: `supabase/migrations/20261201160000_slot_production_switch.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-141122.dump`.
- Релиз не выпускался: статика не менялась. Налоги, население, лимит развития, отчёт о еде и удаление пустынных ресурсов — следующий шаг.

## 2026.12.01.4 — 2026-12-01

### База данных

- Добавлен столбец `provinces.province_class` с пятью типами; заполнен для всех 4596 сухопутных провинций (Поселение 4458, Городок 123, Столица 15). Старый `province_type` оставлен для совместимости до полного переключения кода.
- `province_slot_output` переведён на `province_class`.
- Добавлена функция `fauxlore.state_slot_output(state_id)` — агрегат производства государства по трём ячейкам.
- Интеграционный тест `tools/test_slot_output.sql` повторно пройден на 300 провинциях.
- Миграции: `20261201140000_province_class.sql`, `20261201150000_state_slot_output.sql`.
- Бэкапы: `...-20261201-140338.dump`.
- Релиз не выпускался: живые формулы и статика не менялись.

## 2026.12.01.3 — 2026-12-01

### База данных

- Добавлена функция `fauxlore.province_slot_output(province_id)`: считает производство по трём ячейкам с учётом правил типа, потолка КМ, развития, преступности, групповых и государственных модификаторов, оккупации и штрафа эфемерной пустоши.
- Функция читает только теневые таблицы; живые механики не переключены.
- Тест `tools/test_slot_output.sql`: первая ячейка только еда, нет дублей, у пустоши нет 2/3 ячеек, поселение не производит вторую ячейку, городок — третью; проверка на 300 провинциях пройдена.
- Миграция: `supabase/migrations/20261201130000_province_slot_output.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-140101.dump`.
- Релиз не выпускался: статика не менялась.

## 2026.12.01.2 — 2026-12-01

### База данных

- Добавлена схема этапа 1 для трёх ячеек ресурсов: `province_type_rules`, `province_resources_slot`, `province_resource_region`, `resource_region_profile`, `province_type_proposal`.
- Загружены теневые данные: 4596 первых ячеек, 587 вторых, 1813 третьих; пять ресурсных регионов в игровой зоне (1012 провинций) и 3584 провинции периферии.
- Предложение типов: Поселение 4458, Городок 123, Столица 15.
- Живые `province_type`, слой `resources` и экономические формулы не менялись: переключение на новые таблицы, удаление пустынных ресурсов и миграция типов перенесены в этап 2, чтобы не сломать производство и торговлю до обновления кода.
- Миграция: `supabase/migrations/20261201120000_province_resource_slots.sql`.
- Бэкап: `/root/fauxlore-backups/fauxlore_production_candidate-20261201-134918.dump`.
- Релиз не выпускался: изменения только в базе, статика не менялась.

## 2026.12.01.1 — 2026-12-01

### Инфраструктура

- Production переехал на новый VPS `185.56.162.149` (Debian 13, PostgreSQL 17 на порту 5433).
- Перенесены база `fauxlore_production_candidate` (15 государств, календарь `1458/7`), релизы в `/opt/fauxlore/releases` (актуальный `province-icons-20261130b`), код проекций `/opt/fauxlore-projection` и `/opt/fauxlore-auth`.
- Проверены маркеры миграций: `resource_balance_effects` (69 эффектов), `development_limit_base`, расчёт договоров в ходу принятия, помощники выбора кандидатов.
- На сервер установлен публичный SSH-ключ `fauxlore-this-device`; адрес обновлён в `~/.ssh/config`.
- Обновлены адреса в `AGENTS.md`, `VPS_ПЛАН_ЗАПУСКА.md`, `CODEX_НА_ДРУГОМ_УСТРОЙСТВЕ.md`, `ДЛЯ CODEX.md`, `vps/OPERATIONS_BACKUP.md`.
- Код и релиз не менялись: живая сборка `province-icons-20261130b` совпадает с `main`.

## 2026.11.30.2 — 2026-11-30

### Интерфейс

- В карточку провинции после названия добавлена строка иконок: раса, религия и ресурс.
- При наведении и фокусе показывается подсказка с названием значения; добавлены `aria-label`.
- Создан единый набор `assets/icons/province-icons.svg`: 5 рас, 5 религий, 21 ресурс и запасная иконка.
- Если ресурс не назначен, его иконка не выводится.
- Релиз: `province-icons-20261130b`.

## 2026.11.30.1 — 2026-11-30

### Добавлено

- Новые параметры провинций:
  - `relief` — Равнины, Холмы, Горы, Высокие горы;
  - `landform` — Отсутствует, Леса, Болота, Эфемерная пустошь;
  - `soil` — Черноземная, Луговая, Скудная, Каменистая; поле оставлено пустым для ручного заполнения.
- Новые слои карты «Рельеф», «Местность» и «Почва» с пастельными палитрами.
- Леса и болота сохранили прежние узоры на всех слоях; для Эфемерной пустоши добавлены лиловые вертикальные штрихи.
- В карточке провинции поля идут после «Климата»: Рельеф → Местность → Почва.
- Поля добавлены в ручное и массовое редактирование администратора.
- Миграция: `supabase/migrations/20261130190000_province_relief_landform_soil.sql`.
- Релиз: `terrain-fields-20261130`.

## 2026.11.29.3 — 2026-11-29

### Документация

- В `docs/fauxlore.md` добавлены ранее отсутствовавшие серверные механики:
  - строительство портов, фортов и городских стен;
  - морская перевозка армий;
  - туман войны и нейтральные силы;
  - локальные события;
  - спонсорство гарнизонов сословиями;
  - базовая формула прироста населения;
  - точные формулы лимита и прироста рекрутов;
  - военные и морские традиции.
- Word-рулбук `docs/Fauxlore_Mechanics_2026-11-29.docx` пересобран как редакция 3; в приложение A добавлены формулы населения, рекрутов, традиций, инфраструктуры и перевозки.

## 2026.11.29.2 — 2026-11-29

### Документация

- `docs/fauxlore.md` синхронизирован с серверной реализацией:
  - постоянные расовые и религиозные модификаторы — только для официальной расы/религии;
  - морское передвижение — 1 за прибрежную провинцию и 2 за открытое море;
  - торговые договоры могут исполняться частично, в пределах доступного излишка;
  - лимит снабжения учитывает погодный коэффициент;
  - истощение флота — 0% в порту и 2% в море;
  - автоматические военные фазы отключены, результаты применяет администратор вручную.
- Word-рулбук `docs/Fauxlore_Mechanics_2026-11-29.docx` пересобран как редакция 2 с теми же правилами и обновлённым приложением формул.

## 2026.11.29.1 — 2026-11-29

### Исправлено

- **Мобильная форма погашения займов.** На экранах до 720px таблица займов заменена карточками, поле суммы стало полноширинным, крупным и с `inputmode="numeric"`.
  - Файлы: `ui.js`, `viewer.css`.
  - Коммит: `1b16dc2`.
  - Релиз: `loan-mobile-fix-20261129`.

### Документация и инструменты

- Создан журнал `changes-updates.md` и правило его ведения в `AGENTS.md`.
- Добавлено полное описание текущих механик: `docs/Fauxlore_Mechanics_2026-11-29.docx`.
- Подключён локальный MCP-граф `codebase-memory-mcp`; индекс проекта `fauxlore`, SQL-миграции включены через `.cbmignore`.
