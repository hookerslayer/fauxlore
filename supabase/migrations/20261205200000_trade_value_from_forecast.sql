begin;
do $patch$
declare fn text; start_pos integer; end_pos integer; new_block text;
begin
  fn:=pg_get_functiondef('fauxlore.finish_trade_value_turn()'::regprocedure);
  start_pos:=position('with cfg as (' in fn);
  end_pos:=start_pos+position('contracts as (' in substring(fn from start_pos))-1;
  if start_pos=0 or end_pos<=start_pos then raise exception 'trade value CTE block not found'; end if;
  new_block:=$block$    with cfg as (
      select config from fauxlore.economy_parameters where singleton=true
    ),
    produced as (
      select s.id state_id,f.resource_name,f.production amount
      from fauxlore.map_categories s
      cross join lateral fauxlore.state_resource_forecast(s.id) f
      where s.layer='states'
    ),
    consumed as (
      select s.id state_id,f.resource_name,f.consumption amount
      from fauxlore.map_categories s
      cross join lateral fauxlore.state_resource_forecast(s.id) f
      where s.layer='states'
    ),
$block$;
  fn:=overlay(fn placing new_block from start_pos for end_pos-start_pos);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
