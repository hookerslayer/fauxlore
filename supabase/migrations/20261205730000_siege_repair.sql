begin;
alter table fauxlore.siege_equipment add column if not exists damaged integer not null default 0;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'update fauxlore.siege_equipment set quantity=greatest(0,quantity-1)
            where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in (''trebuchet'',''culverin'',''bombard'') and quantity>0 limit 1);',
    'update fauxlore.siege_equipment set quantity=greatest(0,quantity-1),damaged=damaged+1
            where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in (''trebuchet'',''culverin'',''bombard'') and quantity>0 limit 1);');
  fn:=replace(fn,'update fauxlore.siege_equipment set quantity=greatest(0,quantity-1)
          where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in (''trebuchet'',''culverin'',''bombard'') and quantity>0 limit 1);',
    'update fauxlore.siege_equipment set quantity=greatest(0,quantity-1),damaged=damaged+1
          where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and kind in (''trebuchet'',''culverin'',''bombard'') and quantity>0 limit 1);');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_action_cost(text,integer)'::regprocedure);
  fn:=replace(fn,'when action_name=''Санитарные меры'' then 1500::numeric','when action_name=''Санитарные меры'' then 1500::numeric
    when action_name=''Починить осадные орудия'' then 300::numeric');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'''Заразить крепость'',''Санитарные меры'') then','''Заразить крепость'',''Санитарные меры'',''Починить осадные орудия'') then');
  fn:=replace(fn,$old$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Санитарные меры: заражение снято');
    end if;$old$,
    $new$      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'disease','Санитарные меры: заражение снято');
    elsif body->>'side'='attacker' and body->>'action'='Починить осадные орудия' then
      if not exists(select 1 from fauxlore.siege_equipment where siege_id=siege_id_value and damaged>0) then
        raise sqlstate '22023' using message='Нет повреждённых орудий'; end if;
      update fauxlore.siege_equipment set quantity=quantity+1,damaged=damaged-1
        where ctid=(select ctid from fauxlore.siege_equipment where siege_id=siege_id_value and damaged>0 limit 1);
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,'equipment','Осадное орудие починено');
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
