begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,$old$'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,$old$,
    $new$'breaches',c.breaches,'gates_broken',c.gates_broken,'status',c.status,'assault_stage',c.assault_stage,$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
