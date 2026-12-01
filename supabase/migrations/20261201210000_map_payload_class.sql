-- Этап 2.2i: класс провинции попадает в снимок карты.
do $migration$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.map_payload()'::regprocedure);
  if position('province_class' in fn)=0 then
    fn:=replace(fn,$m$'province_type','trade_status'$m$,$m$'province_type','province_class','trade_status'$m$);
    execute fn;
  end if;
  fn:=pg_get_functiondef('fauxlore.map_payload_unfiltered()'::regprocedure);
  if position('province_class' in fn)=0 then
    fn:=replace(fn,$m$'province_type','trade_status'$m$,$m$'province_type','province_class','trade_status'$m$);
    execute fn;
  end if;
end $migration$;
notify pgrst,'reload schema';
