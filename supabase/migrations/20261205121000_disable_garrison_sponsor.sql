begin;
do $patch$
declare fn text; start_pos integer; end_pos integer; old_block text;
begin
  fn:=pg_get_functiondef('public.garrison_api(text,integer,integer,jsonb)'::regprocedure);
  start_pos:=position($m$ if action='sponsor' then$m$ in fn);
  end_pos:=start_pos+position($m$ if action not in ('hire','build'$m$ in substring(fn from start_pos))-1;
  if start_pos=0 or end_pos<=start_pos then raise exception 'garrison sponsor block not found'; end if;
  old_block:=substring(fn from start_pos for end_pos-start_pos);
  fn:=replace(fn,old_block,$r$ if action='sponsor' then raise sqlstate '22023' using message='Финансирование гарнизонов сословиями удалено'; end if;
$r$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
