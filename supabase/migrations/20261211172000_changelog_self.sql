-- 2026.12.11: запись в истории об появлении самой истории изменений.
do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='История изменений') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-11','2026.12.11.6','История изменений',
      'В шапке появилась иконка «История изменений»: там собраны описания изменений механик, правил и баланса простым языком.','content');
  end if;
end $seed$;
