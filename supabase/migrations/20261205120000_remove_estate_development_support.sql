-- Удаление механик: развитие провинций сословиями, общественные расходы,
-- поддержка сословий и военный налог, а также сословное финансирование гарнизонов.
begin;

drop trigger if exists zzz_estate_investments_after_turn on fauxlore.game_calendar;
drop trigger if exists zzz_estate_social_after_turn on fauxlore.game_calendar;
drop trigger if exists zzzzz_estate_fiscal_events on fauxlore.game_calendar;
drop trigger if exists turn_test_snapshot_capture_estate_investments on fauxlore.turn_test_snapshot;
drop trigger if exists turn_test_snapshot_restore_estate_investments on fauxlore.turn_test_snapshot;
drop trigger if exists turn_test_snapshot_capture_estate_social on fauxlore.turn_test_snapshot;
drop trigger if exists turn_test_snapshot_restore_estate_social on fauxlore.turn_test_snapshot;
drop trigger if exists turn_test_snapshot_capture_estate_fiscal on fauxlore.turn_test_snapshot;
drop trigger if exists turn_test_snapshot_restore_estate_fiscal on fauxlore.turn_test_snapshot;

drop function if exists public.estate_investment_api(text,integer,jsonb);
drop function if exists public.estate_social_api(text,integer,text);
drop function if exists public.estate_fiscal_api(text,integer,jsonb);
drop function if exists fauxlore.advance_estate_fiscal_events();
drop function if exists fauxlore.advance_estate_social_actions();
drop function if exists fauxlore.settle_estate_investments();
drop function if exists fauxlore.estate_investment_candidate(integer,text,integer,integer,integer);
drop function if exists fauxlore.capture_test_turn_estate_fiscal();
drop function if exists fauxlore.capture_test_turn_estate_investments();
drop function if exists fauxlore.capture_test_turn_estate_social();
drop function if exists fauxlore.restore_test_turn_estate_fiscal();
drop function if exists fauxlore.restore_test_turn_estate_investments();
drop function if exists fauxlore.restore_test_turn_estate_social();

drop table if exists fauxlore.estate_investment_events cascade;
drop table if exists fauxlore.estate_investment_policies cascade;
drop table if exists fauxlore.estate_social_actions cascade;
drop table if exists fauxlore.estate_fiscal_events cascade;

-- Снимок хода больше не содержит инвестиционные события.
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.turn_snapshot_payload()'::regprocedure);
  fn:=regexp_replace(fn,E'\\s*''estate_investment_events'',[^\\n]*\\n','','n');
  execute fn;
end $patch$;

-- Все гарнизоны снова финансирует Корона; сословное спонсорство недоступно.
update fauxlore.garrison_sites set sponsor_estate='Корона' where sponsor_estate<>'Корона';
alter table fauxlore.garrison_sites alter column sponsor_estate set default 'Корона';

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.garrison_api(text,integer,integer,jsonb)'::regprocedure);
  fn:=regexp_replace(fn,E'if action=''sponsor'' then.*?end if;','if action=''sponsor'' then raise sqlstate ''22023'' using message=''Финансирование гарнизонов сословиями удалено''; end if;','n');
  execute fn;
end $patch$;

notify pgrst,'reload schema';
commit;
