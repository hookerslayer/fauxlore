-- Межрыночные потоки отключены: генерация остановлена, API и маршрут удалены,
-- накопленные записи очищены. Таблица оставлена как пустая оболочка для
-- совместимости исторических отчётных функций.
begin;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.clear_trade_zones_after_budget()'::regprocedure);
  fn:=replace(fn,'  perform fauxlore.clear_trade_interzone_after_budget(new.year,new.turn);','');
  execute fn;
end $patch$;

truncate fauxlore.trade_interzone_settlements;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=regexp_replace(fn,E'\\s*elsif path=''my/trade-interzone'' then return fauxlore\\.trade_interzone_api\\(path,method,body,request_id\\);','','n');
  execute fn;
end $patch$;

drop function if exists fauxlore.trade_interzone_api(text,text,jsonb,uuid);
drop function if exists fauxlore.clear_trade_interzone_after_budget(integer,integer);
notify pgrst,'reload schema';
commit;
