-- 2026.12.11: интеграция трейтов в расчёты, рождение, ход и API.

CREATE OR REPLACE FUNCTION fauxlore.state_permanent_modifiers_base(target_state integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
with state_row as (
  select sp.principles,sp.state_id from fauxlore.state_profiles sp where sp.state_id=target_state
), present_groups as (
  select distinct v.layer source_kind,c.name source_key
  from fauxlore.province_values owner_value
  join fauxlore.provinces p on p.id=owner_value.province_id and p.kind='land'
  join fauxlore.province_values v on v.province_id=p.id and v.layer in ('races','religions')
  join fauxlore.map_categories c on c.layer=v.layer and c.id=v.category_id
  where owner_value.layer='states' and owner_value.category_id=target_state
), active as (
  select d.* from fauxlore.permanent_modifier_definitions d cross join state_row s
  where (d.source_kind in ('authority','structure','economy','military') and
    case d.source_kind when 'authority' then s.principles->>'authority' when 'structure' then s.principles->>'structure'
      when 'economy' then s.principles->>'economy' when 'military' then s.principles->>'military' end=d.source_key)
    or (d.source_kind='race' and exists(
      select 1 from fauxlore.state_profiles sp3
      join fauxlore.map_categories c3 on c3.layer='races' and c3.id=sp3.official_race_id
      where sp3.state_id=s.state_id and c3.name=d.source_key))
    or (d.source_kind='religion' and exists(
      select 1 from fauxlore.state_profiles sp2
      join fauxlore.map_categories c2 on c2.layer='religions' and c2.id=sp2.official_religion_id
      where sp2.state_id=s.state_id and c2.name=d.source_key))
), modifiers as (
  select d.source_kind,d.source_key,d.value,d.modifier_key,d.effect,d.unit,d.scope,d.condition_text,
    case d.source_kind when 'authority' then 1 when 'structure' then 2 when 'economy' then 3 when 'military' then 4 when 'race' then 5 else 6 end sort_order,
    null::integer target_province_id,null::integer target_trade_zone_id,null::integer expires_year,null::integer expires_turn
  from active d
  union all
  select 'admin',a.source,a.value,a.modifier_key,a.effect,a.unit,
    case a.target_scope when 'state' then 'Государство' when 'province' then 'Провинция' when 'capital' then 'Область:Столица' when 'cities' then 'Область:Города' when 'regions' then 'Область:Регионы' when 'race' then 'Область:Раса:'||a.target_group_id when 'religion' then 'Область:Религия:'||a.target_group_id when 'marker' then 'Область:Порт:'||a.target_marker_id end,'',7,a.province_id,null::integer,a.expires_year,a.expires_turn
  from fauxlore.admin_modifier_assignments a cross join fauxlore.game_calendar g
  where a.state_id=target_state
    and (a.province_id is null or exists(select 1 from fauxlore.province_values owner where owner.province_id=a.province_id and owner.layer='states' and owner.category_id=target_state))
    and (a.expires_year is null or (g.year*10000+g.turn)<(a.expires_year*10000+a.expires_turn))
  union all
  select 'admin_global',gm.source,gm.value,gm.modifier_key,gm.effect,gm.unit,gm.scope,gm.condition_text,8,
    null::integer,gm.trade_zone_id,gm.expires_year,gm.expires_turn
  from fauxlore.admin_global_modifiers gm cross join fauxlore.game_calendar g
  where (gm.target_kind='state_group' and target_state=any(gm.state_ids)
      or gm.target_kind='trade_zone' and exists(
        select 1 from fauxlore.province_values owner
        join fauxlore.province_values zone on zone.province_id=owner.province_id and zone.layer='trade' and zone.category_id=gm.trade_zone_id
        where owner.layer='states' and owner.category_id=target_state))
    and (gm.expires_year is null or (g.year*10000+g.turn)<(gm.expires_year*10000+gm.expires_turn))
  union all
  select 'trait',td.name,(e->>'value')::numeric,e->>'key',coalesce(e->>'label',e->>'key'),coalesce(e->>'unit',''),'Государство','',9,
    null::integer,null::integer,null::integer,null::integer
  from fauxlore.state_characters ch
  join fauxlore.character_traits ct on ct.character_id=ch.id
  join fauxlore.trait_definitions td on td.key=ct.trait_key and td.active
  cross join lateral jsonb_array_elements(td.effects) e
  where ch.state_id=target_state and ch.is_current_ruler and ch.alive
    and (e->>'key') not in ('death_chance','birth_chance')
)
select coalesce(jsonb_agg(jsonb_build_object(
  'source_kind',source_kind,'source',source_key,'key',modifier_key,'effect',effect,'value',value,
  'unit',unit,'scope',scope,'condition',condition_text,'status','Активен',
  'duration',case when expires_year is null then 'Постоянный' else 'До хода '||expires_turn||' ('||expires_year||')' end,
  'target_province_id',target_province_id,'target_trade_zone_id',target_trade_zone_id)
  order by sort_order,source_key,modifier_key), '[]'::jsonb) || coalesce((
    select jsonb_agg(jsonb_build_object('source_kind','admin','source',e.title,'key',f.modifier_key,
      'effect',f.effect,'value',f.value,'unit',f.unit,
      'scope',case f.scope when 'province' then 'Провинция' else 'Государство' end,
      'condition','','status','Активен',
      'duration',case when e.remaining_turns is null then 'Постоянный' else e.remaining_turns||' ход.' end,
      'target_province_id',case when f.scope='province' then e.province_id else null end,
      'target_trade_zone_id',null,'local_event_id',e.id) order by e.id,f.id)
    from fauxlore.local_events e join fauxlore.local_event_effects f on f.event_id=e.id
    join fauxlore.provinces ep on ep.id=e.province_id
    left join fauxlore.province_values v on v.layer='states' and v.province_id=e.province_id
    join fauxlore.map_categories target on target.layer='states' and target.id=target_state
    where e.ended_at is null and (v.category_id=target_state or
      (f.scope='province' and lower(ep.occupation)=lower(target.name)))), '[]'::jsonb) || coalesce((select jsonb_agg(jsonb_build_object('source_kind','admin_history','source',e.source,'key','instant_'||e.effect_key,'effect',case e.effect_key when 'population' then 'Разовое изменение населения' else 'Разовое изменение развития' end,'value',e.value,'unit',case e.effect_key when 'population' then 'чел.' else 'ур.' end,'scope',p.name,'condition','','status','Применён','duration','Разовое','target_province_id',e.province_id,'target_trade_zone_id',null) order by e.created_at desc,e.id desc) from fauxlore.instant_modifier_events e join fauxlore.provinces p on p.id=e.province_id where e.state_id=target_state),'[]'::jsonb) || coalesce((select jsonb_agg(jsonb_build_object('source_kind','admin_history','source',e.source,'key','instant_resource_'||e.resource,'effect',case e.resource when 'treasury' then 'Разовое изменение Казны · '||e.estate else 'Разовое изменение Престижа' end,'value',e.value,'unit',case e.resource when 'treasury' then 'G' else 'ОП' end,'scope','Государство','condition','','status','Применён','duration','Разовое','target_province_id',null,'target_trade_zone_id',null) order by e.created_at desc,e.id desc) from fauxlore.instant_resource_modifier_events e where e.state_id=target_state),'[]'::jsonb) from modifiers
$function$;

CREATE OR REPLACE FUNCTION fauxlore.process_annual_births()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare couple record; child_count integer; child_race integer; children_value jsonb; mother_death_chance numeric; mother_died boolean;
  child_index integer; is_lawful boolean; father_race text; mother_race text; authority_name text; birth_roll numeric; child_gender text;
begin
  if new.year=old.year then return new; end if;
  for couple in
    select mother.state_id,sp.principles,sp.official_race_id,sp.official_religion_id,
      father.id father_id,father.name father_name,father.surname father_surname,father.age father_age,father.race_id father_race_id,father.religion_id father_religion_id,
      mother.id mother_id,mother.name mother_name,mother.surname mother_surname,mother.age mother_age,mother.race_id mother_race_id,mother.religion_id mother_religion_id,
      case when m.character_a_id=mother.id then m.lawful_for_a else m.lawful_for_b end lawful_for_mother,
      coalesce(fr.name,'') father_race,coalesce(mr.name,'') mother_race
    from fauxlore.state_marriages m
    join fauxlore.state_characters a on a.id=m.character_a_id and a.alive
    join fauxlore.state_characters b on b.id=m.character_b_id and b.alive
    join fauxlore.state_characters father on father.id=case when a.gender='Мужской' then a.id else b.id end
    join fauxlore.state_characters mother on mother.id=case when a.gender='Женский' then a.id else b.id end
    join fauxlore.state_profiles sp on sp.state_id=mother.state_id
    left join fauxlore.map_categories fr on fr.layer='races' and fr.id=father.race_id
    left join fauxlore.map_categories mr on mr.layer='races' and mr.id=mother.race_id
    where m.ended_at_turn is null and a.gender<>b.gender and father.gender='Мужской' and father.age<60
      and mother.gender='Женский' and mother.age<45
      and not exists(select 1 from fauxlore.character_traits ct where ct.character_id in (father.id,mother.id) and ct.trait_key='infertile')
  loop
    father_race:=couple.father_race; mother_race:=couple.mother_race;
    if father_race=mother_race and father_race in ('Люди','Эльфы','Дварфы','Зверолюди') then
      child_race:=case when father_race='Люди' then (select id from fauxlore.map_categories where layer='races' and name='Люди' limit 1)
        when father_race='Эльфы' then (select id from fauxlore.map_categories where layer='races' and name='Эльфы' limit 1)
        else couple.father_race_id end;
    elsif father_race in ('Люди','Эльфы','Полуэльфы') and mother_race in ('Люди','Эльфы','Полуэльфы') then
      child_race:=case when father_race='Люди' and mother_race='Люди' then (select id from fauxlore.map_categories where layer='races' and name='Люди' limit 1)
        when father_race='Эльфы' and mother_race='Эльфы' then (select id from fauxlore.map_categories where layer='races' and name='Эльфы' limit 1)
        else (select id from fauxlore.map_categories where layer='races' and name='Полуэльфы' limit 1) end;
    else continue; end if;
    if child_race is null or random()>=.25 then continue; end if;
    birth_roll:=random(); child_count:=case when birth_roll<.94 then 1 when birth_roll<.99 then 2 else 3 end;
    authority_name:=coalesce(couple.principles->>'authority',''); is_lawful:=authority_name='Династия' and couple.lawful_for_mother;
    children_value:='[]'::jsonb;
    for child_index in 1..child_count loop
      child_gender:=case when random()<.5 then 'Мужской' else 'Женский' end;
      children_value:=children_value||jsonb_build_array(jsonb_build_object(
        'gender',child_gender,'race_id',child_race,
        'religion_id',case when random()<.5 then couple.father_religion_id else couple.mother_religion_id end,
        'legitimacy',case when authority_name='Династия' then case when is_lawful then 'Законный' else 'Незаконный' end else 'Неприменимо' end,
        'traits',to_jsonb(fauxlore.roll_genetic_traits(couple.father_id,couple.mother_id,child_gender))));
    end loop;
    mother_death_chance:=case when couple.mother_age<35 then .01 when couple.mother_age<40 then .03 else .07 end
      +case when child_count=2 then .02 when child_count=3 then .04 else 0 end;
    mother_death_chance:=least(.10,mother_death_chance); mother_died:=random()<mother_death_chance;
    insert into fauxlore.state_birth_events(state_id,year,turn,father_id,mother_id,children)
      values(couple.state_id,new.year,new.turn,couple.father_id,couple.mother_id,children_value);
    if mother_died then update fauxlore.state_characters set alive=false,died_at_turn=new.turn,is_current_ruler=false where id=couple.mother_id; end if;
    insert into fauxlore.notifications(account_id,kind,title,message)
      select recipients.account_id,'birth','Рождение в семье государства',
        'У '||couple.mother_name||' '||coalesce(couple.mother_surname,'')||' и '||couple.father_name||' '||coalesce(couple.father_surname,'')||' родилось детей: '||child_count||'. Откройте вкладку «Власть и династия», чтобы указать имена.'||case when mother_died then ' Мать детей умерла при родах.' else '' end
      from (select distinct ast.account_id from fauxlore.account_states ast where ast.layer='states' and ast.state_id=couple.state_id
        union select ac.id from fauxlore.accounts ac where ac.role='admin' and not exists(select 1 from fauxlore.account_states ast where ast.layer='states' and ast.state_id=couple.state_id)) recipients;
  end loop;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION fauxlore.character_lifecycle_api(path text, method text, body jsonb, request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a fauxlore.accounts; state_value integer; birth_value bigint; child_id bigint; candidate_value bigint; state_row fauxlore.state_profiles;
  ruler fauxlore.state_characters; event_row fauxlore.state_birth_events; calendar_row fauxlore.game_calendar;
  result jsonb; fingerprint text; previous fauxlore.operations; names_value jsonb; child jsonb; candidate fauxlore.state_marriage_candidates; spouse_row fauxlore.state_characters;
  gender_value text; race_values integer[]; candidate_names text[]; candidate_surnames text[]; candidate_religion integer;
  candidate_race integer; candidate_age integer; support_value text[]; i integer; ruler_race_name text; authority_name text;
begin
  a:=fauxlore.current_account();
  if path !~ '^my/states/[0-9]+/(birth-events|birth-events/[0-9]+/name|marriage-candidates|marriages/local)$' then
    raise sqlstate '22023' using message='Некорректный запрос'; end if;
  state_value:=split_part(path,'/',3)::integer;
  if not exists(select 1 from fauxlore.account_states ast where ast.account_id=a.id and ast.layer='states' and ast.state_id=state_value) then
    raise sqlstate '42501' using message='Нет доступа к этому государству'; end if;
  select * into state_row from fauxlore.state_profiles where state_id=state_value;
  if not found then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
  if path ~ '/birth-events/[0-9]+/name$' and method='POST' then
    birth_value:=split_part(path,'/',5)::bigint;
    if body-'names'<>'{}'::jsonb or jsonb_typeof(body->'names') is distinct from 'array' then raise sqlstate '22023' using message='Передайте список имён'; end if;
    if request_id is null then raise sqlstate '22023' using message='Нужен идентификатор команды'; end if;
    fingerprint:=md5(jsonb_build_array(method,path,body)::text);
    perform pg_advisory_xact_lock(hashtextextended(a.id::text||':'||request_id::text,0));
    select * into previous from fauxlore.operations o where o.account_id=a.id and o.request_id=character_lifecycle_api.request_id;
    if found then if previous.fingerprint<>fingerprint then raise sqlstate '22023' using message='Идентификатор команды уже использован'; end if; return previous.result; end if;
    select * into event_row from fauxlore.state_birth_events where id=birth_value and state_id=state_value for update;
    if not found or event_row.named_at is not null then raise sqlstate 'P0002' using message='Событие рождения уже обработано или не найдено'; end if;
    names_value:=body->'names';
    if jsonb_array_length(names_value)<>jsonb_array_length(event_row.children) or exists(select 1 from jsonb_array_elements_text(names_value) x where length(btrim(x)) not between 1 and 120) then
      raise sqlstate '22023' using message='Укажите имя длиной от 1 до 120 символов для каждого ребёнка'; end if;
    for i in 0..jsonb_array_length(event_row.children)-1 loop
      child:=event_row.children->i;
      insert into fauxlore.state_characters(state_id,name,surname,gender,age,race_id,religion_id,legitimacy,father_id,mother_id)
      values(state_value,btrim(names_value->>i),coalesce((select surname from fauxlore.state_characters where id=event_row.father_id),''),
        child->>'gender',0,(child->>'race_id')::integer,(child->>'religion_id')::integer,child->>'legitimacy',event_row.father_id,event_row.mother_id)
      returning id into child_id;
      insert into fauxlore.character_traits(character_id,trait_key,source)
        select child_id,k,'birth' from jsonb_array_elements_text(coalesce(child->'traits','[]'::jsonb)) k
        on conflict do nothing;
    end loop;
    update fauxlore.state_birth_events set named_at=now() where id=birth_value;
    result:=jsonb_build_object('named',jsonb_array_length(names_value),'birth_id',birth_value);
    insert into fauxlore.operations(account_id,request_id,fingerprint,result) values(a.id,character_lifecycle_api.request_id,fingerprint,result);
    return result;
  elsif path='my/states/'||state_value||'/birth-events' and method='GET' and body='{}'::jsonb then
    select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'year',e.year,'turn',e.turn,'children',e.children) order by e.year,e.id),'[]'::jsonb)
      into result from fauxlore.state_birth_events e where e.state_id=state_value and e.named_at is null;
    return result;
  elsif path='my/states/'||state_value||'/marriage-candidates' and method='GET' and body='{}'::jsonb then
    select * into ruler from fauxlore.state_characters where state_id=state_value and is_current_ruler and alive;
    if not found then return jsonb_build_object('candidates','[]'::jsonb,'message','Сейчас в государстве нет действующего правителя.'); end if;
    if exists(select 1 from fauxlore.state_marriages where ended_at_turn is null and ruler.id in(character_a_id,character_b_id)) then
      return jsonb_build_object('candidates','[]'::jsonb,'message','У правителя уже есть супруг.'); end if;
    if state_row.prestige<fauxlore.permanent_prestige_action_cost(state_value,10) then return jsonb_build_object('candidates','[]'::jsonb,'message','Для местного брака требуется 10 ОП.'); end if;
    select * into calendar_row from fauxlore.game_calendar where singleton=true;
    perform pg_advisory_xact_lock(hashtextextended('marriage-candidates:'||state_value::text,0));
    if not exists(select 1 from fauxlore.state_marriage_candidates where state_id=state_value and created_turn=calendar_row.turn and selected_at is null) then
      gender_value:=case when ruler.gender='Мужской' then 'Женский' else 'Мужской' end;
      select name into ruler_race_name from fauxlore.map_categories where layer='races' and id=ruler.race_id;
      race_values:=array(select id from fauxlore.map_categories where layer='races'
        and id=any(fauxlore.state_allowed_group_ids(state_value,'races')) and name=any(
        case ruler_race_name when 'Люди' then array['Люди','Эльфы','Полуэльфы'] when 'Эльфы' then array['Люди','Эльфы','Полуэльфы']
          when 'Полуэльфы' then array['Люди','Эльфы','Полуэльфы'] when 'Дварфы' then array['Дварфы'] when 'Зверолюди' then array['Зверолюди'] else array[ruler_race_name] end));
      if cardinality(race_values)=0 then race_values:=fauxlore.state_allowed_group_ids(state_value,'races'); end if;
      candidate_names:=case when gender_value='Женский' then array['Алиса','Велена','Дарья','Елена','Ирина','Лада','Мира','Надежда','Рада','Ярослава'] else array['Алексей','Борис','Владимир','Глеб','Дамир','Илья','Мирослав','Ратибор','Святослав','Яромир'] end;
      candidate_surnames:=array['Белоярский','Ветров','Зорин','Каменев','Лесной','Руднев','Серебряков','Сумеречный'];
      authority_name:=coalesce(state_row.principles->>'authority','');
      support_value:=array(select e.estate from unnest(array['Знать','Духовенство','Горожане','Крестьяне']) e(estate)
        where fauxlore.estate_status_for(state_value,e.estate)='Ключевое');
      for i in 1..3 loop
        select race.category_id into candidate_race
        from fauxlore.province_values owner
        join fauxlore.provinces p on p.id=owner.province_id and p.kind='land' and p.population>0
        join fauxlore.province_values race on race.province_id=p.id and race.layer='races' and race.category_id=any(race_values)
        where owner.layer='states' and owner.category_id=state_value
        order by -ln(greatest(random(),0.000000000001))/p.population limit 1;
        if not found then raise sqlstate '22023' using message='Нет населённой провинции с подходящей расой для поиска местного супруга'; end if;
        select faith.category_id into candidate_religion
        from fauxlore.province_values owner
        join fauxlore.provinces p on p.id=owner.province_id and p.kind='land' and p.population>0
        join fauxlore.province_values faith on faith.province_id=p.id and faith.layer='religions'
          and faith.category_id=any(fauxlore.state_allowed_group_ids(state_value,'religions'))
        where owner.layer='states' and owner.category_id=state_value
        order by -ln(greatest(random(),0.000000000001))/p.population limit 1;
        if not found then candidate_religion:=state_row.official_religion_id; end if;
        candidate_age:=case when gender_value='Женский' then 18+floor(random()*27)::integer else 18+floor(random()*42)::integer end;
        insert into fauxlore.state_marriage_candidates(state_id,created_turn,name,surname,gender,age,race_id,religion_id,supported_by)
        values(state_value,calendar_row.turn,candidate_names[1+floor(random()*cardinality(candidate_names))::integer],candidate_surnames[1+floor(random()*cardinality(candidate_surnames))::integer],gender_value,candidate_age,candidate_race,candidate_religion,
          case when cardinality(support_value)>0 and random()<.34 then array[support_value[1+floor(random()*cardinality(support_value))::integer]] else '{}'::text[] end);
      end loop;
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'surname',c.surname,'gender',c.gender,'age',c.age,
      'race',(select name from fauxlore.map_categories where layer='races' and id=c.race_id),
      'religion',(select name from fauxlore.map_categories where layer='religions' and id=c.religion_id),'supported_by',c.supported_by) order by c.id),'[]'::jsonb)
      into result from fauxlore.state_marriage_candidates c where c.state_id=state_value and c.created_turn=calendar_row.turn and c.selected_at is null;
    return jsonb_build_object('candidates',result,'message','Выберите кандидата. Заключение местного брака стоит 10 ОП.');
  elsif path='my/states/'||state_value||'/marriages/local' and method='POST' then
    if body-'candidate_id'<>'{}'::jsonb or coalesce(body->>'candidate_id','') !~ '^\d+$' then raise sqlstate '22023' using message='Некорректный кандидат'; end if;
    if request_id is null then raise sqlstate '22023' using message='Нужен идентификатор команды'; end if;
    fingerprint:=md5(jsonb_build_array(method,path,body)::text);
    perform pg_advisory_xact_lock(hashtextextended(a.id::text||':'||request_id::text,0));
    select * into previous from fauxlore.operations o where o.account_id=a.id and o.request_id=character_lifecycle_api.request_id;
    if found then if previous.fingerprint<>fingerprint then raise sqlstate '22023' using message='Идентификатор команды уже использован'; end if; return previous.result; end if;
    select * into ruler from fauxlore.state_characters where state_id=state_value and is_current_ruler and alive for update;
    select * into calendar_row from fauxlore.game_calendar where singleton=true;
    select * into candidate from fauxlore.state_marriage_candidates where id=(body->>'candidate_id')::bigint and state_id=state_value and created_turn=calendar_row.turn and selected_at is null for update;
    if not found then raise sqlstate 'P0002' using message='Кандидат устарел. Обновите список.'; end if;
    if ruler.id is null then raise sqlstate 'P0002' using message='Нет действующего правителя'; end if;
    if exists(select 1 from fauxlore.state_marriages where ended_at_turn is null and ruler.id in(character_a_id,character_b_id)) then raise sqlstate '22023' using message='У правителя уже есть супруг'; end if;
    if state_row.prestige<fauxlore.permanent_prestige_action_cost(state_value,10) then raise sqlstate '22023' using message='Для местного брака требуется 10 ОП'; end if;
    authority_name:=coalesce(state_row.principles->>'authority','');
    select * into state_row from fauxlore.state_profiles where state_id=state_value for update;
    if state_row.prestige<fauxlore.permanent_prestige_action_cost(state_value,10) then raise sqlstate '22023' using message='Для местного брака требуется 10 ОП'; end if;
    insert into fauxlore.state_characters(state_id,name,surname,gender,age,race_id,religion_id,legitimacy)
    values(state_value,candidate.name,candidate.surname,candidate.gender,candidate.age,candidate.race_id,candidate.religion_id,'Неприменимо') returning * into spouse_row;
    perform fauxlore.generate_character_traits(spouse_row.id,spouse_row.age);
    insert into fauxlore.state_marriages(character_a_id,character_b_id,marriage_type,lawful_for_a,lawful_for_b,started_at_turn)
    values(ruler.id,spouse_row.id,'local',authority_name='Династия',authority_name='Династия',calendar_row.turn);
    update fauxlore.state_marriage_candidates set selected_at=now() where id=(body->>'candidate_id')::bigint;
    update fauxlore.state_profiles set prestige=prestige-fauxlore.permanent_prestige_action_cost(state_value,10) where state_id=state_value;
    result:=jsonb_build_object('married',true,'spouse_id',spouse_row.id,'cost',fauxlore.permanent_prestige_action_cost(state_value,10));
    insert into fauxlore.operations(account_id,request_id,fingerprint,result) values(a.id,character_lifecycle_api.request_id,fingerprint,result);
    insert into fauxlore.notifications(account_id,kind,title,message) values(a.id,'marriage','Заключён местный брак','Правитель заключил местный брак. Потрачено 10 ОП.');
    return result;
  end if;
  raise sqlstate '22023' using message='Недопустимый запрос';
end $function$;

CREATE OR REPLACE FUNCTION fauxlore.turn_api(path text, method text, body jsonb, request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a fauxlore.accounts; calendar_row fauxlore.game_calendar; previous fauxlore.operations;
  fingerprint text; result jsonb; cfg jsonb; tax_rows jsonb; state_rows jsonb; states_count integer:=0;
  province_row record; estate_line record; tax_gross numeric; tax_net numeric; tax_effects jsonb; crown_tax numeric; estate_tax numeric; status_value text;
  beneficiary_id integer; beneficiary_name text; tax_share numeric; expected_year integer; expected_turn integer; race_rate numeric; religion_rate numeric;
  report_value jsonb:='[]'::jsonb;
begin
  if path='game/calendar' and method='GET' then
    select * into calendar_row from fauxlore.game_calendar where singleton=true;
    return jsonb_build_object('year',calendar_row.year,'turn',calendar_row.turn);
  end if;
  if path<>'admin/turn/advance' or method<>'POST' or jsonb_typeof(body) is distinct from 'object' or
    body-array['expected_year','expected_turn','report']<>'{}' or
    jsonb_typeof(body->'expected_year') is distinct from 'number' or jsonb_typeof(body->'expected_turn') is distinct from 'number' then
    raise sqlstate '22023' using message='Некорректный запрос смены хода';
  end if;
  if (body->>'expected_year')!~'^\d+$' or (body->>'expected_turn')!~'^\d+$' then
    raise sqlstate '22023' using message='Ожидаемые год и ход должны быть целыми числами';
  end if;
  if body ? 'report' and (jsonb_typeof(body->'report') is distinct from 'array' or octet_length((body->'report')::text)>1500000) then
    raise sqlstate '22023' using message='Некорректный запрос смены хода';
  end if;
  expected_year:=(body->>'expected_year')::integer; expected_turn:=(body->>'expected_turn')::integer;
  a:=fauxlore.current_account();
  if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
  if request_id is null then raise sqlstate '22023' using message='Нужен идентификатор команды'; end if;
  fingerprint:=md5(jsonb_build_array(method,path,body)::text);
  perform pg_advisory_xact_lock(hashtextextended(a.id::text||':'||request_id::text,0));
  select * into previous from fauxlore.operations o where o.account_id=a.id and o.request_id=turn_api.request_id;
  if found then
    if previous.fingerprint<>fingerprint then raise sqlstate '22023' using message='Идентификатор команды уже использован'; end if;
    return previous.result;
  end if;
  select * into calendar_row from fauxlore.game_calendar where singleton=true for update;
  if calendar_row.year<>expected_year or calendar_row.turn<>expected_turn then
    raise sqlstate '40001' using message='Ход уже изменён в другой сессии. Обновите страницу и повторите.';
  end if;
  select config into cfg from fauxlore.economy_parameters where singleton=true for share;
  perform fauxlore.resolve_military_movement(calendar_row.year,calendar_row.turn);
  perform fauxlore.resolve_military_attrition(calendar_row.year,calendar_row.turn);
  perform fauxlore.resolve_military_sieges(calendar_row.year,calendar_row.turn);
  perform fauxlore.resolve_military_encounters(calendar_row.year,calendar_row.turn);

  create temporary table if not exists pg_temp.turn_tax_lines(
    province_id integer, province_name text, recipient_id integer, recipient_name text,
    belonging text, gross numeric, crown numeric, estate numeric, corruption_loss numeric, crime_loss numeric, net numeric
  ) on commit drop;
  truncate pg_temp.turn_tax_lines;
  for province_row in
    select p.id,p.name,p.population,p.province_type,p.control,p.occupation,
      race.name race_name,rv.category_id race_id,religion.name religion_name,relv.category_id religion_id,owner.id owner_id,owner.name owner_name,
      occupier.id occupier_id,occupier.name occupier_name
    from fauxlore.provinces p
    left join fauxlore.province_values rv on rv.province_id=p.id and rv.layer='races'
    left join fauxlore.map_categories race on race.layer='races' and race.id=rv.category_id
    left join fauxlore.province_values relv on relv.province_id=p.id and relv.layer='religions'
    left join fauxlore.map_categories religion on religion.layer='religions' and religion.id=relv.category_id
    left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
    left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
    where p.kind='land' and (ov.category_id is not null or p.occupation is not null)
    order by p.id
  loop
    if province_row.occupation is not null and (province_row.owner_id is null or lower(province_row.occupation)<>lower(province_row.owner_name)) then
      beneficiary_id:=province_row.occupier_id; beneficiary_name:=province_row.occupier_name; tax_share:=.5;
      if beneficiary_id is null then raise sqlstate '22023' using message='Не найдено государство-оккупант провинции '||province_row.id; end if;
    else
      beneficiary_id:=province_row.owner_id; beneficiary_name:=province_row.owner_name; tax_share:=1;
    end if;
    if beneficiary_id is null then continue; end if;
    
    for estate_line in select * from fauxlore.province_estate_gross_tax(province_row.id,beneficiary_id,tax_share,cfg) loop
      if estate_line.gross is null then raise sqlstate '22023' using message='Не задана ставка сословия '||estate_line.estate; end if;
      tax_gross:=estate_line.gross;
      tax_effects:=fauxlore.state_tax_breakdown(tax_gross,
        (select fauxlore.effective_social_rate(beneficiary_id,'crime',crime) from fauxlore.state_profiles where state_id=beneficiary_id),
        (select fauxlore.effective_social_rate(beneficiary_id,'corruption',corruption) from fauxlore.state_profiles where state_id=beneficiary_id),cfg);
      tax_net:=floor((tax_effects->>'net')::numeric*fauxlore.effective_province_tax_efficiency(beneficiary_id,province_row.id)*fauxlore.effective_province_control(province_row.id,beneficiary_id)/100);
      status_value:=fauxlore.estate_status_for(beneficiary_id,estate_line.estate);
      select crown,estate into crown_tax,estate_tax
        from fauxlore.split_province_tax(tax_net,estate_line.estate,status_value,cfg);
      insert into pg_temp.turn_tax_lines values(province_row.id,province_row.name,beneficiary_id,beneficiary_name,
        estate_line.estate,tax_gross,crown_tax,estate_tax,
        (tax_effects->>'corruption_loss')::numeric,(tax_effects->>'crime_loss')::numeric,tax_net);
    end loop;
  end loop;

  with receipts as (
    select recipient_id,'Корона'::text estate,sum(crown)::numeric(14,2) amount from pg_temp.turn_tax_lines group by recipient_id
    union all
    select recipient_id,belonging,sum(estate)::numeric(14,2) from pg_temp.turn_tax_lines where belonging<>'Отсутствует' group by recipient_id,belonging
  )
  insert into fauxlore.state_treasuries(state_id,estate,balance)
  select recipient_id,estate,amount from receipts where amount<>0
  on conflict(state_id,estate) do update set balance=fauxlore.state_treasuries.balance+excluded.balance,updated_at=now();
  update fauxlore.state_profiles sp set treasury=(select coalesce(sum(st.balance),0) from fauxlore.state_treasuries st where st.state_id=sp.state_id)
  where exists(select 1 from pg_temp.turn_tax_lines l where l.recipient_id=sp.state_id);

  select coalesce(jsonb_agg(state_report order by state_report->>'name'),'[]'::jsonb),count(*)::integer
    into report_value,states_count
  from (
    select jsonb_build_object(
      'id',s.recipient_id,'name',s.recipient_name,
      'province_count',count(distinct l.province_id),
      'gross_taxes',round(coalesce(sum(l.gross),0),2),
      'corruption_tax_loss',round(coalesce(sum(l.corruption_loss),0),2),'crime_tax_loss',round(coalesce(sum(l.crime_loss),0),2),'net_taxes',round(coalesce(sum(l.net),0),2),
      'crown_taxes',round(coalesce(sum(l.crown),0),2),
      'estate_taxes',round(coalesce(sum(l.estate),0),2),
      'tax_buckets',coalesce((select jsonb_object_agg(st.estate,round(st.balance,2)) from fauxlore.state_treasuries st where st.state_id=s.recipient_id),'{}'::jsonb),
      'opening_treasury',round(coalesce((select sum(st.balance) from fauxlore.state_treasuries st where st.state_id=s.recipient_id),0)-coalesce(sum(l.crown+l.estate),0),2),
      'closing_treasury',round(coalesce((select sum(st.balance) from fauxlore.state_treasuries st where st.state_id=s.recipient_id),0),2),
      'tax_details',coalesce(jsonb_agg(jsonb_build_object('province_id',l.province_id,'province_name',l.province_name,
        'estate',l.belonging,'gross',l.gross,'corruption_loss',l.corruption_loss,'crime_loss',l.crime_loss,'net',l.net,'crown',l.crown,'estate',l.estate) order by l.province_id)
        filter(where l.province_id is not null),'[]'::jsonb)
    ) state_report
    from (select distinct recipient_id,recipient_name from pg_temp.turn_tax_lines) s
    left join pg_temp.turn_tax_lines l on l.recipient_id=s.recipient_id
    group by s.recipient_id,s.recipient_name
  ) reports;
  insert into fauxlore.turn_economy_reports(year,turn,report,created_by)
    values(calendar_row.year,calendar_row.turn,report_value,a.id);

  perform set_config('fauxlore.turn_advance','1',true);
  -- Keep the established annual character lifecycle within this same atomic turn.
  for province_row in
    select ch.id,ch.state_id,ch.age,ch.name,ch.surname,ch.is_current_ruler,coalesce(rc.name,'') race_name
    from fauxlore.state_characters ch left join fauxlore.map_categories rc on rc.layer='races' and rc.id=ch.race_id
    where ch.alive order by ch.id for update of ch
  loop
    declare age_value integer; death_chance numeric; died boolean;
    begin
      age_value:=least(250,province_row.age+1);
      death_chance:=fauxlore.character_death_chance(province_row.id,age_value,province_row.race_name);
      died:=death_chance>0 and random()<death_chance;
      update fauxlore.state_characters set age=age_value,alive=not died,
        died_at_turn=case when died then calendar_row.turn else died_at_turn end,
        is_current_ruler=case when died and province_row.is_current_ruler then false else is_current_ruler end where id=province_row.id;
      if not died then perform fauxlore.roll_personality_trait(province_row.id,age_value); end if;
      if died and province_row.is_current_ruler then
        insert into fauxlore.notifications(account_id,kind,title,message)
        select recipients.account_id,'ruler_death','Умер правитель государства',
          'Правитель '||trim(province_row.name||' '||province_row.surname)||' умер в возрасте '||age_value||' лет. Требуется провести передачу власти.'
        from (
          select distinct ast.account_id from fauxlore.account_states ast where ast.layer='states' and ast.state_id=province_row.state_id
          union
          select ac.id from fauxlore.accounts ac where ac.role='admin'
            and not exists(select 1 from fauxlore.account_states ast where ast.layer='states' and ast.state_id=province_row.state_id)
        ) recipients;
      end if;
    end;
  end loop;
  update fauxlore.game_calendar set year=year+1,turn=turn+1,updated_at=now() where singleton=true returning * into calendar_row;
  perform set_config('fauxlore.turn_advance','',true);
  result:=jsonb_build_object('year',calendar_row.year,'turn',calendar_row.turn,
    'calculated_year',calendar_row.year-1,'calculated_turn',calendar_row.turn-1,'states_calculated',states_count);
  insert into fauxlore.operations(account_id,request_id,fingerprint,result) values(a.id,turn_api.request_id,fingerprint,result);
  return result;
end $function$;

CREATE OR REPLACE FUNCTION fauxlore.state_characters_payload(target_state_id integer)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with recursive ruler as (
    select ch.* from fauxlore.state_characters ch
    where ch.state_id=target_state_id and (ch.is_current_ruler or not exists(
      select 1 from fauxlore.state_characters active where active.state_id=target_state_id and active.is_current_ruler))
    order by ch.is_current_ruler desc,ch.id desc limit 1
  ), kin(id) as (
    select id from ruler
    union
    select x.id
    from kin k
    cross join lateral (
      select c.id from fauxlore.state_characters c where c.father_id=k.id or c.mother_id=k.id
      union all
      select c.father_id from fauxlore.state_characters c where c.id=k.id and c.father_id is not null
      union all
      select c.mother_id from fauxlore.state_characters c where c.id=k.id and c.mother_id is not null
      union all
      select m.character_a_id from fauxlore.state_marriages m where m.character_b_id=k.id
      union all
      select m.character_b_id from fauxlore.state_marriages m where m.character_a_id=k.id
    ) x
  ), related as (
    select ch.*,true related_to_ruler,
      case
        when ch.id=(select id from ruler) then case when ch.is_current_ruler then 'Правитель' else 'Бывший правитель' end
        when exists(select 1 from fauxlore.state_marriages m where m.ended_at_turn is null and
          ((m.character_a_id=ch.id and m.character_b_id=(select id from ruler)) or (m.character_b_id=ch.id and m.character_a_id=(select id from ruler))))
          then case when ch.gender='Женский' then 'Супруга' else 'Супруг' end
        when exists(select 1 from fauxlore.state_marriages m where m.ended_at_turn is not null and
          ((m.character_a_id=ch.id and m.character_b_id=(select id from ruler)) or (m.character_b_id=ch.id and m.character_a_id=(select id from ruler))))
          then case when ch.gender='Женский' then 'Бывшая супруга' else 'Бывший супруг' end
        when ch.id in ((select father_id from ruler),(select mother_id from ruler)) then 'Родитель'
        when (select id from ruler) in (ch.father_id,ch.mother_id) then 'Ребёнок'
        when exists(select 1 from fauxlore.state_characters rr where rr.id=(select id from ruler)
          and ((rr.father_id is not null and rr.father_id in (ch.father_id,ch.mother_id)) or (rr.mother_id is not null and rr.mother_id in (ch.father_id,ch.mother_id))))
          then 'Брат/сестра'
        else 'Родственник' end relationship
    from fauxlore.state_characters ch where ch.id in (select id from kin)
  ), others as (
    select ch.*,false related_to_ruler,'Не родственник правителя'::text relationship
    from fauxlore.state_characters ch
    where ch.state_id=target_state_id and ch.id not in (select id from kin)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'name',r.name,'surname',r.surname,'gender',r.gender,'title',r.title,'age',r.age,
    'race_id',r.race_id,'religion_id',r.religion_id,
    'race',(select c.name from fauxlore.map_categories c where c.layer='races' and c.id=r.race_id),
    'religion',(select c.name from fauxlore.map_categories c where c.layer='religions' and c.id=r.religion_id),
    'alive',r.alive,'legitimacy',r.legitimacy,'is_current_ruler',r.is_current_ruler,'is_regent',r.is_regent,
    'relationship',r.relationship,'related_to_ruler',r.related_to_ruler,'in_state',r.state_id=target_state_id,
    'traits',coalesce((select jsonb_agg(jsonb_build_object('key',td.key,'name',td.name,'description',td.description,'category',td.category,'is_dangerous',td.is_dangerous,'is_harmful',td.is_harmful,'effects',td.effects) order by td.category,td.sort_order) from fauxlore.character_traits ct join fauxlore.trait_definitions td on td.key=ct.trait_key where ct.character_id=r.id),'[]'::jsonb),
    'state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=r.state_id)
  ) order by r.related_to_ruler desc,r.is_current_ruler desc,r.is_regent desc,r.age desc,r.id),'[]'::jsonb)
  from (select * from related union all select * from others) r
$function$;

CREATE OR REPLACE FUNCTION fauxlore.admin_traits_api(path text, method text, body jsonb, request_id uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare a fauxlore.accounts; key_value text; character_value bigint; result jsonb;
begin
  a:=fauxlore.current_account();
  if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
  if path='admin/traits' and method='GET' then
    return coalesce((select jsonb_agg(to_jsonb(td) order by td.category,td.sort_order,td.name) from fauxlore.trait_definitions td),'[]'::jsonb);
  end if;
  if path='admin/traits' and method='POST' then
    key_value:=btrim(coalesce(body->>'key',''));
    if key_value !~ '^[a-z][a-z0-9_]{0,49}$' then raise sqlstate '22023' using message='Ключ трейта: латиница, цифры и подчёркивание'; end if;
    if length(btrim(coalesce(body->>'name',''))) not between 1 and 100 then raise sqlstate '22023' using message='Укажите название трейта'; end if;
    if body->>'category' not in ('genetic','personality') then raise sqlstate '22023' using message='Категория должна быть genetic или personality'; end if;
    if jsonb_typeof(coalesce(body->'effects','[]'::jsonb)) is distinct from 'array' then raise sqlstate '22023' using message='Эффекты должны быть массивом'; end if;
    if exists(select 1 from jsonb_array_elements(coalesce(body->'effects','[]'::jsonb)) e
      where jsonb_typeof(e->'value') is distinct from 'number'
        or coalesce(e->>'key','') not in (select distinct modifier_key from fauxlore.permanent_modifier_definitions)
           and coalesce(e->>'key','') not in ('death_chance','birth_chance')) then
      raise sqlstate '22023' using message='Неизвестный параметр эффекта или нечисловое значение'; end if;
    insert into fauxlore.trait_definitions(key,name,description,category,is_dangerous,is_harmful,generation_chance,
      inherit_chance_one,inherit_chance_both,effects,incompatible,active,sort_order,updated_at)
    values(key_value,btrim(body->>'name'),coalesce(body->>'description',''),body->>'category',
      coalesce((body->>'is_dangerous')::boolean,false),coalesce((body->>'is_harmful')::boolean,false),
      coalesce((body->>'generation_chance')::numeric,0),coalesce((body->>'inherit_chance_one')::numeric,0),
      coalesce((body->>'inherit_chance_both')::numeric,0),coalesce(body->'effects','[]'::jsonb),
      coalesce((select array_agg(x) from jsonb_array_elements_text(coalesce(body->'incompatible','[]'::jsonb)) x),'{}'::text[]),
      coalesce((body->>'active')::boolean,true),coalesce((body->>'sort_order')::integer,0),now())
    on conflict (key) do update set name=excluded.name,description=excluded.description,category=excluded.category,
      is_dangerous=excluded.is_dangerous,is_harmful=excluded.is_harmful,generation_chance=excluded.generation_chance,
      inherit_chance_one=excluded.inherit_chance_one,inherit_chance_both=excluded.inherit_chance_both,
      effects=excluded.effects,incompatible=excluded.incompatible,active=excluded.active,sort_order=excluded.sort_order,updated_at=now();
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
    return jsonb_build_object('saved',true,'key',key_value);
  end if;
  if path like 'admin/traits/%' and method='DELETE' then
    key_value:=split_part(path,'/',3);
    delete from fauxlore.trait_definitions where key=key_value;
    if not found then raise sqlstate 'P0002' using message='Трейт не найден'; end if;
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
    return jsonb_build_object('deleted',true,'key',key_value);
  end if;
  if path ~ '^admin/characters/[0-9]+/traits$' and method='PATCH' then
    character_value:=split_part(path,'/',3)::bigint;
    if not exists(select 1 from fauxlore.state_characters where id=character_value) then raise sqlstate 'P0002' using message='Персонаж не найден'; end if;
    if jsonb_typeof(body->'traits') is distinct from 'array' then raise sqlstate '22023' using message='Передайте список трейтов'; end if;
    if exists(select 1 from jsonb_array_elements_text(body->'traits') k where not exists(select 1 from fauxlore.trait_definitions td where td.key=k)) then
      raise sqlstate '22023' using message='Неизвестный трейт'; end if;
    delete from fauxlore.character_traits where character_id=character_value;
    insert into fauxlore.character_traits(character_id,trait_key,source,acquired_turn)
      select character_value,k,'admin',(select turn from fauxlore.game_calendar where singleton)
      from jsonb_array_elements_text(body->'traits') k;
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
    return jsonb_build_object('saved',true,'character_id',character_value);
  end if;
  raise sqlstate 'P0002' using message='Метод API трейтов не найден';
end $function$;

CREATE OR REPLACE FUNCTION public.fauxlore_api(path text, method text DEFAULT 'GET'::text, body jsonb DEFAULT '{}'::jsonb, request_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$ begin
 if path ~ '^admin/(markers/[0-9]+/position|characters/[0-9]+)$' then return fauxlore.admin_marker_character_edit_api(path,method,body,request_id); end if;
 if path ~ '^(my|admin)/states/[0-9]+/estate-tax-rates$' then return fauxlore.estate_tax_rates_api(path,method,body,request_id); end if; if path in ('economy/config','admin/economy/config') then return fauxlore.economy_config_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/politics$' and method='PATCH' then return fauxlore.group_status_api(path,method,body,request_id); end if;
if path ~ '^(my|admin)/states/[0-9]+/loans(/(borrow|[0-9]+/repay))?$' then return fauxlore.state_estate_loans_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/transit-toll$' then return fauxlore.transit_toll_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/provinces/[0-9]+/belonging$' then return fauxlore.province_belonging_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-duty$' then return fauxlore.state_trade_duty_api(path,method,body,request_id);
 elsif path in ('my/economy/treasuries','admin/economy/treasuries') or path ~ '^(my|admin)/states/[0-9]+/tax-rates$' then return fauxlore.state_tax_rates_api(path,method,body,request_id);
 elsif path in ('my/trade-agreements','my/trade-agreements/preview-route') or path ~ '^(my|admin)/trade-agreements/[0-9]+/(accept|decline|cancel)$' then return fauxlore.trade_api(path,method,body,request_id);
  elsif path='my/trade-settlements' then return fauxlore.trade_api(path,method,body,request_id);
  elsif path='my/trade-market' then return fauxlore.trade_market_api(path,method,body,request_id);
  elsif path ~ '^my/trade-availability/[0-9]+$' then return fauxlore.trade_availability_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/indicators$' then return fauxlore.state_indicators_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^admin/provinces/[0-9]+/neutral-fortress$' then return fauxlore.neutral_fortress_api(path,method,body,request_id);
  elsif path='my/sieges' or path ~ '^(my|admin)/sieges/[0-9]+(/action|/approve)?$' then return fauxlore.siege_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/sieges/[0-9]+/assault$' then return fauxlore.siege_assault_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/fund$' then return fauxlore.siege_fund_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/equipment$' then return fauxlore.siege_equipment_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/assault-step$' then return fauxlore.siege_assault_step_api(path,method,body,request_id);
  elsif path ~ '^admin/sieges/[0-9]+/engines$' then return fauxlore.siege_defender_engines_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/tax-forecast$' then return fauxlore.state_tax_forecast_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/resource-forecast$' then return fauxlore.state_resource_forecast_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-zone-share$' then return fauxlore.trade_zone_share_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/transit-tolls$' then return fauxlore.trade_route_transit_api(path,method,body,request_id);

 elsif path='map/revision' and method='GET' then return fauxlore.map_revision();
 elsif path ~ '^my/states/[0-9]+/(birth-events|birth-events/[0-9]+/name|marriage-candidates|marriages/local)$' then return fauxlore.character_lifecycle_api(path,method,body,request_id);
 elsif path ~ '^my/states/[0-9]+/characters$' or path ~ '^admin/states/[0-9]+/characters$' then return fauxlore.characters_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/marriages(/[0-9]+/dissolve)?$' then return fauxlore.marriage_dissolution_api(path,method,body,request_id); elsif path='my/marriage-offers' or path ~ '^(my|admin)/marriage-offers/[0-9]+/(accept|reject)$' then return fauxlore.dynastic_marriage_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/abdicate$' then return fauxlore.abdicate_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/(succession(/events/[0-9]+/choose)?|politics|designate)$' then return fauxlore.succession_api(path,method,body,request_id);
 elsif path='admin/traits' or path like 'admin/traits/%' or path ~ '^admin/characters/[0-9]+/traits$' then return fauxlore.admin_traits_api(path,method,body,request_id);
 elsif path='my/applications' and method='GET' then return fauxlore.my_applications(); elsif path='my/applications' and method='POST' then return fauxlore.registration_api_with_surname(path,method,body,request_id);
 elsif path ~ '^admin/applications/[0-9]+$' and method='PATCH' then return fauxlore.registration_api_with_surname(path,method,body,request_id);
 elsif path in ('registration/settings','admin/registration/settings') then return fauxlore.registration_api(path,method,body,request_id);
 elsif path='my/applications' or path like 'admin/applications%' or path='notifications' or path like 'notifications/%' then return fauxlore.registration_api(path,method,body,request_id);
 elsif path ~ '^my/applications/[0-9]+$' then return fauxlore.application_details(path,method,body);
 elsif path ~ '^state-emblem/[0-9]+$' or path ~ '^admin/state-emblem/[0-9]+$' then return fauxlore.state_emblem_api(path,method,body,request_id);
 elsif path ~ '^admin/states/[0-9]+/army$' then return fauxlore.army_budget_api(path,method,body,request_id);
 elsif path='admin/turn/latest-report' then return fauxlore.turn_budget_report_api(path,method);
 elsif path='game/calendar' or path='admin/turn/advance' then return fauxlore.turn_api(path,method,body,request_id);
 elsif path='admin/states' then return fauxlore.state_api(path,method,body,request_id);
 elsif path='my/states' or path like 'admin/states/%' then return fauxlore.game_state_api(path,method,body,request_id);
 elsif path='my/diplomatic-proposals' or path ~ '^my/diplomatic-proposals/[0-9]+/(accept|reject|cancel|end)$' then return fauxlore.diplomatic_proposals_api(path,method,body,request_id); else return fauxlore.api(path,method,body,request_id); end if;
end $function$;

notify pgrst,'reload schema';