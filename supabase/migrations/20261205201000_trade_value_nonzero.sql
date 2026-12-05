begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  fn:=replace(fn,$old$where s.layer='states'
    ),
    consumed as ($old$,$new$where s.layer='states' and f.production<>0
    ),
    consumed as ($new$);
  fn:=replace(fn,$old$where s.layer='states'
    ),
contracts as ($old$,$new$where s.layer='states' and f.consumption<>0
    ),
contracts as ($new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
