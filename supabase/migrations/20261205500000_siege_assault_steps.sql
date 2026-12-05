begin;
alter table fauxlore.siege_campaigns add column if not exists assault_stage smallint not null default 0 check (assault_stage between 0 and 3);
create or replace function fauxlore.siege_assault_step_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; state_ids integer[]; campaign fauxlore.siege_campaigns; siege_id_value bigint;
  stage_value integer; roll_value integer; bonus integer; success boolean;
begin
  if path !~ '^my/sieges/[0-9]+/assault-step$' or method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';
  siege_id_value:=split_part(path,'/',3)::bigint;
  select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
  if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
  if actor.role<>'admin' and not campaign.attacker_state_id=any(state_ids) then raise sqlstate '42501' using message='Нет доступа'; end if;
  if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
  stage_value:=coalesce((body->>'stage')::integer,0);
  if stage_value not between 1 and 3 then raise sqlstate '22023' using message='Этап штурма: 1–3'; end if;
  if stage_value>campaign.assault_stage+1 then raise sqlstate '22023' using message='Этапы штурма проходятся по порядку'; end if;
  roll_value:=1+floor(random()*100)::integer;
  bonus:=case when stage_value=2 then campaign.breaches*10+case when campaign.gates_broken then 10 else 0 end
    +case when exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind='ladders' and e.quantity>0) then 5 else 0 end
    when stage_value=3 then campaign.breaches*5+case when campaign.gates_broken then 10 else 0 end else 0 end;
  success:=roll_value+bonus >= case stage_value when 1 then 40 when 2 then 55 else 60 end;
  update fauxlore.siege_campaigns set
    assault_stage=case when success then stage_value else greatest(0,stage_value-1) end,
    attack_morale=case when success then attack_morale else greatest(0,attack_morale-5) end,
    status=case when success and stage_value=3 then 'captured' else status end,
    updated_at=now()
    where id=siege_id_value returning * into campaign;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',
      case when success and stage_value=3 then 'Штурм завершён: крепость взята'
        when success then 'Этап штурма '||stage_value||' пройден'
        else 'Этап штурма '||stage_value||' провален' end,
      jsonb_build_object('stage',stage_value,'roll',roll_value,'bonus',bonus,'success',success));
  return fauxlore.siege_snapshot(siege_id_value);
end $fn$;
revoke all on function fauxlore.siege_assault_step_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_assault_step_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^my/sieges/[0-9]+/equipment$' then return fauxlore.siege_equipment_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^my/sieges/[0-9]+/equipment$' then return fauxlore.siege_equipment_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/assault-step$' then return fauxlore.siege_assault_step_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
