begin;
create table if not exists fauxlore.siege_equipment (
  siege_id bigint not null references fauxlore.siege_campaigns(id) on delete cascade,
  kind text not null check (kind in ('ladders','mantlets','ram')),
  quantity integer not null default 0 check (quantity >= 0),
  primary key(siege_id,kind)
);
alter table fauxlore.siege_equipment enable row level security;
revoke all on fauxlore.siege_equipment from public,anon,authenticated;

create or replace function fauxlore.siege_equipment_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; state_ids integer[]; campaign fauxlore.siege_campaigns; siege_id_value bigint;
  kind_value text; quantity_value integer; cost numeric;
begin
  if path !~ '^my/sieges/[0-9]+/equipment$' or method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';
  siege_id_value:=split_part(path,'/',3)::bigint;
  select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
  if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
  if actor.role<>'admin' and not campaign.attacker_state_id=any(state_ids) then raise sqlstate '42501' using message='Нет доступа'; end if;
  kind_value:=body->>'kind';
  quantity_value:=coalesce((body->>'quantity')::integer,1);
  if kind_value not in ('ladders','mantlets','ram') or quantity_value<1 then raise sqlstate '22023' using message='Недопустимое снаряжение'; end if;
  cost:=quantity_value*(case kind_value when 'ladders' then 800 when 'mantlets' then 800 else 1500 end);
  if cost>campaign.reserved_gold-campaign.spent_gold then raise sqlstate '22023' using message='Недостаточно золота в резерве осады'; end if;
  update fauxlore.siege_campaigns set spent_gold=spent_gold+cost,updated_at=now() where id=siege_id_value;
  insert into fauxlore.siege_equipment(siege_id,kind,quantity) values(siege_id_value,kind_value,quantity_value)
    on conflict(siege_id,kind) do update set quantity=fauxlore.siege_equipment.quantity+excluded.quantity;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'equipment','Закуплено снаряжение: '||kind_value||' × '||quantity_value,
      jsonb_build_object('kind',kind_value,'quantity',quantity_value,'cost',cost));
  return jsonb_build_object('id',siege_id_value,'equipment',coalesce((select jsonb_agg(to_jsonb(e) order by e.kind) from fauxlore.siege_equipment e where e.siege_id=siege_id_value),'[]'::jsonb));
end $fn$;
revoke all on function fauxlore.siege_equipment_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_equipment_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^my/sieges/[0-9]+/fund$' then return fauxlore.siege_fund_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^my/sieges/[0-9]+/fund$' then return fauxlore.siege_fund_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/equipment$' then return fauxlore.siege_equipment_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
