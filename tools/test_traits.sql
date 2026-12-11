-- Traits: catalog, death chance, inheritance limits and payload.
begin;

do $check$
declare n integer; danger integer; traits text[]; i integer;
begin
  select count(*) into n from fauxlore.trait_definitions;
  if n<26 then raise exception 'Trait catalog is too small: %',n; end if;

  select count(*) into n from fauxlore.trait_definitions where category='genetic';
  if n<12 then raise exception 'Too few genetic traits: %',n; end if;

  insert into fauxlore.character_traits(character_id,trait_key,source) values(64,'sickly','admin') on conflict do nothing;
  if fauxlore.character_death_chance(64,30,'Эльфы')<0.02 then raise exception 'Sickly does not raise death chance'; end if;

  insert into fauxlore.character_traits(character_id,trait_key,source) values(64,'strong','admin') on conflict do nothing;
  traits:=fauxlore.roll_genetic_traits(64,null,'Мужской');
  if traits is null then raise exception 'Inheritance returned null'; end if;

  for i in 1..400 loop
    traits:=fauxlore.roll_genetic_traits(null,null,case when random()<.5 then 'Мужской' else 'Женский' end);
    n:=cardinality(traits);
    select count(*) into danger from unnest(traits) k join fauxlore.trait_definitions td on td.key=k where td.is_dangerous;
    if n>2 then raise exception 'More than two genetic traits: %',n; end if;
    if danger>1 then raise exception 'More than one dangerous trait: %',danger; end if;
  end loop;

  if not exists(select 1 from jsonb_array_elements(fauxlore.state_characters_payload(13)) p where p->>'id'='64' and jsonb_array_length(p->'traits')>0) then
    raise exception 'Character payload has no traits'; end if;

  raise notice 'Trait catalog checks passed';
end $check$;

rollback;
