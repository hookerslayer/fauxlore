-- 2026.12.11: расчёт трейтов — шанс смерти, близкое родство, наследование,
-- личностные трейты каждые 10 лет.

create or replace function fauxlore.character_death_chance(target_character_id bigint, target_age integer, race_name text)
 returns numeric
 language sql stable security definer set search_path to ''
as $function$
  select least(0.95, greatest(0,
    (case
      when race_name in ('Люди','Полуэльфы','Зверолюди') then
        case when target_age<60 then 0 when target_age<=70 then .05 when target_age<=80 then .15
             when target_age<=90 then .25 when target_age<=100 then .50 else .70 end
      when race_name='Дварфы' then
        case when target_age<80 then 0 when target_age<=90 then .05 when target_age<=100 then .15
             when target_age<=110 then .25 when target_age<=120 then .50 else .70 end
      when race_name='Эльфы' then
        case when target_age<100 then 0 when target_age<=120 then .05 when target_age<=140 then .15
             when target_age<=160 then .25 when target_age<=180 then .50 else .70 end
      else 0 end)
    + case when target_age>=16 then coalesce((
        select sum((e->>'value')::numeric)
        from fauxlore.character_traits ct
        join fauxlore.trait_definitions td on td.key=ct.trait_key
        cross join lateral jsonb_array_elements(td.effects) e
        where ct.character_id=target_character_id and (e->>'key')='death_chance'
      ),0) else 0 end
  ))
$function$;

create or replace function fauxlore.close_kin_penalty(first_id bigint, second_id bigint)
 returns numeric
 language sql stable security definer set search_path to ''
as $function$
  with recursive anc(side,id,depth) as (
    select side,id,1 from (
      select 'a' side,x.id from fauxlore.state_characters c
        cross join lateral (select c.father_id as id union all select c.mother_id) x
        where c.id=first_id and x.id is not null
      union all
      select 'b',x.id from fauxlore.state_characters c
        cross join lateral (select c.father_id as id union all select c.mother_id) x
        where c.id=second_id and x.id is not null
    ) s
    union
    select a.side,x.id,a.depth+1
    from anc a
    cross join lateral (
      select c.father_id as id from fauxlore.state_characters c where c.id=a.id and c.father_id is not null
      union all
      select c.mother_id from fauxlore.state_characters c where c.id=a.id and c.mother_id is not null
    ) x
    where a.depth<4
  ), shared as (
    select min(a.depth) depth,count(*) cnt
    from anc a join anc b on b.id=a.id and b.side='b'
    where a.side='a'
  )
  select case when coalesce((select cnt from shared),0)=0 then 0
    else case when (select depth from shared)<=1 then 0.20
              when (select depth from shared)<=3 then 0.10
              else 0.05 end
         + case when (select cnt from shared)>=2 then 0.05 else 0 end
  end
$function$;

create or replace function fauxlore.roll_genetic_traits(father_id bigint, mother_id bigint, child_gender text)
 returns text[]
 language plpgsql security definer set search_path to ''
as $function$
declare result_danger text[]:='{}'; result_other text[]:='{}'; r record;
  chance numeric; has_f boolean; has_m boolean; kin numeric;
  f_traits text[]:='{}'; m_traits text[]:='{}';
  parent_hemophilia boolean:=false;
begin
  select coalesce(array_agg(trait_key),'{}') into f_traits from fauxlore.character_traits where character_id=father_id;
  select coalesce(array_agg(trait_key),'{}') into m_traits from fauxlore.character_traits where character_id=mother_id;
  kin:=fauxlore.close_kin_penalty(father_id,mother_id);
  parent_hemophilia:=exists(select 1 from fauxlore.character_traits
    where character_id in (father_id,mother_id) and trait_key in ('hemophilia','hemophilia_carrier'));

  for r in select * from fauxlore.trait_definitions
    where category='genetic' and active and key not in ('hemophilia','hemophilia_carrier')
    order by is_dangerous desc,sort_order
  loop
    has_f:=r.key=any(f_traits); has_m:=r.key=any(m_traits);
    chance:=r.generation_chance;
    if has_f and has_m then chance:=greatest(chance,r.inherit_chance_both);
    elsif has_f or has_m then chance:=greatest(chance,r.inherit_chance_one); end if;
    if r.is_harmful then chance:=least(0.5,chance+kin); end if;
    if random()<chance then
      if r.is_dangerous then
        if cardinality(result_danger)=0 then result_danger:=result_danger||r.key; end if;
      elsif cardinality(result_danger)+cardinality(result_other)<2 then
        result_other:=result_other||r.key;
      end if;
    end if;
  end loop;

  if not parent_hemophilia then
    if child_gender='Мужской' and random()<0.005 then result_danger:=array_append(result_danger,'hemophilia');
    elsif child_gender='Женский' and random()<0.002 then result_other:=array_append(result_other,'hemophilia_carrier');
    end if;
  else
    if father_id is not null and 'hemophilia'=any(f_traits) and child_gender='Женский' then
      result_other:=array_append(result_other,'hemophilia_carrier');
    end if;
    if mother_id is not null and 'hemophilia_carrier'=any(m_traits) then
      if child_gender='Мужской' then
        if cardinality(result_danger)=0 and random()<0.5 then result_danger:=array_append(result_danger,'hemophilia'); end if;
      elsif random()<0.5 then
        if cardinality(result_danger)+cardinality(result_other)<2 then result_other:=array_append(result_other,'hemophilia_carrier'); end if;
      end if;
    end if;
  end if;

  return (select coalesce(array_agg(distinct k),'{}') from unnest(result_danger||result_other) k);
end $function$;

create or replace function fauxlore.roll_personality_trait(target_character_id bigint, age_value integer)
 returns void
 language plpgsql security definer set search_path to ''
as $function$
declare chosen text;
begin
  if age_value=0 or age_value%10<>0 then return; end if;
  if (select count(*) from fauxlore.character_traits ct join fauxlore.trait_definitions td on td.key=ct.trait_key
      where ct.character_id=target_character_id and td.category='personality')>=4 then return; end if;
  if random()>=0.35 then return; end if;
  select td.key into chosen
  from fauxlore.trait_definitions td
  where td.category='personality' and td.active
    and not exists(select 1 from fauxlore.character_traits ct where ct.character_id=target_character_id and ct.trait_key=td.key)
    and not exists(select 1 from fauxlore.character_traits ct where ct.character_id=target_character_id and ct.trait_key=any(td.incompatible))
    and not exists(select 1 from fauxlore.character_traits ct join fauxlore.trait_definitions cur on cur.key=ct.trait_key
      where ct.character_id=target_character_id and td.key=any(cur.incompatible))
  order by random() limit 1;
  if chosen is not null then
    insert into fauxlore.character_traits(character_id,trait_key,source,acquired_turn)
      values(target_character_id,chosen,'life',(select turn from fauxlore.game_calendar where singleton))
      on conflict do nothing;
  end if;
end $function$;

create or replace function fauxlore.generate_character_traits(target_character_id bigint, current_age integer)
 returns void
 language plpgsql security definer set search_path to ''
as $function$
declare person record; traits text[]; m integer;
begin
  select id,father_id,mother_id,gender from fauxlore.state_characters where id=target_character_id into person;
  if not found then return; end if;
  if exists(select 1 from fauxlore.character_traits where character_id=target_character_id) then return; end if;
  traits:=fauxlore.roll_genetic_traits(person.father_id,person.mother_id,person.gender);
  if cardinality(traits)>0 then
    insert into fauxlore.character_traits(character_id,trait_key,source)
      select target_character_id,k,'migration' from unnest(traits) k on conflict do nothing;
  end if;
  for m in select generate_series(10,current_age,10) loop
    perform fauxlore.roll_personality_trait(target_character_id,m);
  end loop;
end $function$;

notify pgrst,'reload schema';
