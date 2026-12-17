-- Лимит торгового маршрута: единый серверный расчёт.
-- trade_api использует помощник и для проверки длины, и для отдачи лимитов
-- в GET my/trade-agreements, чтобы интерфейс не ограничивал маршрут константой 10.
begin;

create or replace function fauxlore.state_trade_route_limit(target_state integer, has_sea boolean)
returns integer
language sql
stable
security definer
set search_path to ''
as $fn$
  select 10+floor(fauxlore.state_permanent_modifier_total(target_state,
    case when coalesce(has_sea,false) then array['sea_trade_range'] else array['land_trade_range'] end,null,null))::integer
$fn$;

revoke all on function fauxlore.state_trade_route_limit(integer,boolean) from public,anon,authenticated;

do $migration$
declare
  def text;
  old_text text;
  new_text text;
begin
  def:=pg_get_functiondef('fauxlore.trade_api(text,text,jsonb,uuid)'::regprocedure);
  if position('state_trade_route_limit' in def)=0 then
    old_text:=$old$    route_limit:=10+floor(fauxlore.state_permanent_modifier_total(state_from,
      case when exists(select 1 from unnest(route_ids) as route_item(id) join fauxlore.provinces p on p.id=route_item.id where p.kind='sea')
        then array['sea_trade_range'] else array['land_trade_range'] end,null,null))::integer;$old$;
    new_text:=$new$    route_limit:=fauxlore.state_trade_route_limit(state_from,exists(select 1 from unnest(route_ids) as route_item(id) join fauxlore.provinces p on p.id=route_item.id where p.kind='sea'));$new$;
    if position(old_text in def)=0 then raise exception 'trade route limit marker not found'; end if;
    def:=replace(def,old_text,new_text);

    old_text:=$old$      'states',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'principles',sp.principles) order by c.name)$old$;
    new_text:=$new$      'states',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'principles',sp.principles,'land_trade_limit',fauxlore.state_trade_route_limit(c.id,false),'sea_trade_limit',fauxlore.state_trade_route_limit(c.id,true)) order by c.name)$new$;
    if position(old_text in def)=0 then raise exception 'trade states marker not found'; end if;
    def:=replace(def,old_text,new_text);

    execute def;
  end if;
end $migration$;

update fauxlore._settings
set value_json=to_jsonb((value_json#>>'{}')::bigint+1)
where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-17','2026.12.17.3','Лимит торгового маршрута с модификаторами',
  'При выборе торгового маршрута интерфейс теперь учитывает рассчитанный государству лимит провинций: профицит ресурсов, в том числе Соли, и другие постоянные модификаторы. Раньше выбор маршрута всегда упирался в 10 провинций, даже если государство могло протянуть больше. Например, при профиците Соли лимит растёт и для сухопутных, и для морских маршрутов. Если маршрут проходит по морю, используется морской лимит; серверная проверка остаётся прежней и не позволяет превысить лимит.',
  'fix'
where not exists(select 1 from fauxlore.changelog_entries where title='Лимит торгового маршрута с модификаторами');

notify pgrst,'reload schema';

commit;
