begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,$old$'casualties',coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from fauxlore.siege_casualties x where x.siege_id=c.id),'[]'::jsonb))$old$,
    $new$'casualties',coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from fauxlore.siege_casualties x where x.siege_id=c.id),'[]'::jsonb),
    'equipment',coalesce((select jsonb_agg(to_jsonb(e) order by e.kind) from fauxlore.siege_equipment e where e.siege_id=c.id),'[]'::jsonb))$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$bonus:=campaign.breaches*10+case when campaign.gates_broken then 15 else 0 end$old$,
    $new$bonus:=campaign.breaches*10+case when campaign.gates_broken then 15 else 0 end
    +case when exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind='mantlets' and e.quantity>0) then 5 else 0 end$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
