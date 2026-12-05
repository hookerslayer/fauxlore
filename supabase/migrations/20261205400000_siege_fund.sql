begin;
create or replace function fauxlore.siege_fund_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; state_ids integer[]; campaign fauxlore.siege_campaigns; siege_id_value bigint;
  prestige_value numeric; gold_value numeric; balance numeric;
begin
  if path !~ '^my/sieges/[0-9]+/fund$' or method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';
  siege_id_value:=split_part(path,'/',3)::bigint;
  select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
  if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
  if actor.role<>'admin' and not campaign.attacker_state_id=any(state_ids) then raise sqlstate '42501' using message='Нет доступа'; end if;
  if campaign.status not in ('active') then raise sqlstate '22023' using message='Осада уже завершена'; end if;
  prestige_value:=coalesce((body->>'prestige')::numeric,0);
  gold_value:=coalesce((body->>'gold')::numeric,0);
  if prestige_value<0 or gold_value<0 then raise sqlstate '22023' using message='Сумма не может быть отрицательной'; end if;
  if prestige_value>0 then
    update fauxlore.state_profiles set prestige=prestige-prestige_value where state_id=campaign.attacker_state_id and prestige>=prestige_value returning prestige into balance;
    if balance is null then raise sqlstate '22023' using message='Недостаточно ОП'; end if;
  end if;
  if gold_value>0 then
    update fauxlore.state_treasuries set balance=balance-gold_value,updated_at=now()
      where state_id=campaign.attacker_state_id and estate='Корона' and balance>=gold_value returning balance into balance;
    if balance is null then raise sqlstate '22023' using message='Недостаточно золота в Казне'; end if;
  end if;
  update fauxlore.siege_campaigns set reserved_prestige=reserved_prestige+prestige_value,reserved_gold=reserved_gold+gold_value,updated_at=now()
    where id=siege_id_value returning * into campaign;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'fund','Выделено на осаду: '||prestige_value||' ОП, '||gold_value||' G',
      jsonb_build_object('prestige',prestige_value,'gold',gold_value));
  return fauxlore.siege_snapshot(siege_id_value);
end $fn$;
revoke all on function fauxlore.siege_fund_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_fund_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^(my|admin)/sieges/[0-9]+/assault$' then return fauxlore.siege_assault_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^(my|admin)/sieges/[0-9]+/assault$' then return fauxlore.siege_assault_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/fund$' then return fauxlore.siege_fund_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
