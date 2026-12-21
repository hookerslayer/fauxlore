-- Ручные потери армий входят в ту же «Историю потерь» формирования.
begin;

do $patch$
declare fn text; old_text text; new_text text;
begin
  fn:=pg_get_functiondef('public.military_loss_history_api(text,bigint,jsonb)'::regprocedure);
  old_text:=$old$    where p.formation_id=f.id and b.status='resolved'
      and coalesce((p.losses->>'people_lost')::integer,0)>0
  ) x;$old$;
  new_text:=$new$    where p.formation_id=f.id and b.status='resolved'
      and coalesce((p.losses->>'people_lost')::integer,0)>0
    union all
    select a.year,a.turn,a.created_at,a.id,2,
      jsonb_build_object(
        'source','manual','kind','manual','adjustment_id',a.id,
        'formation_id',a.formation_id,'formation_name',a.formation_name,'domain','land',
        'year',a.year,'turn',a.turn,'cause','Ручное списание потерь администратором',
        'total_loss',a.amount,'people_lost',a.amount,'eligible_lost',a.amount,
        'sailors_lost',0,'ships_lost',0,'unit_losses',a.unit_losses,'hull_losses','[]'::jsonb,
        'loss_percent',null,'occurred_at',a.created_at
      )
    from fauxlore.military_formation_loss_adjustments a
    where a.formation_id=f.id
  ) x;$new$;
  if position(old_text in fn)=0 then raise exception 'loss history manual union marker not found'; end if;
  execute replace(fn,old_text,new_text);
end $patch$;
notify pgrst,'reload schema';
commit;
