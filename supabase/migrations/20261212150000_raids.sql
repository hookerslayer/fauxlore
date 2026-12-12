-- 2026.12.12: система набегов.
-- Набег — мгновенное действие армии в провинции. Успешных набегов не больше
-- трёх за ход; провал обнуляет лимит и запрещает повторные набеги этой армии
-- до конца хода.

alter table fauxlore.military_formations add column if not exists raid_success_turn integer;
alter table fauxlore.military_formations add column if not exists raid_success_count smallint not null default 0;
alter table fauxlore.military_formations add column if not exists raid_blocked_turn integer;

create table if not exists fauxlore.raid_events (
  id bigint generated always as identity primary key,
  province_id integer not null references fauxlore.provinces(id),
  attacker_state_id integer,
  formation_id bigint not null references fauxlore.military_formations(id),
  defender_state_id integer,
  year integer not null,
  turn integer not null,
  chance numeric(5,2) not null,
  roll integer not null,
  success boolean not null,
  development_lost integer not null default 0,
  loot numeric(14,2) not null default 0,
  army_losses jsonb not null default '[]'::jsonb,
  garrison_losses jsonb not null default '[]'::jsonb,
  factors jsonb not null default '[]'::jsonb,
  created_by bigint,
  created_at timestamptz not null default now()
);

insert into fauxlore.permanent_modifier_definitions(source_kind,source_key,modifier_key,effect,value,unit,scope,condition_text)
values
  ('constructor','raid','raid_success_pp','Шанс успешного набега',0,'%','Государство',''),
  ('constructor','raid_defense','raid_defense_pp','Шанс защиты при набеге',0,'%','Государство','')
on conflict do nothing;

create or replace function fauxlore.raid_unit_weight(category text) returns numeric
 language sql immutable
as $$ select case category when 'Пехота' then 1.0 when 'Кавалерия' then 1.4 when 'Стрелки' then 1.1 when 'Артиллерия' then 1.8 when 'Осада' then 1.2 when 'Логистика' then 0.4 else 0 end $$;

create or replace function fauxlore.raid_controller(target_province integer) returns integer
 language sql stable security definer set search_path to ''
as $$
  select coalesce(
    (select c.id from fauxlore.map_categories c
      join fauxlore.provinces p on p.id=target_province
      where c.layer='states' and p.occupation is not null and lower(c.name)=lower(p.occupation) limit 1),
    (select v.category_id from fauxlore.province_values v where v.province_id=target_province and v.layer='states'))
$$;

create or replace function fauxlore.raid_preview(target_province integer, target_formation bigint)
 returns jsonb
 language plpgsql stable security definer set search_path to ''
as $function$
declare f fauxlore.military_formations; p fauxlore.provinces; controller integer; attacker integer;
  attacker_power numeric:=0; garrison_power numeric:=0; field_power numeric:=0; defender_power numeric;
  ratio numeric; terrain_value numeric:=0; relief_value numeric:=0; fort_value numeric:=0; owner_value numeric:=0;
  attack_mod numeric:=0; defense_mod numeric:=0; chance numeric; ratio_factor numeric;
  factors jsonb:='[]'::jsonb; calendar_turn integer;
  garrison_list jsonb:='[]'::jsonb; field_list jsonb:='[]'::jsonb; army_list jsonb:='[]'::jsonb;
  blocked boolean:=false; reason text:=''; remaining integer;
begin
  select * into f from fauxlore.military_formations where id=target_formation;
  if not found or not f.active or f.domain<>'land' or f.transported_by is not null then
    raise sqlstate '22023' using message='Армия не может совершить набег';
  end if;
  select * into p from fauxlore.provinces where id=target_province;
  if not found or p.kind<>'land' then raise sqlstate '22023' using message='Набег возможен только на сухопутную провинцию'; end if;
  if f.province_id<>target_province then raise sqlstate '22023' using message='Армия должна находиться в провинции'; end if;
  if exists(select 1 from fauxlore.military_battles b where b.status='pending'
      and b.participants @> jsonb_build_array(jsonb_build_object('formation_id',target_formation))) then
    raise sqlstate '55000' using message='Армия ожидает решения судьи по сражению';
  end if;
  select turn into calendar_turn from fauxlore.game_calendar where singleton;
  attacker:=f.state_id;
  controller:=fauxlore.raid_controller(target_province);

  select coalesce(sum(fu.quantity*fauxlore.raid_unit_weight(u.category)),0),
         coalesce(jsonb_agg(jsonb_build_object('name',u.name,'category',u.category,'quantity',fu.quantity) order by u.name),'[]'::jsonb)
    into attacker_power,army_list
    from fauxlore.military_formation_units fu join fauxlore.military_unit_catalog u on u.id=fu.unit_id
    where fu.formation_id=target_formation;

  select coalesce(sum(gu.quantity*fauxlore.raid_unit_weight(u.category)),0),
         coalesce(jsonb_agg(jsonb_build_object('name',u.name,'category',u.category,'quantity',gu.quantity) order by u.name),'[]'::jsonb)
    into garrison_power,garrison_list
    from fauxlore.garrison_units gu join fauxlore.military_unit_catalog u on u.id=gu.unit_id
    where gu.province_id=target_province;

  select coalesce(sum(fu.quantity*fauxlore.raid_unit_weight(u.category)),0),
         coalesce(jsonb_agg(distinct jsonb_build_object('id',df.id,'name',df.name,'soldiers',df.soldiers) ),'[]'::jsonb)
    into field_power,field_list
    from (
      select df.id,df.name,coalesce(sum(fu.quantity),0) soldiers
      from fauxlore.military_formations df
      left join fauxlore.military_formation_units fu on fu.formation_id=df.id
      where df.province_id=target_province and df.state_id=controller and df.active and df.domain='land'
        and df.transported_by is null and df.id<>target_formation
      group by df.id,df.name
    ) df
    left join fauxlore.military_formation_units fu on fu.formation_id=df.id
    left join fauxlore.military_unit_catalog u on u.id=fu.unit_id;
  defender_power:=garrison_power+field_power;

  terrain_value:=case p.landform when 'forest' then -10 when 'marsh' then -20 when 'ephemeral_wastes' then -5 else 0 end;
  relief_value:=case p.relief when 'hills' then -5 when 'mountains' then -15 when 'high_mountains' then -25 else 0 end;
  select coalesce(max(least(25,(fort_level+wall_level)*5)),0) into fort_value
    from fauxlore.garrison_sites where province_id=target_province;
  fort_value:=-fort_value;
  owner_value:=case when attacker is not null and controller=attacker then 20 when controller is null then 0 else -10 end;
  if attacker is not null then
    attack_mod:=100*fauxlore.state_permanent_modifier_total(attacker,array['raid_success_pp'],target_province,null);
  end if;
  if controller is not null then
    defense_mod:=100*fauxlore.state_permanent_modifier_total(controller,array['raid_defense_pp'],target_province,null);
  end if;
  if defender_power<=0 then ratio_factor:=30;
  elsif attacker_power<=0 then ratio_factor:=-30;
  else ratio_factor:=greatest(-30,least(30,30*ln(attacker_power/defender_power)/ln(2)));
  end if;
  chance:=greatest(0,least(100,100+terrain_value+relief_value+fort_value+owner_value+attack_mod-defense_mod+ratio_factor));
  if f.raid_blocked_turn is not null and f.raid_blocked_turn>=calendar_turn then
    blocked:=true; reason:='Армия уже провалила набег в этом ходу'; remaining:=0;
  elsif f.raid_success_turn=calendar_turn and f.raid_success_count>=3 then
    blocked:=true; reason:='Исчерпан лимит трёх успешных набегов за ход'; remaining:=0;
  else
    remaining:=3-case when f.raid_success_turn=calendar_turn then coalesce(f.raid_success_count,0) else 0 end;
  end if;

  factors:=jsonb_build_array(
    jsonb_build_object('label','Местность','value',terrain_value),
    jsonb_build_object('label','Рельеф','value',relief_value),
    jsonb_build_object('label','Укрепления','value',fort_value),
    jsonb_build_object('label','Владелец провинции','value',owner_value),
    jsonb_build_object('label','Соотношение сил','value',round(ratio_factor,1)),
    jsonb_build_object('label','Модификаторы набега','value',round(attack_mod,1)),
    jsonb_build_object('label','Модификаторы защиты','value',round(-defense_mod,1))
  );

  return jsonb_build_object(
    'province_id',target_province,'province_name',p.name,'formation_id',f.id,'formation_name',f.name,
    'attacker_state_id',attacker,
    'attacker_state',(select name from fauxlore.map_categories where layer='states' and id=attacker),
    'defender_state_id',controller,
    'defender_state',(select name from fauxlore.map_categories where layer='states' and id=controller),
    'army',army_list,'garrison',garrison_list,'defender_formations',field_list,
    'attacker_power',round(attacker_power,1),'garrison_power',round(garrison_power,1),'field_power',round(field_power,1),
    'defender_power',round(defender_power,1),'chance',round(chance,1),'factors',factors,
    'blocked',blocked,'blocked_reason',reason,'remaining_raids',remaining,
    'own_province',attacker is not null and controller=attacker,
    'fort_level',(select coalesce(max(fort_level+wall_level),0) from fauxlore.garrison_sites where province_id=target_province));
end $function$;

create or replace function fauxlore.raid_execute(target_province integer, target_formation bigint, request_id uuid)
 returns jsonb
 language plpgsql security definer set search_path to ''
as $function$
declare preview jsonb; f fauxlore.military_formations; p fauxlore.provinces; controller integer; attacker integer;
  calendar_turn integer; chance numeric; roll integer; success boolean; pct integer; lost integer; loot numeric;
  army_losses jsonb:='[]'::jsonb; garrison_losses jsonb:='[]'::jsonb; result jsonb;
  year_value integer; actor_id bigint;
begin
  if request_id is null then raise sqlstate '22023' using message='Нужен идентификатор команды'; end if;
  perform pg_advisory_xact_lock(hashtextextended('raid:'||target_province::text,0));
  select * into p from fauxlore.provinces where id=target_province for update;
  select * into f from fauxlore.military_formations where id=target_formation for update;
  preview:=fauxlore.raid_preview(target_province,target_formation);
  if (preview->>'blocked')::boolean then raise sqlstate '22023' using message=preview->>'blocked_reason'; end if;
  chance:=(preview->>'chance')::numeric;
  if chance<=0 then raise sqlstate '22023' using message='Шанс набега равен нулю'; end if;
  select year,turn into year_value,calendar_turn from fauxlore.game_calendar where singleton;
  actor_id:=(fauxlore.current_account()).id;
  attacker:=f.state_id; controller:=(preview->>'defender_state_id')::integer;
  roll:=1+floor(random()*100)::integer;
  success:=roll>(100-chance);

  if success then
    pct:=5+floor(random()*11)::integer;
    lost:=greatest(0,least(20,least(greatest(0,p.development-10),round(p.development*pct/100.0)::integer)));
    if lost>0 then
      update fauxlore.provinces set development=development-lost where id=target_province;
      loot:=lost*(1000+floor(random()*4001)::integer);
      if attacker is not null and controller=attacker then loot:=floor(loot*0.5); end if;
      if attacker is null then loot:=0; end if;
      if loot>0 then
        update fauxlore.state_treasuries set balance=balance+loot,updated_at=now()
        where state_id=attacker and estate='Корона';
        if not found then raise sqlstate '55000' using message='Нет казны для начисления лута'; end if;
      end if;
    else loot:=0; end if;
    update fauxlore.military_formations set
      raid_success_turn=calendar_turn,
      raid_success_count=case when raid_success_turn=calendar_turn then raid_success_count+1 else 1 end,
      raid_blocked_turn=null
      where id=target_formation;
    result:=jsonb_build_object('success',true,'roll',roll,'chance',chance,'development_lost',lost,'loot',loot);
  else
    army_losses:=fauxlore.raid_apply_formation_losses(target_formation,1+floor(random()*20)::integer);
    garrison_losses:=fauxlore.raid_apply_garrison_losses(target_province,1+floor(random()*10)::integer);
    update fauxlore.military_formations set raid_success_count=3,raid_blocked_turn=calendar_turn where id=target_formation;
    result:=jsonb_build_object('success',false,'roll',roll,'chance',chance,'development_lost',0,'loot',0,
      'army_losses',army_losses,'garrison_losses',garrison_losses);
  end if;

  insert into fauxlore.raid_events(province_id,attacker_state_id,formation_id,defender_state_id,year,turn,chance,roll,success,
    development_lost,loot,army_losses,garrison_losses,factors,created_by)
  values(target_province,attacker,target_formation,controller,year_value,calendar_turn,chance,roll,success,
    coalesce((result->>'development_lost')::integer,0),coalesce((result->>'loot')::numeric,0),
    coalesce(result->'army_losses','[]'::jsonb),coalesce(result->'garrison_losses','[]'::jsonb),
    preview->'factors',actor_id);

  insert into fauxlore.notifications(account_id,kind,title,message)
  select distinct recipients.account_id,'raid',case when success then 'Набег удался' else 'Набег провалился' end,
    case when success then 'Набег на провинцию '||p.name||' удался: потеряно '||coalesce((result->>'development_lost'),'0')||' развития.'
      else 'Набег на провинцию '||p.name||' провалился.' end
  from (select distinct ast.account_id from fauxlore.account_states ast
        where ast.layer='states' and ast.state_id in (attacker,controller)
        union select ac.id from fauxlore.accounts ac where ac.role='admin') recipients
  where recipients.account_id is not null;

  update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
  return result;
end $function$;

create or replace function fauxlore.raid_apply_formation_losses(target_formation bigint, loss_pct integer)
 returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare row_record record; result jsonb:='[]'::jsonb; loss integer;
begin
  for row_record in select fu.unit_id,fu.quantity,u.name,u.category from fauxlore.military_formation_units fu
    join fauxlore.military_unit_catalog u on u.id=fu.unit_id where fu.formation_id=target_formation loop
    loss:=floor(row_record.quantity*loss_pct/100.0)::integer;
    if loss>0 then
      update fauxlore.military_formation_units set quantity=quantity-loss
      where formation_id=target_formation and unit_id=row_record.unit_id;
      result:=result||jsonb_build_array(jsonb_build_object('name',row_record.name,'lost',loss));
    end if;
  end loop;
  delete from fauxlore.military_formation_units where formation_id=target_formation and quantity<=0;
  return result;
end $function$;

create or replace function fauxlore.raid_apply_garrison_losses(target_province integer, loss_pct integer)
 returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare row_record record; result jsonb:='[]'::jsonb; loss integer;
begin
  for row_record in select gu.unit_id,gu.quantity,u.name,u.category from fauxlore.garrison_units gu
    join fauxlore.military_unit_catalog u on u.id=gu.unit_id where gu.province_id=target_province loop
    loss:=floor(row_record.quantity*loss_pct/100.0)::integer;
    if loss>0 then
      update fauxlore.garrison_units set quantity=quantity-loss
      where province_id=target_province and unit_id=row_record.unit_id;
      result:=result||jsonb_build_array(jsonb_build_object('name',row_record.name,'lost',loss));
    end if;
  end loop;
  delete from fauxlore.garrison_units where province_id=target_province and quantity<=0;
  return result;
end $function$;

create or replace function fauxlore.raid_api(path text, method text, body jsonb, request_id uuid)
 returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare actor fauxlore.accounts; formation_row fauxlore.military_formations; province_value integer; formation_value bigint;
begin
  actor:=fauxlore.current_account();
  if path not in ('my/raids/preview','my/raids/execute','admin/raids/preview','admin/raids/execute') then
    raise sqlstate 'P0002' using message='Метод API набегов не найден'; end if;
  province_value:=nullif(body->>'province_id','')::integer;
  formation_value:=nullif(body->>'formation_id','')::bigint;
  if province_value is null or formation_value is null then raise sqlstate '22023' using message='Укажите провинцию и армию'; end if;
  select * into formation_row from fauxlore.military_formations where id=formation_value;
  if not found then raise sqlstate 'P0002' using message='Армия не найдена'; end if;
  if left(path,3)='my/' then
    if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states where account_id=actor.id and layer='states' and state_id=formation_row.state_id) then
      raise sqlstate '42501' using message='Нет доступа к этой армии'; end if;
  elsif actor.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
  if method<>'POST' then raise sqlstate '22023' using message='Некорректный запрос'; end if;
  if path like '%/preview' then return fauxlore.raid_preview(province_value,formation_value); end if;
  return fauxlore.raid_execute(province_value,formation_value,request_id);
end $function$;

notify pgrst,'reload schema';
