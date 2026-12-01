# Этап 2: переключение на ячейки и новые типы

Рабочий план выполнения. Этап 1 уже в базе: `province_type_rules`, `province_resources_slot`,
`province_resource_region`, `resource_region_profile`, `province_type_proposal`.

## 2.1 Серверный расчёт из ячеек (без переключения)

1. Функция `fauxlore.province_slot_output(province_id integer)` возвращает таблицу
   `(slot smallint, resource_id integer, amount numeric)`:
   - берёт тип из `province_type_proposal` и правила из `province_type_rules`;
   - коэффициент слота: `1/2/3` из правил;
   - население, развитие, контроль (`min(control, control_cap)`), преступность и
     групповые модификаторы — по тем же формулам, что `trade_resource_surplus`;
   - для `ephemeral_wastes` множитель 0,1;
   - ресурс берётся из `province_resources_slot` с обязательным
     `map_categories.layer='resources'`.
2. Функция `fauxlore.state_slot_output(state_id integer)` — сумма по провинциям
   государства с учётом оккупации.
3. Parity-скрипт `tools/test_slot_output.sql`: сравнить с текущей стоимостью
   производства по государствам из dry-run (допуск ±5%), проверить, что первая
   ячейка всегда еда и что у пустоши нет 2/3 ячеек.
4. Прогон только на копии базы, прод не меняется.

## 2.2 Переключение SQL (одна транзакция, бэкап)

1. `province_value_for_state`, производство в `clear_trade_zones_after_budget`,
   `finish_trade_value_turn`, `trade_resource_surplus`: читать слоты и правила типов.
2. Налоги: `estate_gross_tax`/`province_value_for_state` — эффективность из
   `province_type_rules.tax_efficiency`, контроль по потолку типа.
3. Население: `estate_population` — доли из правил типа (знать/духовенство/горожане/крестьяне).
4. Лимит развития: взвешенная нагрузка `Σ(development × dev_limit_weight)` вместо суммы.
5. Авто-рост: поселение +1 до 125, городок +0,5 до 150, повышение типов, лимит городов
   `max(1, провинций/5)`, столица занимает слот.
6. Удалить ресурсы `Магическая пустошь` и `Эфемерная пустошь` из
   `map_categories`, `economy_parameters.config.resources` и старых `province_values`;
   `landform='ephemeral_wastes'` не трогать.
7. Применить `province_type` из `province_type_proposal` и обновить check-constraint.
8. Проверить: все провинции имеют тип, еду, нет дублей, нет пустошей-ресурсов.

## 2.3 Проекции и UI

1. `economy.js`: `calculateProvinceEconomy`, `calculateStateProduction`,
   `calculateTradeZoneForecast` — читать слоты и правила типов.
2. `estate-demography.js`: доли сословий по типам.
3. UI: карточка провинции (3 ячейки, новый тип, КМ), таблица производства,
   массовое редактирование, карта (первая ячейка).
4. Подсказки и фильтры не должны ссылаться на `Регион`/`Столичная`.

## 2.4 Тесты, релиз, фиксация

1. Тесты: `tools/test_slot_output.sql`, JS-тесты производства, лимита городов,
   авто-роста, эфемерной пустоши.
2. Бэкап, миграция, проверка на копии и на проде.
3. Релиз через `tools/build_vps_release.py`, `tools/validate_release.mjs`, nginx.
4. Запись в `changes-updates.md` (версия `2026.12.01.3+`), push.

## Ограничения

- `map_categories` имеет составной ключ `(layer,id)`: любые соединения только с
  `layer='resources'`.
- Переключение формул и удаление ресурсов делать одной транзакцией, иначе
  провинции останутся без производства.
- Нейтральные земли и колонии должны получить тип и еду до переключения.
