begin;
create or replace function fauxlore.siege_assault_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; state_ids integer[]; siege_id_value bigint; campaign fauxlore.siege_campaigns;
  attack_power numeric; defense_power numeric; roll_value integer; bonus integer; success boolean; loss numeric;
begin
  if path !~ '^(my|admin)/sieges/[0-9]+/assault$' or method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';
  siege_id_value:=split_part(path,'/',3)::bigint;
  select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
  if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
  if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
  if actor.role<>'admin' and not campaign.attacker_state_id=any(state_ids) then raise sqlstate '42501' using message='Штурм доступен атакующей стороне'; end if;
  select coalesce(sum(u.quantity),0) into attack_power from fauxlore.military_formations f
    join fauxlore.military_formation_units u on u.formation_id=f.id
    where f.id=any(campaign.attacker_formation_ids) and f.active;
  select coalesce(sum((x->>'quantity')::numeric),0) into defense_power
    from jsonb_array_elements(campaign.defender_units) x;
  if defense_power=0 then select coalesce(sum(quantity),0) into defense_power from fauxlore.garrison_units where province_id=campaign.province_id; end if;
  roll_value:=1+floor(random()*100)::integer;
  bonus:=campaign.breaches*10+case when campaign.gates_broken then 15 else 0 end
    +case when attack_power>=defense_power*3 then 15 when attack_power>=defense_power*2 then 10 else 0 end
    -case when attack_power<defense_power then 10 else 0 end;
  success:=defense_power=0 or (roll_value+bonus)>=70;
  loss:=greatest(5,least(30,round((case when success then 8 else 18 end)::numeric,2)));
  update fauxlore.siege_campaigns set
    status=case when success then 'captured' else 'active' end,
    attack_morale=case when success then attack_morale else greatest(0,attack_morale-loss) end,
    defense_morale=case when success then greatest(0,defense_morale-30) else greatest(0,defense_morale-10) end,
    updated_at=now()
  where id=siege_id_value returning * into campaign;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault',
      case when success then 'Штурм успешен: крепость взята' else 'Штурм отбит' end,
      jsonb_build_object('roll',roll_value,'bonus',bonus,'attack_power',attack_power,'defense_power',defense_power,'loss',loss,'success',success));
  return fauxlore.siege_snapshot(siege_id_value);
end $fn$;
revoke all on function fauxlore.siege_assault_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_assault_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path='my/sieges' or path ~ '^(my|admin)/sieges/[0-9]+(/action|/approve)?$' then return fauxlore.siege_api(path,method,body,request_id);$old$,
    $new$elsif path='my/sieges' or path ~ '^(my|admin)/sieges/[0-9]+(/action|/approve)?$' then return fauxlore.siege_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/sieges/[0-9]+/assault$' then return fauxlore.siege_assault_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
