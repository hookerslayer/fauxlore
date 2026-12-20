-- Projection snapshot builder вызывает новые SQL-функции после RESET ROLE
-- от сессионной роли fauxlore_rpc.
grant execute on function fauxlore.state_finance_forecast(integer) to fauxlore_rpc;
grant execute on function fauxlore.state_politics_projection(integer) to fauxlore_rpc;
