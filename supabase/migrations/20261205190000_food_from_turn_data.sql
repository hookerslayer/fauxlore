begin;
do $patch$
declare fn text; start_pos integer; end_pos integer; new_block text;
begin
  fn:=pg_get_functiondef('fauxlore.report_food_security_after_turn()'::regprocedure);
  start_pos:=position('    with cfg as (' in fn);
  end_pos:=start_pos+position('    select coalesce(sum(required),0)' in substring(fn from start_pos))-1;
  if start_pos=0 or end_pos<=start_pos then raise exception 'food balance block not found'; end if;
  new_block:=$block$    with cfg as (
      select config from fauxlore.economy_parameters where singleton=true
    ),
    foods as (
      select r->>'name' name,(r->>'consumption')::numeric consumption
      from cfg cross join lateral jsonb_array_elements(cfg.config->'resources') r
      where r->>'name' in ('Зерно','Морепродукты','Животноводство','Фрукты')
        and coalesce((r->>'consumption')::numeric,0)>0
    ),
    food_balances as (
      select sr.state_id,f.name,
        coalesce(r.production,0)-coalesce(r.consumption,0)
          +coalesce(r.contract_import,0)-coalesce(r.contract_export,0)
          +coalesce(r.zone_import,0)-coalesce(r.zone_export,0) balance,
        coalesce(r.consumption,0) required
      from (select state_row.state_id) sr cross join foods f
      left join fauxlore.trade_state_resource_turns r
        on r.year=new.year and r.turn=new.turn and r.state_id=sr.state_id and r.resource_name=f.name
    )
$block$;
  fn:=overlay(fn placing new_block from start_pos for end_pos-start_pos);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
