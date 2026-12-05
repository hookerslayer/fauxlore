begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$if event_roll=14 then attack_delta:=attack_delta+10; end if;
    update fauxlore.siege_campaigns set$old$,
    $new$if event_roll=14 then attack_delta:=attack_delta+10; end if;
    if event_roll in (16,18,20,25) then
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event',
          case event_roll when 16 then 'Страшный сон коменданта' when 18 then 'Защитники могут совершить 2 действия' when 20 then 'Атакующие могут совершить 2 действия' else 'Ничего не произошло' end);
    end if;
    update fauxlore.siege_campaigns set$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
