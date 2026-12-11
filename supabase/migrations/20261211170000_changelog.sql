-- 2026.12.11: история изменений для игроков.
-- Записи хранятся в БД и отдаются через публичный GET changelog.

create table if not exists fauxlore.changelog_entries (
  id bigint generated always as identity primary key,
  published_at date not null default current_date,
  version text not null default '',
  title text not null,
  body text not null default '',
  category text not null default 'mechanics' check (category in ('mechanics','rules','balance','fix','content')),
  is_published boolean not null default true
);

do $seed$
begin
  if not exists(select 1 from fauxlore.changelog_entries) then
    insert into fauxlore.changelog_entries(published_at,version,title,body,category) values
    ('2026-12-11','2026.12.11.5','Трейты персонажей',
     'У персонажей появились врождённые и личностные трейты. Генетические видны при рождении и наследуются, личностные появляются каждые 10 лет. Эффекты действующего правителя влияют на налоги, лояльность, рекрутов, престиж и развитие. Смотреть — во вкладке «Власть и династия», у наследника и в родословной.','mechanics'),
    ('2026-12-11','2026.12.11.1','Реестр семьи',
     'Вкладка «Власть и династия» теперь показывает всех родственников действующего правителя, включая персонажей из других государств. Персонажи государства, не связанные с правителем, вынесены в отдельную таблицу «Связанные с государством».','mechanics'),
    ('2026-12-11','2026.12.11.2','Выборы после смерти правителя',
     'После смерти правителя у игрока есть ход, чтобы выбрать преемника. Если выбор не сделан, система выбирает кандидата с наибольшей поддержкой автоматически.','rules'),
    ('2026-12-10','2026.12.10.5','Регистрация государства',
     'При создании государства игрок может выбрать 15 стартовых провинций вместо 10. Количество провинций, стартовая казна и престиж настраиваются администратором в Мастерской.','rules'),
    ('2026-12-10','2026.12.10.1','Ассимиляция и статусы',
     'Смена статуса расы или религии теперь пересчитывает уже идущий срок ассимиляции: остаток сдвигается на разницу сроков, прошедшие ходы засчитываются.','mechanics'),
    ('2026-12-11','2026.12.11.4','Имена персонажей',
     'Пулы имён расширены, а имена людей стали фэнтезийными. Совпадения вроде двух персонажей с одинаковым именем теперь редки.','content'),
    ('2026-12-10','2026.12.10.2','Скорость обработки хода',
     'Обработка хода ускорена: развитие, ассимиляция, колонизация, содержание гарнизонов и портов считаются заметно быстрее.','fix');
  end if;
end $seed$;

create or replace function fauxlore.changelog_api(path text, method text, body jsonb, request_id uuid) returns jsonb
 language plpgsql security definer set search_path to ''
as $function$
declare a fauxlore.accounts; entry_id bigint;
begin
  if path='changelog' and method='GET' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'published',to_char(e.published_at,'DD.MM.YYYY'),'title',e.title,'body',e.body,'category',e.category) order by e.published_at desc,e.id desc)
      from (select * from fauxlore.changelog_entries where is_published order by published_at desc,id desc limit 50) e),'[]'::jsonb);
  end if;
  a:=fauxlore.current_account();
  if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
  if path='admin/changelog' and method='POST' then
    if length(btrim(coalesce(body->>'title',''))) not between 1 and 200 then raise sqlstate '22023' using message='Укажите заголовок записи'; end if;
    if body->>'category' not in ('mechanics','rules','balance','fix','content') then raise sqlstate '22023' using message='Неверная категория'; end if;
    entry_id:=nullif(body->>'id','')::bigint;
    if entry_id is null then
      insert into fauxlore.changelog_entries(published_at,version,title,body,category,is_published)
      values(coalesce((body->>'published_at')::date,current_date),coalesce(body->>'version',''),btrim(body->>'title'),coalesce(body->>'body',''),body->>'category',coalesce((body->>'is_published')::boolean,true));
    else
      update fauxlore.changelog_entries set published_at=coalesce((body->>'published_at')::date,published_at),
        version=coalesce(body->>'version',version),title=btrim(body->>'title'),body=coalesce(body->>'body',body),
        category=body->>'category',is_published=coalesce((body->>'is_published')::boolean,is_published) where id=entry_id;
    end if;
    return jsonb_build_object('saved',true);
  end if;
  if path like 'admin/changelog/%' and method='DELETE' then
    entry_id:=split_part(path,'/',3)::bigint;
    delete from fauxlore.changelog_entries where id=entry_id;
    if not found then raise sqlstate 'P0002' using message='Запись не найдена'; end if;
    return jsonb_build_object('deleted',true);
  end if;
  raise sqlstate 'P0002' using message='Метод API истории не найден';
end $function$;

notify pgrst,'reload schema';
