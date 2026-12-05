begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_action_cost(text,integer)'::regprocedure);
  fn:=replace(fn,'when action_name=''Заразить крепость'' then 2::numeric','when action_name=''Заразить крепость'' then 2::numeric
    when action_name=''Расплавить стену фаерболами'' then 1::numeric');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'cost_prestige numeric; weather_attack numeric;','cost_prestige numeric; engine_bonus integer; weather_attack numeric;');
  fn:=replace(fn,'''Санитарные меры'',''Починить осадные орудия'') then','''Санитарные меры'',''Починить осадные орудия'',''Расплавить стену фаерболами'') then');
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие починено');
    end if;$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие починено');
    elsif body->>'side'='attacker' and body->>'action'='Расплавить стену фаерболами' then
      select coalesce(sum(u.quantity*case when c.name='Чистокровный маг' then 5 when c.name='Чаромаг' then 1 else 0 end),0)::integer
        into engine_bonus
        from fauxlore.military_formations f join fauxlore.military_formation_units u on u.formation_id=f.id
        join fauxlore.military_unit_catalog c on c.id=u.unit_id
        where f.id=any(campaign.attacker_formation_ids) and f.active;
      if engine_bonus=0 then raise sqlstate '22023' using message='Нужны чистокровные маги или чаромаги'; end if;
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+engine_bonus>=90 then
        update fauxlore.siege_campaigns set breaches=least(3,breaches+1),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Стена расплавлена: брешь');
      elsif action_roll<=10 then
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Маги пострадали от магической болезни');
      else
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fireball','Фаерболы не расплавили стену: '||action_roll);
      end if;
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
