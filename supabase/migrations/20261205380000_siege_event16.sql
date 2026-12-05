begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    if event_roll in (16,18,20,25) then
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event',
          case event_roll when 16 then 'Страшный сон коменданта' when 18 then 'Защитники могут совершить 2 действия' when 20 then 'Атакующие могут совершить 2 действия' else 'Ничего не произошло' end);
    end if;$old$,
    $new$    if event_roll=16 then
      action_roll:=1+floor(random()*4)::integer;
      if action_roll=1 then update fauxlore.siege_campaigns set attack_morale=greatest(0,attack_morale-5) where id=siege_id_value;
      elsif action_roll=2 then update fauxlore.siege_campaigns set attack_supply=greatest(0,attack_supply-3) where id=siege_id_value;
      elsif action_roll=3 then update fauxlore.siege_campaigns set undermine_target=0,undermine_progress=0 where id=siege_id_value;
      else update fauxlore.siege_campaigns set defense_morale=least(100,defense_morale+5) where id=siege_id_value; end if;
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event','Страшный сон коменданта: случайное действие '||action_roll);
    elsif event_roll in (18,20,25) then
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event',
          case event_roll when 18 then 'Защитники могут совершить 2 действия' when 20 then 'Атакующие могут совершить 2 действия' else 'Ничего не произошло' end);
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
