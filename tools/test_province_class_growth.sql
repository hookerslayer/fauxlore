-- Проверка роста классов и повышения городка в город.
begin;
do $test$
declare pid integer; state_key integer; uid uuid; result jsonb; province_row fauxlore.provinces;
begin
  select pr.id,ov.category_id into pid,state_key
  from fauxlore.provinces pr join fauxlore.province_values ov on ov.province_id=pr.id and ov.layer='states'
  where pr.kind='land' and coalesce(pr.population,0)>0
    and ov.category_id in (
      select ov2.category_id from fauxlore.provinces pr2
      join fauxlore.province_values ov2 on ov2.province_id=pr2.id and ov2.layer='states'
      where pr2.kind='land' group by ov2.category_id
      having count(*) filter (where pr2.province_class in ('Город','Столица')) < greatest(1,floor(count(*)/5))
    )
  limit 1;

  update fauxlore.provinces set development=124,development_fraction=0,
    province_class='Поселение',province_type='Регион' where id=pid;
  perform fauxlore.advance_province_class_growth();
  select * into province_row from fauxlore.provinces where id=pid;
  if province_row.development<>125 or province_row.province_class<>'Городок' then
    raise exception 'Поселение не стало городком: dev %, class %',province_row.development,province_row.province_class;
  end if;

  update fauxlore.provinces set development=149,development_fraction=.5,
    province_class='Городок',province_type='Регион' where id=pid;
  perform fauxlore.advance_province_class_growth();
  select * into province_row from fauxlore.provinces where id=pid;
  if province_row.development<>150 or province_row.province_class<>'Городок' then
    raise exception 'Городок вырос неверно: dev %, class %',province_row.development,province_row.province_class;
  end if;

  select a.auth_user_id into uid from fauxlore.accounts a
    join auth.identities i on i.user_id=a.auth_user_id and i.provider='google' limit 1;
  if uid is null then
    raise notice 'Нет Google-аккаунта для проверки повышения, пропуск';
    return;
  end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',uid)::text,true);
  update fauxlore.provinces set development=150,province_class='Городок',province_type='Регион' where id=pid;
  result:=fauxlore.upgrade_province_city(pid);
  if result->>'province_class'<>'Город' then raise exception 'Городок не повышен: %',result; end if;
  select * into province_row from fauxlore.provinces where id=pid;
  if province_row.province_class<>'Город' then raise exception 'Класс после повышения: %',province_row.province_class; end if;
  raise notice 'Рост и повышение проверены на провинции %',pid;
end $test$;
rollback;
