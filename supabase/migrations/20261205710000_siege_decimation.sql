begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_action_cost(text,integer)'::regprocedure);
  fn:=replace(fn,'when action_name in (''Ограбить местных'') then 6::numeric','when action_name in (''Ограбить местных'') then 6::numeric
    when action_name=''Децимация'' then 6::numeric');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'''Ограбить местных'',''Выжигание окрестностей'') then','''Ограбить местных'',''Выжигание окрестностей'',''Децимация'') then');
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');
    end if;$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'burn','Окрестности выжжены: снабжение защиты −3');
    elsif body->>'side'='attacker' and body->>'action'='Децимация' then
      if campaign.attack_morale>=40 then raise sqlstate '22023' using message='Децимация доступна только при БД атаки ниже 40%'; end if;
      update fauxlore.siege_campaigns set attack_morale=least(100,attack_morale+15),updated_at=now() where id=siege_id_value;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'decimation','Децимация: БД атаки +15');
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
