-- Количество и лимит городов по государствам в снимке карты.
do $migration$
declare fn text; marker text;
begin
  fn:=pg_get_functiondef('fauxlore.map_payload()'::regprocedure);
  if position('state_cities' in fn)>0 then raise notice 'already present'; return; end if;
  marker:=$m$))) - 'economy_config';$m$;
  if position(marker in fn)=0 then raise exception 'map_payload tail changed'; end if;
  fn:=replace(fn,marker,$m$))) || jsonb_build_object('state_cities',coalesce((
    select jsonb_object_agg(s.state_id::text,jsonb_build_object('count',s.city_count,'limit',s.city_limit))
    from (
      select ov.category_id state_id,
        count(*) filter (where p.province_class in ('Город','Столица'))::integer city_count,
        greatest(1,floor(count(*)/5))::integer city_limit
      from fauxlore.provinces p
      join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
      where p.kind='land' and ov.category_id=any(allowed_states)
      group by ov.category_id
    ) s
  ),'{}'::jsonb)) - 'economy_config';$m$);
  execute fn;
end $migration$;
notify pgrst,'reload schema';
