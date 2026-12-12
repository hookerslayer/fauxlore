-- 2026.12.12: запись в истории о перевозке нейтральных армий.
do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries where title='Перевозка нейтральных армий') then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category)
    values('2026-12-12','2026.12.12.4','Перевозка нейтральных армий',
      'Нейтральные армии можно перевозить нейтральными флотилиями: погрузка в нейтральном порту с нейтральной территории, высадка на нейтральный берег рядом с флотилией.','mechanics');
  end if;
end $seed$;
