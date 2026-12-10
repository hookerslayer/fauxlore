-- 2026.12.10: статус расы/религии должен влиять на уже идущую ассимиляцию.
-- Раньше срок задавался только в момент старта, поэтому смена статуса
-- (например, на «Истребление») не ускоряла отсчёт.

alter table fauxlore.provinces add column if not exists race_assimilation_duration_applied integer;
alter table fauxlore.provinces add column if not exists religion_assimilation_duration_applied integer;

-- Восстанавливаем срок, от которого шёл отсчёт, и сразу пересчитываем остаток
-- с зачётом прошедших ходов. Если остаток не больше текущего срока, считаем,
-- что ассимиляция и так идёт с этим сроком.
do $migration$
declare r record; cur integer; applied integer;
begin
  for r in
    select p.id,
      p.religion_assimilation_turns religion_turns,
      p.race_assimilation_turns race_turns,
      coalesce((select gp.status
                  from fauxlore.province_values rel
                  join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states'
                  left join fauxlore.state_group_politics gp on gp.state_id=owner.category_id
                    and gp.group_type='religion' and gp.group_key=rel.category_id::text
                 where rel.province_id=p.id and rel.layer='religions'),'Невмешательство') religion_status,
      coalesce((select gp.status
                  from fauxlore.province_values race
                  join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states'
                  left join fauxlore.state_group_politics gp on gp.state_id=owner.category_id
                    and gp.group_type='race' and gp.group_key=race.category_id::text
                 where race.province_id=p.id and race.layer='races'),'Невмешательство') race_status
    from fauxlore.provinces p
    where p.religion_assimilation_turns is not null or p.race_assimilation_turns is not null
  loop
    if r.religion_turns is not null then
      cur:=fauxlore.assimilation_duration(r.religion_status);
      applied:=case when r.religion_turns<=cur then cur when r.religion_turns<=10 then 10 when r.religion_turns<=30 then 30 else 60 end;
      update fauxlore.provinces
         set religion_assimilation_turns=greatest(1,least(300,r.religion_turns+cur-applied)),
             religion_assimilation_duration_applied=cur
       where id=r.id;
    end if;
    if r.race_turns is not null then
      cur:=fauxlore.assimilation_duration(r.race_status);
      applied:=case when r.race_turns<=cur then cur when r.race_turns<=10 then 10 when r.race_turns<=30 then 30 else 60 end;
      update fauxlore.provinces
         set race_assimilation_turns=greatest(1,least(300,r.race_turns+cur-applied)),
             race_assimilation_duration_applied=cur
       where id=r.id;
    end if;
  end loop;
end
$migration$;

create or replace function fauxlore.process_province_assimilation() returns integer
 language plpgsql security definer set search_path to ''
as $function$
declare province_row record; group_kind text; source_id integer; target_id integer;
  status_value text; remaining integer; stored_target integer; changed integer:=0; touched boolean:=false;
  old_modifier integer; desired_modifier integer; adjusted_remaining integer;
  duration_applied integer; current_duration integer;
begin
  for province_row in
    select p.id,p.occupation,owner.category_id state_id,sp.official_race_id,sp.official_religion_id,
      race.category_id race_id,religion.category_id religion_id,
      p.race_assimilation_turns,p.race_assimilation_target_id,p.race_assimilation_duration_applied,
      p.religion_assimilation_turns,p.religion_assimilation_target_id,p.religion_assimilation_duration_applied,
      p.race_assimilation_modifier_applied,p.religion_assimilation_modifier_applied
    from fauxlore.provinces p
    join fauxlore.province_values owner on owner.province_id=p.id and owner.layer='states'
    join fauxlore.state_profiles sp on sp.state_id=owner.category_id
    left join fauxlore.province_values race on race.province_id=p.id and race.layer='races'
    left join fauxlore.province_values religion on religion.province_id=p.id and religion.layer='religions'
    where p.kind='land'
    order by p.id
    for update of p
  loop
    foreach group_kind in array array['race','religion'] loop
      if group_kind='race' then
        source_id:=province_row.race_id;target_id:=province_row.official_race_id;
        remaining:=province_row.race_assimilation_turns;stored_target:=province_row.race_assimilation_target_id;
        old_modifier:=province_row.race_assimilation_modifier_applied;duration_applied:=province_row.race_assimilation_duration_applied;
      else
        source_id:=province_row.religion_id;target_id:=province_row.official_religion_id;
        remaining:=province_row.religion_assimilation_turns;stored_target:=province_row.religion_assimilation_target_id;
        old_modifier:=province_row.religion_assimilation_modifier_applied;duration_applied:=province_row.religion_assimilation_duration_applied;
      end if;
      if source_id is null or target_id is null then continue; end if;
      if source_id=target_id then
        if remaining is not null or stored_target is not null or duration_applied is not null then
          if group_kind='race' then
            update fauxlore.provinces set race_assimilation_turns=null,race_assimilation_target_id=null,race_assimilation_duration_applied=null where id=province_row.id;
          else
            update fauxlore.provinces set religion_assimilation_turns=null,religion_assimilation_target_id=null,religion_assimilation_duration_applied=null where id=province_row.id;
          end if;
          touched:=true;
        end if;
        continue;
      end if;
      -- Occupation suspends the owner's assimilation rather than advancing it.
      if province_row.occupation is not null then continue; end if;
      select coalesce(gp.status,'Невмешательство') into status_value
      from fauxlore.state_profiles sp
      left join fauxlore.state_group_politics gp on gp.state_id=sp.state_id
        and gp.group_type=group_kind and gp.group_key=source_id::text
      where sp.state_id=province_row.state_id;
      current_duration:=fauxlore.assimilation_duration(coalesce(status_value,'Невмешательство'));
      if remaining is null or stored_target is distinct from target_id then
        remaining:=current_duration;duration_applied:=current_duration;old_modifier:=0;
      elsif duration_applied is distinct from current_duration then
        -- Смена статуса: засчитываем прошедшие ходы и сдвигаем остаток.
        remaining:=greatest(1,least(300,remaining+current_duration-coalesce(duration_applied,current_duration)));
        duration_applied:=current_duration;
      end if;
      desired_modifier:=round(fauxlore.state_permanent_modifier_total(province_row.state_id,array[case group_kind when 'race' then 'race_assimilation_turns' else 'religion_assimilation_turns' end],province_row.id,null))::integer;
      adjusted_remaining:=greatest(1,least(300,remaining+desired_modifier-old_modifier));
      old_modifier:=old_modifier+adjusted_remaining-remaining;remaining:=adjusted_remaining;
      if group_kind='race' and old_modifier is distinct from province_row.race_assimilation_modifier_applied then
        update fauxlore.provinces set race_assimilation_modifier_applied=old_modifier,race_assimilation_duration_applied=duration_applied where id=province_row.id;
      elsif group_kind='religion' and old_modifier is distinct from province_row.religion_assimilation_modifier_applied then
        update fauxlore.provinces set religion_assimilation_modifier_applied=old_modifier,religion_assimilation_duration_applied=duration_applied where id=province_row.id;
      end if;
      if remaining<=1 then
        update fauxlore.province_values set category_id=target_id
        where province_id=province_row.id and layer=case group_kind when 'race' then 'races' else 'religions' end
          and category_id=source_id;
        if found then changed:=changed+1; end if;
        if group_kind='race' then
          update fauxlore.provinces set race_assimilation_turns=null,race_assimilation_target_id=null,race_assimilation_duration_applied=null where id=province_row.id;
        else
          update fauxlore.provinces set religion_assimilation_turns=null,religion_assimilation_target_id=null,religion_assimilation_duration_applied=null where id=province_row.id;
        end if;
        touched:=true;
      elsif group_kind='race' then
        update fauxlore.provinces set race_assimilation_turns=remaining-1,
          race_assimilation_target_id=target_id,race_assimilation_duration_applied=duration_applied where id=province_row.id;
        touched:=true;
      else
        update fauxlore.provinces set religion_assimilation_turns=remaining-1,
          religion_assimilation_target_id=target_id,religion_assimilation_duration_applied=duration_applied where id=province_row.id;
        touched:=true;
      end if;
    end loop;
  end loop;
  if touched or changed>0 then
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
  end if;
  return changed;
end
$function$;

-- Ручная установка срока администратором: следующий ход инициализирует срок
-- текущего статуса без сдвига.
create or replace function fauxlore.set_province_assimilation(province_id integer, payload jsonb) returns jsonb
 language plpgsql security definer set search_path to ''
as $function$
#variable_conflict use_variable
declare actor fauxlore.accounts; province_row fauxlore.provinces; state_id integer;
  official_race integer; official_religion integer; race_id integer; religion_id integer;
  race_turns integer; religion_turns integer;
begin
  actor:=fauxlore.current_account();
  if actor.role<>'admin' then raise sqlstate '42501' using message='Изменять срок ассимиляции может только администратор'; end if;
  if jsonb_typeof(payload) is distinct from 'object' or payload-array['race_turns','religion_turns']<>'{}'::jsonb
    or not(payload?'race_turns') or not(payload?'religion_turns') then
    raise sqlstate '22023' using message='Укажите сроки ассимиляции расы и религии'; end if;
  select * into province_row from fauxlore.provinces where id=province_id and kind='land' for update;
  if not found then raise sqlstate 'P0002' using message='Сухопутная провинция не найдена'; end if;
  select owner.category_id,sp.official_race_id,sp.official_religion_id,race.category_id,religion.category_id
    into state_id,official_race,official_religion,race_id,religion_id
  from fauxlore.province_values owner join fauxlore.state_profiles sp on sp.state_id=owner.category_id
  left join fauxlore.province_values race on race.province_id=province_id and race.layer='races'
  left join fauxlore.province_values religion on religion.province_id=province_id and religion.layer='religions'
  where owner.province_id=province_id and owner.layer='states';
  if not found then raise sqlstate '22023' using message='Провинция должна принадлежать государству'; end if;
  if jsonb_typeof(payload->'race_turns') not in ('number','null') or jsonb_typeof(payload->'religion_turns') not in ('number','null') then
    raise sqlstate '22023' using message='Срок должен быть целым числом от 0 до 300'; end if;
  race_turns:=case when payload->'race_turns'='null'::jsonb then 0 else (payload->>'race_turns')::integer end;
  religion_turns:=case when payload->'religion_turns'='null'::jsonb then 0 else (payload->>'religion_turns')::integer end;
  if race_turns not between 0 and 300 or religion_turns not between 0 and 300 then
    raise sqlstate '22023' using message='Срок должен быть целым числом от 0 до 300'; end if;
  if race_turns>0 and (race_id is null or race_id=official_race) then raise sqlstate '22023' using message='В этой провинции нет расы для ассимиляции'; end if;
  if religion_turns>0 and (religion_id is null or religion_id=official_religion) then raise sqlstate '22023' using message='В этой провинции нет религии для ассимиляции'; end if;
  update fauxlore.provinces set
    race_assimilation_turns=nullif(race_turns,0),race_assimilation_target_id=case when race_turns>0 then official_race else null end,
    race_assimilation_modifier_applied=0,race_assimilation_duration_applied=null,
    religion_assimilation_turns=nullif(religion_turns,0),religion_assimilation_target_id=case when religion_turns>0 then official_religion else null end,
    religion_assimilation_modifier_applied=0,religion_assimilation_duration_applied=null
  where id=province_id returning * into province_row;
  return to_jsonb(province_row);
end
$function$;

notify pgrst,'reload schema';
