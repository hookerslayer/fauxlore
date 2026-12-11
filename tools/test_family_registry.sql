-- Family registry: relatives of the current ruler are collected by kinship
-- across states; other characters of the state are returned separately and
-- explicitly marked as not related to the ruler.
begin;

do $check$
declare
  st record;
  payload jsonb;
  ids bigint[];
  ruler_id bigint;
  missing integer;
  wrong integer;
begin
  for st in select state_id from fauxlore.state_profiles order by state_id loop
    payload := fauxlore.state_characters_payload(st.state_id);
    if jsonb_typeof(payload) is distinct from 'array' then
      raise exception 'State % payload is not an array', st.state_id;
    end if;

    select coalesce(array_agg((e->>'id')::bigint), '{}') into ids
    from jsonb_array_elements(payload) e;

    if cardinality(ids) <> (select count(distinct value) from unnest(ids) value) then
      raise exception 'State % payload contains duplicate characters', st.state_id;
    end if;

    select count(*) into wrong
    from jsonb_array_elements(payload) e
    where (e->>'related_to_ruler')::boolean
      and (e->>'relationship') = 'Не родственник правителя';
    if wrong > 0 then raise exception 'State % has related characters marked as unrelated', st.state_id; end if;

    select count(*) into wrong
    from jsonb_array_elements(payload) e
    where not (e->>'related_to_ruler')::boolean
      and (e->>'relationship') <> 'Не родственник правителя';
    if wrong > 0 then raise exception 'State % has unrelated characters without the marker', st.state_id; end if;

    select count(*) into missing
    from fauxlore.state_characters ch
    where ch.state_id = st.state_id and ch.id <> all(ids);
    if missing > 0 then raise exception 'State % misses % of its own characters', st.state_id, missing; end if;

    select ch.id into ruler_id
    from fauxlore.state_characters ch
    where ch.state_id = st.state_id
      and (ch.is_current_ruler or not exists(
        select 1 from fauxlore.state_characters active
        where active.state_id = st.state_id and active.is_current_ruler))
    order by ch.is_current_ruler desc, ch.id desc
    limit 1;

    if ruler_id is not null then
      select count(*) into wrong
      from jsonb_array_elements(payload) e
      where (e->>'id')::bigint = ruler_id
        and (not (e->>'related_to_ruler')::boolean or (e->>'relationship') <> 'Правитель');
      if wrong > 0 then raise exception 'State % does not mark its ruler correctly', st.state_id; end if;

      select count(*) into missing
      from fauxlore.state_characters ch
      where ch.state_id <> st.state_id
        and ruler_id in (ch.father_id, ch.mother_id)
        and ch.id <> all(ids);
      if missing > 0 then raise exception 'State % misses % children of the ruler from other states', st.state_id, missing; end if;
    end if;
  end loop;

  raise notice 'Family registry checks passed';
end $check$;

rollback;
