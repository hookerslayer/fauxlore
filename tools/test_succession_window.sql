-- A ruler death during the turn advance must not resolve the election in the same
-- advance: with the fauxlore.turn_advance marker the event waits one turn.
begin;
\i /tmp/succession_window.sql

do $test$
declare
  rid bigint; st integer; ev record; current_turn integer;
begin
  select ch.id, ch.state_id into rid, st
  from fauxlore.state_characters ch
  join fauxlore.state_profiles sp on sp.state_id=ch.state_id
  where ch.is_current_ruler and ch.alive
    and sp.principles->>'authority' in ('Вече','Клир','Магистрат')
    and not exists(select 1 from fauxlore.state_succession_events e where e.state_id=ch.state_id and e.resolved_at is null)
  order by ch.state_id
  limit 1;
  if rid is null then raise exception 'No state suitable for the succession window test'; end if;
  select turn into current_turn from fauxlore.game_calendar where singleton;

  perform set_config('fauxlore.turn_advance','',true);
  update fauxlore.state_characters set alive=false where id=rid;
  select * into ev from fauxlore.state_succession_events where state_id=st order by id desc limit 1;
  if ev.resolves_turn<>current_turn+1 then
    raise exception 'Without the marker the event must resolve next turn: got % instead of %', ev.resolves_turn, current_turn+1;
  end if;

  perform set_config('fauxlore.turn_advance','1',true);
  update fauxlore.state_characters set alive=true,is_current_ruler=true where id=rid;
  delete from fauxlore.state_succession_events where state_id=st and resolved_at is null;
  update fauxlore.state_characters set alive=false where id=rid;
  select * into ev from fauxlore.state_succession_events where state_id=st order by id desc limit 1;
  if ev.resolves_turn<>current_turn+2 then
    raise exception 'During the advance the event must wait one turn: got % instead of %', ev.resolves_turn, current_turn+2;
  end if;
  if ev.resolves_turn<=current_turn+1 then
    raise exception 'The event would resolve in the same advance';
  end if;

  raise notice 'Succession window checks passed';
end $test$;

rollback;
