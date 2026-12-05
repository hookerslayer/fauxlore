begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll$old$,
    $new$    if event_roll in (16,18,20,25) then
      insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message)
        values(siege_id_value,approved_month,'system','event',
          case event_roll when 16 then 'Страшный сон коменданта' when 18 then 'Защитники могут совершить 2 действия' when 20 then 'Атакующие могут совершить 2 действия' else 'Ничего не произошло' end);
    end if;
    insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
