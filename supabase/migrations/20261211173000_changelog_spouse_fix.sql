-- 2026.12.11: запись в истории об исправлении вкладки «Власть и династия».
do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Исправлена вкладка «Власть и династия»') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-11','2026.12.11.7','Исправлена вкладка «Власть и династия»',
      'Вкладка снова открывает реестр семьи и браки: устранена ошибка, из-за которой вместо содержимого показывалось сообщение об ошибке.','fix');
  end if;
end $seed$;
