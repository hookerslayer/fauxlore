-- Этап 3: авто-рост классов и ручное повышение городка в город.
create or replace function fauxlore.advance_province_class_growth()
returns void language plpgsql security definer set search_path='' as $fn$
declare p record; gain numeric; acc numeric; whole_gain integer; new_dev integer;
begin
  for p in
    select pr.id,pr.province_class,coalesce(pr.development,0) development,
      coalesce(pr.development_fraction,0) development_fraction
    from fauxlore.provinces pr
    join fauxlore.province_values ov on ov.province_id=pr.id and ov.layer='states'
    where pr.kind='land' and pr.province_class in ('Поселение','Городок')
  loop
    if p.province_class='Поселение' then gain:=least(1,125-p.development);
    else gain:=least(.5,150-p.development); end if;
    if gain<=0 then continue; end if;
    acc:=p.development_fraction+gain;
    whole_gain:=floor(acc)::integer;
    new_dev:=p.development+whole_gain;
    update fauxlore.provinces
    set development=new_dev,development_fraction=acc-whole_gain,
      province_class=case when province_class='Поселение' and new_dev>=125 then 'Городок' else province_class end,
      province_type=case when province_class='Поселение' and new_dev>=125 then 'Регион' else province_type end
    where id=p.id;
  end loop;
end $fn$;
revoke all on function fauxlore.advance_province_class_growth() from public;

do $migration$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.apply_permanent_development_on_turn()'::regprocedure);
  if position('advance_province_class_growth' in fn)=0 then
    fn:=replace(fn,$m$  return new;$m$,$m$  perform fauxlore.advance_province_class_growth();
  return new;$m$);
    execute fn;
  end if;
end $migration$;

create or replace function fauxlore.upgrade_province_city(target_province integer)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare account_row fauxlore.accounts; province_row fauxlore.provinces; state_key integer;
  city_count integer; city_limit integer; province_count integer;
begin
  account_row:=fauxlore.current_account();
  select * into province_row from fauxlore.provinces where id=target_province and kind='land';
  if not found then raise sqlstate '22023' using message='Провинция не найдена'; end if;
  select category_id into state_key from fauxlore.province_values where province_id=target_province and layer='states';
  if state_key is null then raise sqlstate '22023' using message='Провинция без государства'; end if;
  if account_row.role<>'admin' and not exists(select 1 from fauxlore.account_states a where a.account_id=account_row.id and a.layer='states' and a.state_id=state_key) then
    raise sqlstate '42501' using message='Нет доступа к государству';
  end if;
  if province_row.province_class<>'Городок' then raise sqlstate '22023' using message='Повысить можно только городок'; end if;
  if coalesce(province_row.development,0)<150 then raise sqlstate '22023' using message='Нужно 150 развития'; end if;
  select count(*) into province_count from fauxlore.provinces pr
    join fauxlore.province_values ov on ov.province_id=pr.id and ov.layer='states'
    where pr.kind='land' and ov.category_id=state_key;
  city_limit:=greatest(1,floor(province_count/5));
  select count(*) into city_count from fauxlore.provinces pr
    join fauxlore.province_values ov on ov.province_id=pr.id and ov.layer='states'
    where pr.kind='land' and ov.category_id=state_key and pr.province_class in ('Город','Столица');
  if city_count>=city_limit then raise sqlstate '22023' using message='Лимит городов исчерпан'; end if;
  update fauxlore.provinces set province_class='Город',province_type='Городская' where id=target_province;
  return jsonb_build_object('province_id',target_province,'province_class','Город','city_count',city_count+1,'city_limit',city_limit);
end $fn$;
revoke all on function fauxlore.upgrade_province_city(integer) from public;
grant execute on function fauxlore.upgrade_province_city(integer) to authenticated;

do $migration$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.sync_province_type_from_markers()'::regprocedure);
  if position('province_class=case' in fn)=0 then
    fn:=replace(fn,$m$province_type=case when has_capital then 'Столичная' when has_city then 'Городская'
        else 'Регион' end$m$,$m$province_type=case when has_capital then 'Столичная' when has_city then 'Городская'
        else 'Регион' end,
      province_class=case when has_capital then 'Столица'
        when has_city and coalesce(province_class,'Поселение') not in ('Город','Столица') then 'Город'
        else province_class end$m$);
    execute fn;
  end if;
end $migration$;
notify pgrst,'reload schema';
