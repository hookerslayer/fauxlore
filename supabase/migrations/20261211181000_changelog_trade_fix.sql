-- 2026.12.11: запись в истории об исправлении торгового договора.
do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Исправлена отправка торгового договора') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-11','2026.12.11.8','Исправлена отправка торгового договора',
      'Стоимость предложения теперь учитывает модификаторы государства: договор отправляется при любом неотрицательном тарифе, а не падает с ошибкой. Кнопка больше не показывает фиксированные 3 ОП.','fix');
  end if;
end $seed$;
