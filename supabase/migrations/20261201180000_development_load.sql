-- Этап 2.2e: взвешенная нагрузка на лимит развития по классам провинций.
-- Общая сумма развития остаётся для отображения, перегрузка и коррупция
-- считаются по взвешенной нагрузке: поселение 0.5, городок 0.75, город 1.
do $migration$
declare
  fn text;
begin
  fn:=pg_get_functiondef('fauxlore.state_indicators_base_cached_loyalties(integer,jsonb)'::regprocedure);
  if position('development_load' in fn)>0 then
    raise notice 'development_load already present';
    return;
  end if;
  fn:=replace(fn, $m$), relevant as ($m$, $m$), development_load as (
  select coalesce(sum(greatest(0,coalesce(p.development,0))*coalesce(r.dev_limit_weight,1)),0) as load
  from owned p
  left join fauxlore.province_type_rules r on r.province_type=p.province_class
), relevant as ($m$);
  fn:=replace(fn, $m$from aggregates a cross join estate_block eb join$m$,
    $m$from aggregates a cross join development_load dl cross join estate_block eb join$m$);
  fn:=replace(fn, $m$'overload',greatest(0,coalesce(a.development,0)-$m$,
    $m$'development_load',dl.load,'overload',greatest(0,dl.load-$m$);
  fn:=replace(fn, $m$then greatest(0,coalesce(a.development,0)-$m$, $m$then greatest(0,dl.load-$m$);
  execute fn;
end $migration$;
notify pgrst,'reload schema';
