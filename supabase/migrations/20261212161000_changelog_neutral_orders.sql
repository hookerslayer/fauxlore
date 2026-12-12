-- 2026.12.12: запись об исправлении приказов нейтральных армий.
do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Приказы нейтральных армий') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-12','2026.12.12.3','Приказы нейтральных армий',
      'Нейтральные армии снова могут получать приказы о передвижении: администратор может отправить их в путь, как и армии государств.','fix');
  end if;
end $seed$;
