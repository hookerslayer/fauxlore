begin;
alter table fauxlore.siege_campaigns add column if not exists undermine_progress smallint not null default 0;
alter table fauxlore.siege_campaigns add column if not exists undermine_target smallint not null default 0;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    end if;
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^admin/sieges/$old$,$new$    elsif body->>'side'='attacker' and body->>'action'='Начать подкоп' then
      update fauxlore.siege_campaigns set undermine_target=2+fort_level,undermine_progress=0,updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Подкоп начат');
    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>90 then update fauxlore.siege_campaigns set breaches=least(3,breaches+2),defense_morale=greatest(0,defense_morale-5),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Стены подожжены: две бреши');
      elsif action_roll>50 then update fauxlore.siege_campaigns set breaches=least(3,breaches+1),defense_morale=greatest(0,defense_morale-3),updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Стены подожжены: брешь');
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'fire','Поджог не удался'); end if;
    elsif body->>'side'='attacker' and body->>'action'='Отравить источники воды' then
      update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-5),attack_supply=greatest(0,attack_supply-1),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'water','Источники воды отравлены');
    elsif body->>'side'='defender' and body->>'action'='Ночная вылазка' then
      update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'sortie','Ночная вылазка: снабжение атаки -3');
    elsif body->>'side'='defender' and body->>'action'='Контрподкоп' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll>=90 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп успешен');
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп не удался: '||action_roll); end if;
    elsif body->>'side'='defender' and body->>'action'='Усилить оборону' then
      update fauxlore.siege_campaigns set defense_morale=least(100,defense_morale+5),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'defense','Оборона усилена: БД +5');
    end if;
    return fauxlore.siege_snapshot(siege_id_value);
  end if;

  if path ~ '^admin/sieges/$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
