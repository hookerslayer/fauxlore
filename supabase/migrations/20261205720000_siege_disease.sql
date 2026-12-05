begin;
alter table fauxlore.siege_campaigns add column if not exists attack_infected boolean not null default false;
alter table fauxlore.siege_campaigns add column if not exists defense_infected boolean not null default false;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_action_cost(text,integer)'::regprocedure);
  fn:=replace(fn,'when action_name=''Децимация'' then 6::numeric','when action_name=''Децимация'' then 6::numeric
    when action_name=''Заразить крепость'' then 2::numeric when action_name=''Санитарные меры'' then 5::numeric');
  fn:=replace(fn,'when action_name=''Начать подкоп'' and coalesce(fort_level,0)>=3 then 6000::numeric','when action_name=''Санитарные меры'' then 1500::numeric
    when action_name=''Начать подкоп'' and coalesce(fort_level,0)>=3 then 6000::numeric');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'''Выжигание окрестностей'',''Децимация'') then','''Выжигание окрестностей'',''Децимация'',''Заразить крепость'',''Санитарные меры'') then');
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'decimation','Децимация: БД атаки +15');
    end if;$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'decimation','Децимация: БД атаки +15');
    elsif body->>'side'='attacker' and body->>'action'='Заразить крепость' then
      if not exists(select 1 from fauxlore.siege_equipment where siege_id=siege_id_value and kind='trebuchet' and quantity>0) then
        raise sqlstate '22023' using message='Для заражения нужен требушет'; end if;
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>50 then
        update fauxlore.siege_campaigns set defense_infected=true,defense_supply=greatest(0,defense_supply-10),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Крепость заражена');
      elsif action_roll<10 then
        update fauxlore.siege_campaigns set attack_infected=true,attack_supply=greatest(0,attack_supply-10),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Лагерь заражён');
      else
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Заражение не удалось: '||action_roll);
      end if;
    elsif body->>'side'='attacker' and body->>'action'='Санитарные меры' then
      update fauxlore.siege_campaigns set attack_infected=false,attack_morale=greatest(0,attack_morale-3),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Санитарные меры: заражение снято');
    end if;$new$);
  fn:=replace(fn,$old$    defense_loss:=defense_loss+case campaign.defense_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;$old$,
    $new$    defense_loss:=defense_loss+case campaign.defense_supply_stage when 1 then 1 when 2 then 1 when 3 then 2 when 4 then 3 else 0 end;
    if campaign.attack_infected then attack_loss:=attack_loss+1; end if;
    if campaign.defense_infected then defense_loss:=defense_loss+1; end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
