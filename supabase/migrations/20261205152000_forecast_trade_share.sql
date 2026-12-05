begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.state_resource_forecast(integer)'::regprocedure);
  fn:=replace(fn,$old$    greatest(0,production-consumption-contract_out)::numeric available$old$,
    $new$    (greatest(0,production-consumption-contract_out)*coalesce((select keep_percent from fauxlore.state_resource_trade_policies where state_id=target_state and resource_name=amounts.resource_name),100)/100)::numeric available$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
