begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.trade_resource_surplus(integer,text)'::regprocedure);
  fn:=replace(fn,'  select floor((coalesce','  select (coalesce');
  fn:=replace(fn,'/100)'||chr(10)||'  from output cross join','/100'||chr(10)||'  from output cross join');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
