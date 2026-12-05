begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'insert into fauxlore.siege_months(siege_id,month_index,event_roll,morale_roll,attack_loss,defense_loss,judge_approved,details)','insert into fauxlore.siege_months(siege_id,siege_year,month_index,event_roll,morale_roll,attack_loss,defense_loss,judge_approved,details)');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
