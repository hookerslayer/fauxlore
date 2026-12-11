-- Character name pools: every race and gender has a wide pool, names are not
-- empty and male/female lists do not overlap within a race.
begin;
\i /tmp/character_name_pools.sql

do $check$
declare
  race_row record;
  names_count integer;
  surnames_count integer;
  overlap integer;
  empty_count integer;
begin
  for race_row in select id,name from fauxlore.map_categories where layer='races' and id in (1,2,3,4,6) order by id loop
    select count(distinct generated->>'name') into names_count
    from (select fauxlore.generate_character_name(race_row.id,'Женский') generated from generate_series(1,400)) d;
    select count(distinct generated->>'surname') into surnames_count
    from (select fauxlore.generate_character_name(race_row.id,'Женский') generated from generate_series(1,400)) d;
    if names_count<25 then raise exception 'Too few female names for %: %',race_row.name,names_count; end if;
    if surnames_count<18 then raise exception 'Too few surnames for %: %',race_row.name,surnames_count; end if;

    select count(distinct generated->>'name') into names_count
    from (select fauxlore.generate_character_name(race_row.id,'Мужской') generated from generate_series(1,400)) d;
    if names_count<25 then raise exception 'Too few male names for %: %',race_row.name,names_count; end if;

    select count(*) into empty_count
    from (select fauxlore.generate_character_name(race_row.id,'Женский') generated from generate_series(1,100)) d
    where coalesce(generated->>'name','')='' or coalesce(generated->>'surname','')='';
    if empty_count>0 then raise exception 'Empty names generated for %',race_row.name; end if;

    select count(*) into overlap
    from (select distinct fauxlore.generate_character_name(race_row.id,'Женский')->>'name' name from generate_series(1,400)) f
    join (select distinct fauxlore.generate_character_name(race_row.id,'Мужской')->>'name' name from generate_series(1,400)) m using(name);
    if overlap>0 then raise exception 'Female and male names overlap for %: %',race_row.name,overlap; end if;
  end loop;

  raise notice 'Character name pool checks passed';
end $check$;

rollback;
