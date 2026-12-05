begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;$old$,
    $new$if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;
    if body->>'side'='attacker' and coalesce(body->>'action','') not in ('Укрепить лагерь','Закопать ров','Пробить брешь','Выбить ворота','Начать подкоп','Зажечь стены','Отравить источники воды','Ограбить местных','Выжигание окрестностей') then
      raise sqlstate '22023' using message='Недопустимое действие атакующего'; end if;
    if body->>'side'='defender' and coalesce(body->>'action','') not in ('Совершить вылазку','Ночная вылазка','Контрподкоп','Усилить оборону') then
      raise sqlstate '22023' using message='Недопустимое действие защитника'; end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
