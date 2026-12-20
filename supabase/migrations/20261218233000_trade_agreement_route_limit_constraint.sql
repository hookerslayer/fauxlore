-- Торговый договор: ограничение таблицы допускает маршруты, которые уже
-- разрешает trade_api. Максимальную длину по-прежнему определяет
-- state_trade_route_limit; проверка 2..20 — только структурный предел массива.
begin;

alter table fauxlore.trade_agreements
  drop constraint if exists trade_agreements_route_province_ids_check;

alter table fauxlore.trade_agreements
  add constraint trade_agreements_route_province_ids_check
  check (cardinality(route_province_ids) between 2 and 20);

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-18','2026.12.18.14','Отправка торгового договора по длинному маршруту',
  'Торговый договор с маршрутом длиннее 10 провинций снова можно отправить: предложение создаётся, получатель видит его в «Дипломатии» и получает уведомление. Стоимость договора списывается только при успешном создании.',
  'fix'
where not exists(select 1 from fauxlore.changelog_entries where title='Отправка торгового договора по длинному маршруту');

notify pgrst,'reload schema';

commit;
