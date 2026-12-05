begin;
alter table fauxlore.siege_campaigns add column if not exists ditch_progress integer not null default 0;
alter table fauxlore.siege_campaigns add column if not exists counter_progress integer not null default 0;
alter table fauxlore.siege_campaigns add column if not exists loot_count smallint not null default 0;
alter table fauxlore.siege_campaigns add column if not exists burned boolean not null default false;
alter table fauxlore.siege_campaigns add column if not exists defender_engines integer not null default 0;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Закопать ров' then
      action_roll:=1+floor(random()*100)::integer;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch',case when action_roll>=85 then 'Ров закопан: ' else 'Ров не закопан: ' end||action_roll);$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Закопать ров' then
      action_roll:=1+floor(random()*100)::integer;
      if action_roll+campaign.ditch_progress>=85 then
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch','Ров закопан: '||action_roll);
      else
        update fauxlore.siege_campaigns set ditch_progress=ditch_progress+10,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'ditch','Ров не закопан: '||action_roll||', накопление +10');
      end if;$new$);
  fn:=replace(fn,$old$      if action_roll>=90 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп успешен');
      else insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп не удался: '||action_roll); end if;$old$,
    $new$      if action_roll+campaign.counter_progress>=90 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0,counter_progress=0,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп успешен');
      else update fauxlore.siege_campaigns set counter_progress=counter_progress+5,updated_at=now() where id=siege_id_value;
        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'undermine','Контрподкоп не удался: '||action_roll||', накопление +5'); end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
