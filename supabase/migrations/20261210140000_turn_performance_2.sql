-- 2026.12.10: ускорение хода, часть 2. Дорогие расчёты вынесены до записей,
-- обновления сгруппированы.

create or replace function fauxlore.advance_colonization_missions() returns trigger
 language plpgsql security definer set search_path to ''
as $function$
declare m record; crown_balance numeric; current_year integer; current_turn integer; state_name text;
  duration_value integer; cost_value numeric; costs jsonb:='{}'; durations jsonb:='{}';
begin
  if (new.year,new.turn)=(old.year,old.turn) then return new; end if;
  update fauxlore.provinces
  set colony_turns_remaining = case when colony_turns_remaining > 0 then colony_turns_remaining - 1 else 0 end
  where kind = 'land' and province_class = 'Колония' and colony_turns_remaining is not null;

  update fauxlore.provinces
  set province_class = 'Поселение', colony_turns_remaining = null
  where kind = 'land' and province_class = 'Колония' and colony_turns_remaining = 0;

  -- Сначала считаем стоимость и срок без записи: иначе каждый UPDATE сбрасывает
  -- кэш планов, и следующий вызов модификаторов пересобирает план.
  for m in select cm.id,cm.state_id,cm.province_id from fauxlore.colonization_missions cm where cm.status='active' order by cm.id loop
    costs:=costs||jsonb_build_object(m.id,floor(1000*fauxlore.state_cost_multiplier(m.state_id)));
    durations:=durations||jsonb_build_object(m.id,greatest(1,4+floor(fauxlore.state_permanent_modifier_total(m.state_id,array['colonization_duration'],m.province_id,null))::integer));
  end loop;

  for m in select cm.* from fauxlore.colonization_missions cm where cm.status='active' order by cm.id for update loop
    cost_value:=(costs->>m.id::text)::numeric;
    duration_value:=(durations->>m.id::text)::integer;
    select balance into crown_balance from fauxlore.state_treasuries where state_id=m.state_id and estate='Корона' for update;
    if coalesce(crown_balance,0)<cost_value then
      update fauxlore.colonization_missions set status='failed',finished_year=new.year,finished_turn=new.turn where id=m.id;
      update fauxlore.state_profiles set recruits=recruits+m.recruits_reserved where state_id=m.state_id;
      update fauxlore.provinces
      set province_class='Поселение', colony_turns_remaining=null
      where id=m.province_id
        and not exists(select 1 from fauxlore.province_values ov where ov.province_id=m.province_id and ov.layer='states');
      select name into state_name from fauxlore.map_categories where layer='states' and id=m.state_id;
      insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer)
      select recipients.account_id,'colonization_failed','Колонизация сорвана','Миссия в провинции '||(select name from fauxlore.provinces where id=m.province_id)||' прекращена: в казне не хватило средств на содержание. Провинция снова нейтральна.',array[m.province_id],'states'
      from (select distinct ast.account_id from fauxlore.account_states ast where ast.layer='states' and ast.state_id=m.state_id union select ac.id from fauxlore.accounts ac where ac.role='admin') recipients;
      continue;
    end if;
    update fauxlore.state_treasuries set balance=balance-cost_value,updated_at=now() where state_id=m.state_id and estate='Корона';
    update fauxlore.state_profiles sp set treasury=(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=m.state_id) where sp.state_id=m.state_id;
    if m.elapsed_turns>=duration_value-1 then
      update fauxlore.colonization_missions set status='completed',elapsed_turns=duration_value,upkeep_paid=upkeep_paid+cost_value,finished_year=new.year,finished_turn=new.turn where id=m.id;
      insert into fauxlore.province_values(province_id,layer,category_id)
        values(m.province_id,'states',m.state_id) on conflict(province_id,layer) do update set category_id=excluded.category_id;
      update fauxlore.provinces set province_class='Колония', colony_turns_remaining=4 where id=m.province_id;
      update fauxlore.provinces p set province_type=case when exists(select 1 from fauxlore.map_markers mk where mk.province_id=p.id and mk.type='capital') then 'Столичная' when exists(select 1 from fauxlore.map_markers mk where mk.province_id=p.id and mk.type='city') then 'Городская' else 'Регион' end where p.id=m.province_id;
      update fauxlore.state_profiles set recruits=recruits+m.recruits_reserved where state_id=m.state_id;
      insert into fauxlore.notifications(account_id,kind,title,message,target_provinces,target_layer)
      select recipients.account_id,'colonization_completed','Колония основана','Провинция '||(select name from fauxlore.provinces where id=m.province_id)||' теперь принадлежит государству и стала колонией.',array[m.province_id],'states'
      from (select distinct ast.account_id from fauxlore.account_states ast where ast.layer='states' and ast.state_id=m.state_id union select ac.id from fauxlore.accounts ac where ac.role='admin') recipients;
    else
      update fauxlore.colonization_missions set elapsed_turns=elapsed_turns+1,upkeep_paid=upkeep_paid+cost_value where id=m.id;
    end if;
  end loop;
  return new;
end
$function$;

create or replace function fauxlore.apply_permanent_prestige_on_turn() returns trigger
 language plpgsql security definer set search_path to ''
as $function$
declare state_row record; change_value numeric; ids integer[]:='{}'; changes numeric[]:='{}';
begin
  if (new.year,new.turn) is not distinct from (old.year,old.turn) then return new; end if;
  for state_row in select state_id from fauxlore.state_profiles order by state_id loop
    change_value:=fauxlore.state_permanent_modifier_total(state_row.state_id,array['prestige'],null,null);
    if change_value<>0 then ids:=ids||state_row.state_id; changes:=changes||change_value; end if;
  end loop;
  if cardinality(ids)>0 then
    update fauxlore.state_profiles sp
       set prestige=greatest(0,coalesce(sp.prestige,0)+c.change)
      from unnest(ids,changes) as c(id,change)
     where sp.state_id=c.id;
  end if;
  return new;
end
$function$;

notify pgrst,'reload schema';
