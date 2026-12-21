-- Данные, нужные интерфейсу: направление отступления и target_battle_id в уведомлениях.
begin;

alter table fauxlore.military_battles
  add column if not exists retreat_province_id integer references fauxlore.provinces(id);

do $patch$
declare fn text; old_text text; new_text text;
begin
  fn:=pg_get_functiondef('fauxlore.military_battle_resolve_one(bigint)'::regprocedure);
  old_text:=$old$  update fauxlore.military_battles
    set status='resolved',winner_state_id=v_winner_state,resolved_at=now(),
        resolved_year=v_year_now,resolved_turn=v_turn_now
    where id=b.id;$old$;
  new_text:=$new$  update fauxlore.military_battles
    set status='resolved',winner_state_id=v_winner_state,resolved_at=now(),
        resolved_year=v_year_now,resolved_turn=v_turn_now,retreat_province_id=v_dest
    where id=b.id;$new$;
  if position(old_text in fn)=0 then raise exception 'battle resolve final update marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('public.military_battle_report_api(text,bigint,jsonb)'::regprocedure);
  old_text:=$old$      'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,$old$;
  new_text:=$new$      'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
      'retreat_province_id',b.retreat_province_id,
      'retreat_province_name',(select rp.name from fauxlore.provinces rp where rp.id=b.retreat_province_id),$new$;
  if position(old_text in fn)=0 then raise exception 'battle report resolved marker not found'; end if;
  execute replace(fn,old_text,new_text);

  fn:=pg_get_functiondef('fauxlore.registration_api(text,text,jsonb,uuid)'::regprocedure);
  old_text:=$old$      'target_provinces',n.target_provinces,'target_layer',n.target_layer)$old$;
  new_text:=$new$      'target_provinces',n.target_provinces,'target_layer',n.target_layer,
      'target_battle_id',n.target_battle_id)$new$;
  if position(old_text in fn)=0 then raise exception 'notifications target_battle_id marker not found'; end if;
  execute replace(fn,old_text,new_text);
end $patch$;

notify pgrst,'reload schema';
commit;
