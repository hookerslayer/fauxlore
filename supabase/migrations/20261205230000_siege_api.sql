begin;
create or replace function fauxlore.siege_snapshot(target_siege bigint)
returns jsonb language sql stable security definer set search_path='' as $fn$
  select jsonb_build_object(
    'id',c.id,'province_id',c.province_id,'marker_id',c.marker_id,
    'attacker_state_id',c.attacker_state_id,'defender_state_id',c.defender_state_id,
    'fort_level',c.fort_level,'month_index',c.month_index,
    'attack_morale',c.attack_morale,'defense_morale',c.defense_morale,
    'attack_supply',c.attack_supply,'defense_supply',c.defense_supply,
    'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,
    'months',coalesce((select jsonb_agg(to_jsonb(m) order by m.month_index) from fauxlore.siege_months m where m.siege_id=c.id),'[]'::jsonb),
    'log',coalesce((select jsonb_agg(to_jsonb(l) order by l.id) from fauxlore.siege_log l where l.siege_id=c.id),'[]'::jsonb))
  from fauxlore.siege_campaigns c where c.id=target_siege
$fn$;
revoke all on function fauxlore.siege_snapshot(bigint) from public,anon,authenticated;

create or replace function fauxlore.siege_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; state_ids integer[]; target_state integer; siege_id_value bigint; campaign fauxlore.siege_campaigns;
  month_row fauxlore.siege_months; event_roll integer; morale_roll integer; attack_delta numeric; defense_delta numeric;
  attack_loss numeric; defense_loss numeric; province_key integer;
begin
  actor:=fauxlore.current_account();
  if actor.id is null then raise sqlstate '42501' using message='Войдите'; end if;
  select coalesce(array_agg(state_id),'{}'::integer[]) into state_ids from fauxlore.account_states where account_id=actor.id and layer='states';

  if path='my/sieges' and method='GET' then
    return coalesce((select jsonb_agg(fauxlore.siege_snapshot(c.id) order by c.id)
      from fauxlore.siege_campaigns c where c.status in ('active','assault')
        and (c.attacker_state_id=any(state_ids) or c.defender_state_id=any(state_ids) or actor.role='admin')),'[]'::jsonb);
  end if;

  if path='my/sieges' and method='POST' then
    province_key:=coalesce((body->>'province_id')::integer,0);
    if province_key<=0 or not exists(select 1 from fauxlore.provinces where id=province_key and kind='land') then
      raise sqlstate '22023' using message='Провинция не найдена'; end if;
    target_state:=coalesce((body->>'attacker_state_id')::integer,(state_ids)[1]);
    if actor.role<>'admin' and not target_state=any(state_ids) then raise sqlstate '42501' using message='Нет доступа'; end if;
    if exists(select 1 from fauxlore.siege_campaigns where province_id=province_key and status in ('active','assault')) then
      raise sqlstate '22023' using message='Осада уже идёт'; end if;
    insert into fauxlore.siege_campaigns(province_id,marker_id,attacker_state_id,defender_state_id,attacker_formation_ids,defender_units,fort_level,start_year,start_turn)
    values(province_key,(body->>'marker_id')::bigint,target_state,(body->>'defender_state_id')::integer,
      coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(coalesce(body->'formation_ids','[]'::jsonb)) x),'{}'::bigint[]),
      coalesce(body->'defender_units','[]'::jsonb),
      coalesce((select fort_level from fauxlore.garrison_sites where province_id=province_key),0),
      (select (value_json->>'year')::integer from fauxlore._settings where key='calendar'),
      (select (value_json->>'turn')::integer from fauxlore._settings where key='calendar'))
    returning id into siege_id_value;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,1,'system','create','Осада началась');
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^my/sieges/[0-9]+$' and method='GET' then
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if actor.role<>'admin' and not (campaign.attacker_state_id=any(state_ids) or campaign.defender_state_id=any(state_ids)) then
      raise sqlstate '42501' using message='Нет доступа'; end if;
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^my/sieges/[0-9]+/action$' and method='POST' then
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
    if body->>'side' not in ('attacker','defender') then raise sqlstate '22023' using message='Укажите сторону'; end if;
    insert into fauxlore.siege_months(siege_id,month_index,attacker_action,defender_action)
      values(siege_id_value,campaign.month_index,case when body->>'side'='attacker' then body->>'action' end,
        case when body->>'side'='defender' then body->>'action' end)
      on conflict(siege_id,month_index) do update set
        attacker_action=coalesce(excluded.attacker_action,fauxlore.siege_months.attacker_action),
        defender_action=coalesce(excluded.defender_action,fauxlore.siege_months.defender_action);
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,campaign.month_index,actor.role,body->>'side','Действие: '||coalesce(body->>'action','—'),body);
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^admin/sieges/[0-9]+/approve$' and method='POST' then
    if actor.role<>'admin' then raise sqlstate '42501' using message='Только судья'; end if;
    siege_id_value:=split_part(path,'/',3)::bigint;
    select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
    if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
    if campaign.status<>'active' then raise sqlstate '22023' using message='Осада уже завершена'; end if;
    select * into month_row from fauxlore.siege_months where siege_id=siege_id_value and month_index=campaign.month_index for update;
    if found and month_row.judge_approved then raise sqlstate '22023' using message='Ход уже утверждён'; end if;
    event_roll:=1+floor(random()*25)::integer;
    morale_roll:=1+floor(random()*100)::integer;
    attack_delta:=case when morale_roll<=10 then -15 when morale_roll<=20 then -10 when morale_roll<=30 then -5
      when morale_roll<=40 then -3 when morale_roll<=60 then 0 when morale_roll<=70 then 0 when morale_roll<=80 then 3
      when morale_roll<=90 then 5 else 10 end;
    defense_delta:=case when morale_roll<=10 then 10 when morale_roll<=20 then 5 when morale_roll<=30 then 3
      when morale_roll<=60 then 0 when morale_roll<=70 then -3 when morale_roll<=90 then -10 else -10 end;
    attack_loss:=0; defense_loss:=0;
    if event_roll=22 then attack_loss:=5; end if;
    if event_roll=24 then defense_loss:=5; end if;
    if event_roll=8 then attack_delta:=attack_delta+5; end if;
    if event_roll=10 then defense_delta:=defense_delta+5; end if;
    if event_roll=12 then attack_delta:=attack_delta-10; end if;
    if event_roll=14 then attack_delta:=attack_delta+10; end if;
    update fauxlore.siege_campaigns set
      attack_morale=greatest(0,least(100,attack_morale+attack_delta-attack_loss)),
      defense_morale=greatest(0,least(100,defense_morale+defense_delta-defense_loss)),
      attack_supply=greatest(0,attack_supply-1),defense_supply=greatest(0,defense_supply-3),
      month_index=case when month_index<12 then month_index+1 else 12 end,
      status=case when defense_morale+defense_delta-defense_loss<20 then 'captured'
        when attack_morale+attack_delta-attack_loss<30 then 'repelled' else status end,
      updated_at=now()
    where id=siege_id_value returning * into campaign;
    insert into fauxlore.siege_months(siege_id,month_index,event_roll,morale_roll,attack_loss,defense_loss,judge_approved,details)
      values(siege_id_value,greatest(1,campaign.month_index-1),event_roll,morale_roll,attack_loss,defense_loss,true,
        jsonb_build_object('attack_delta',attack_delta,'defense_delta',defense_delta))
      on conflict(siege_id,month_index) do update set event_roll=excluded.event_roll,morale_roll=excluded.morale_roll,
        attack_loss=excluded.attack_loss,defense_loss=excluded.defense_loss,judge_approved=true,details=excluded.details;
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,greatest(1,campaign.month_index-1),'judge','month','Ход утверждён: событие '||event_roll||', БД '||morale_roll,
        jsonb_build_object('event_roll',event_roll,'morale_roll',morale_roll,'attack_delta',attack_delta,'defense_delta',defense_delta));
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  raise sqlstate 'P0002' using message='Метод API не найден';
end $fn$;
revoke all on function fauxlore.siege_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^admin/provinces/[0-9]+/neutral-fortress$' then return fauxlore.neutral_fortress_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^admin/provinces/[0-9]+/neutral-fortress$' then return fauxlore.neutral_fortress_api(path,method,body,request_id);
  elsif path='my/sieges' or path ~ '^(my|admin)/sieges/[0-9]+(/action|/approve)?$' then return fauxlore.siege_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
