-- 2026.12.10: настройки регистрации государства. Лимит стартовых провинций,
-- стартовая казна и престиж хранятся в _settings под ключом registration и
-- редактируются в Мастерской администратора.

CREATE OR REPLACE FUNCTION fauxlore.plural_provinces(n integer) RETURNS text
 LANGUAGE sql IMMUTABLE SET search_path TO ''
AS $$
  select case when n%10=1 and n%100<>11 then 'провинцию'
              when n%10 in (2,3,4) and n%100 not in (12,13,14) then 'провинции'
              else 'провинций' end
$$;

CREATE OR REPLACE FUNCTION fauxlore.registration_settings() RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  select jsonb_build_object(
    'province_limit',greatest(1,least(100,coalesce((select (value_json->>'province_limit')::integer from fauxlore._settings where key='registration'),10))),
    'treasury',coalesce((select (value_json->>'treasury')::numeric from fauxlore._settings where key='registration'),15000),
    'prestige',coalesce((select (value_json->>'prestige')::numeric from fauxlore._settings where key='registration'),10))
$$;

revoke all on function fauxlore.plural_provinces(integer) from public;
revoke all on function fauxlore.registration_settings() from public;
CREATE OR REPLACE FUNCTION fauxlore.validate_state_application_connectivity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare adjacency_data jsonb; reached_count integer; limit_value integer;
begin
  limit_value:=greatest(1,least(100,(fauxlore.registration_settings()->>'province_limit')::integer));
  select neighbors into adjacency_data from fauxlore.map_adjacency where singleton;
  if adjacency_data is null then raise sqlstate '55000' using message='Не загружена схема соседства провинций'; end if;
  with recursive selected(id) as (
    select unnest(new.province_ids)
  ), links(a,b) as (
    select a.id,b.id from selected a cross join selected b
    where a.id<>b.id and (
      coalesce(adjacency_data->a.id::text,'[]'::jsonb) @> jsonb_build_array(b.id)
      or coalesce(adjacency_data->b.id::text,'[]'::jsonb) @> jsonb_build_array(a.id)
      or exists(
        select 1 from jsonb_array_elements(coalesce(adjacency_data->a.id::text,'[]'::jsonb)) sea(value)
        join fauxlore.provinces water on water.id=(sea.value#>>'{}')::integer and water.kind='sea'
        where coalesce(adjacency_data->b.id::text,'[]'::jsonb) @> jsonb_build_array(water.id)
      )
    )
  ), reachable(id) as (
    select new.province_ids[1]
    union
    select links.b from reachable join links on links.a=reachable.id
  )
  select count(distinct id) into reached_count from reachable;
  if reached_count<>limit_value then
    raise sqlstate '22023' using message='Выбранные '||limit_value||' '||fauxlore.plural_provinces(limit_value)||' должны соседствовать напрямую или через одну морскую провинцию';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION fauxlore.registration_api(path text, method text, body jsonb, request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a fauxlore.accounts; result jsonb; app fauxlore.state_applications; app_id bigint;
  state_value integer; state_name text; race_value integer; religion_value integer;
  province_value integer; province_item fauxlore.provinces; image_data text; image_bytes bytea;
  form_value text; status_value text; reason_value text; notification_value bigint;
  distinct_count integer; previous fauxlore.operations; fingerprint text; settings jsonb; limit_value integer;
begin
  a:=fauxlore.current_account();
  settings:=fauxlore.registration_settings();
  limit_value:=greatest(1,least(100,(settings->>'province_limit')::integer));
  if method='GET' and path='my/applications' then
    select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into result
      from (select id,status,state_name,state_color,principles,ruler_name,ruler_gender,ruler_title,ruler_age,
        race_id,religion_id,history,province_ids,capital_province_id,capital_x,capital_y,capital_name,emblem_type,
        rejection_reason,state_id,created_at,reviewed_at from fauxlore.state_applications where account_id=a.id) x;
    return result;
  elsif method='GET' and path='notifications' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'kind',n.kind,'title',n.title,'message',n.message,
      'application_id',n.application_id,'created_at',n.created_at,'read',n.read_at is not null,
      'target_provinces',n.target_provinces,'target_layer',n.target_layer)
      order by n.created_at desc) from fauxlore.notifications n where n.account_id=a.id),'[]'::jsonb);
  elsif method='GET' and path='admin/applications' then
    if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at) from (
      select sa.*,ac.nickname as applicant_nickname,ac.email as applicant_email
      from fauxlore.state_applications sa join fauxlore.accounts ac on ac.id=sa.account_id
      where sa.status='На рассмотрении') x),'[]'::jsonb);
  end if;
  if method='GET' and path='registration/settings' then return settings; end if;
  if method='GET' and path='admin/registration/settings' then
    if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    return settings;
  end if;
  if request_id is null then raise sqlstate '22023' using message='Нужен идентификатор команды'; end if;
  fingerprint:=md5(jsonb_build_array(method,path,body)::text);
  perform pg_advisory_xact_lock(hashtextextended(a.id::text||':'||request_id::text,0));
  select * into previous from fauxlore.operations o where o.account_id=a.id and o.request_id=registration_api.request_id;
  if found then
    if previous.fingerprint<>fingerprint then raise sqlstate '22023' using message='Идентификатор команды уже использован'; end if;
    return previous.result;
  end if;
  if method='POST' and path='my/applications' then
    if body-array['state_name','state_color','principles','ruler_name','ruler_gender','ruler_title','ruler_age',
      'race_id','religion_id','history','province_ids','capital_province_id','capital_x','capital_y','capital_name','emblem_data','rules_acknowledged']<>'{}' then
      raise sqlstate '22023' using message='Анкета содержит неизвестные поля'; end if;
    if body->>'rules_acknowledged'<>'true' then raise sqlstate '22023' using message='Подтвердите, что изучили Правила и Механики'; end if;
    state_name:=nullif(btrim(body->>'state_name'),'');
    if state_name is null or length(state_name)>100 then raise sqlstate '22023' using message='Укажите название государства до 100 символов'; end if;
    if body->>'state_color' !~ '^#[0-9a-fA-F]{6}$' then raise sqlstate '22023' using message='Выберите цвет государства'; end if;
    if length(btrim(coalesce(body->>'ruler_name','')))<2 or length(btrim(coalesce(body->>'ruler_title','')))<2 then
      raise sqlstate '22023' using message='Заполните имя и титул правителя'; end if;
    if body->>'ruler_gender' not in ('Мужской','Женский','Иной') or coalesce((body->>'ruler_age')::integer,0)<30 then
      raise sqlstate '22023' using message='Возраст правителя должен быть не менее 30 лет'; end if;
    if length(coalesce(body->>'history','')) not between 1500 and 4000 then raise sqlstate '22023' using message='История должна содержать от 1500 до 4000 символов'; end if;
    if jsonb_typeof(body->'principles') is distinct from 'object' or
      (body->'principles')-array['authority','structure','economy','military']<>'{}'::jsonb or
      (select count(*) from jsonb_object_keys(case when jsonb_typeof(body->'principles')='object' then body->'principles' else '{}'::jsonb end))<>4 then raise sqlstate '22023' using message='Заполните все четыре принципа государства'; end if;
    form_value:=fauxlore.government_form(body->'principles');
    race_value:=(body->>'race_id')::integer; religion_value:=(body->>'religion_id')::integer;
    if not exists(select 1 from fauxlore.map_categories where layer='races' and id=race_value) or
       not exists(select 1 from fauxlore.map_categories where layer='religions' and id=religion_value) then
      raise sqlstate '22023' using message='Официальная раса или религия не найдена'; end if;
    if jsonb_typeof(body->'province_ids') is distinct from 'array' or jsonb_array_length(body->'province_ids')<>limit_value then
      raise sqlstate '22023' using message='Выберите '||limit_value||' '||fauxlore.plural_provinces(limit_value); end if;
    select count(distinct v::integer) into distinct_count from jsonb_array_elements_text(body->'province_ids') e(v);
    if distinct_count<>limit_value then raise sqlstate '22023' using message='Провинции не должны повторяться'; end if;
    province_value:=(body->>'capital_province_id')::integer;
    if not province_value=any(array(select v::integer from jsonb_array_elements_text(body->'province_ids') e(v))) then
      raise sqlstate '22023' using message='Столица должна находиться в одной из выбранных провинций'; end if;
    if jsonb_typeof(body->'capital_x') is distinct from 'number' or jsonb_typeof(body->'capital_y') is distinct from 'number' then
      raise sqlstate '22023' using message='Укажите точку столицы на карте'; end if;
    if fauxlore.military_province_mask_id((body->>'capital_x')::double precision,(body->>'capital_y')::double precision) is distinct from province_value then
      raise sqlstate '22023' using message='Точка столицы должна находиться внутри выбранной провинции'; end if;
    perform 1 from fauxlore.provinces where id=any(array(select v::integer from jsonb_array_elements_text(body->'province_ids') e(v))) order by id for update;
    if (select count(*) from fauxlore.provinces p where p.id=any(array(select v::integer from jsonb_array_elements_text(body->'province_ids') e(v))) and p.kind='land')<>limit_value then
      raise sqlstate '22023' using message='Выбирать можно только сухопутные провинции'; end if;
    if (select count(*) from fauxlore.province_values v where v.province_id=any(array(select x::integer from jsonb_array_elements_text(body->'province_ids') e(x))) and v.layer='trade')<>limit_value then
      raise sqlstate '22023' using message='У каждой выбранной провинции должна быть назначена торговая зона'; end if;
    if exists(select 1 from fauxlore.province_values v where v.province_id=any(array(select x::integer from jsonb_array_elements_text(body->'province_ids') e(x))) and v.layer='states') or
       exists(select 1 from fauxlore.application_provinces ap where ap.province_id=any(array(select x::integer from jsonb_array_elements_text(body->'province_ids') e(x)))) then
      raise sqlstate '23505' using message='Одна или несколько провинций уже принадлежат государству или зарезервированы другой заявкой'; end if;
    image_data:=body->>'emblem_data';
    if image_data !~ '^data:image/(png|jpeg|webp);base64,[A-Za-z0-9+/=\r\n]+$' then raise sqlstate '22023' using message='Загрузите символику в формате JPG, PNG или WebP'; end if;
    begin image_bytes:=decode(split_part(image_data,',',2),'base64'); exception when others then raise sqlstate '22023' using message='Не удалось прочитать файл символики'; end;
    if octet_length(image_bytes)>2097152 then raise sqlstate '22023' using message='Символика должна быть не больше 2 МБ'; end if;
    if exists(select 1 from fauxlore.state_applications where account_id=a.id and status='На рассмотрении') then
      raise sqlstate '23505' using message='У вас уже есть заявка на рассмотрении'; end if;
    insert into fauxlore.state_applications(account_id,state_name,state_color,principles,ruler_name,ruler_gender,ruler_title,ruler_age,
      race_id,religion_id,history,province_ids,capital_province_id,capital_x,capital_y,capital_name,emblem_base64,emblem_type)
      values(a.id,state_name,lower(body->>'state_color'),body->'principles',btrim(body->>'ruler_name'),body->>'ruler_gender',
        btrim(body->>'ruler_title'),(body->>'ruler_age')::smallint,race_value,religion_value,body->>'history',
        array(select v::integer from jsonb_array_elements_text(body->'province_ids') e(v)),province_value,(body->>'capital_x')::double precision,(body->>'capital_y')::double precision,
        btrim(body->>'capital_name'),split_part(image_data,',',2),split_part(substr(image_data,6),';',1)) returning * into app;
    insert into fauxlore.application_provinces(province_id,application_id) select unnest(app.province_ids),app.id;
    insert into fauxlore.notifications(account_id,kind,title,message,application_id)
      select id,'application_submitted','Новая анкета государства',a.nickname||' отправил анкету «'||app.state_name||'».',app.id
      from fauxlore.accounts where role='admin';
    result:=jsonb_build_object('id',app.id,'status',app.status,'state_name',app.state_name,'created_at',app.created_at,
      'province_ids',to_jsonb(app.province_ids),'capital_province_id',app.capital_province_id,'form_name',form_value);
  elsif method='PATCH' and path='notifications/read-all' then
    update fauxlore.notifications set read_at=coalesce(read_at,now()) where account_id=a.id and read_at is null;
    result:=jsonb_build_object('ok',true);
  elsif method='PATCH' and path~'^notifications/[0-9]+/read$' then
    update fauxlore.notifications set read_at=coalesce(read_at,now()) where id=split_part(path,'/',2)::bigint and account_id=a.id;
    if not found then raise sqlstate 'P0002' using message='Уведомление не найдено'; end if;
    result:=jsonb_build_object('ok',true);
  elsif method='PATCH' and path~'^admin/applications/[0-9]+$' then
    if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    app_id:=split_part(path,'/',3)::bigint;status_value:=body->>'status';reason_value:=nullif(btrim(body->>'rejection_reason'),'');
    if body-array['status','rejection_reason']<>'{}' or status_value not in ('Принято','Отклонено') then raise sqlstate '22023' using message='Выберите решение по анкете'; end if;
    select * into app from fauxlore.state_applications where id=app_id and status='На рассмотрении' for update;
    if not found then raise sqlstate 'P0002' using message='Анкета не найдена или уже рассмотрена'; end if;
    if status_value='Отклонено' then
      if length(coalesce(reason_value,''))<5 or length(reason_value)>1000 then raise sqlstate '22023' using message='Укажите причину отклонения (от 5 до 1000 символов)'; end if;
      update fauxlore.state_applications set status=status_value,rejection_reason=reason_value,reviewed_by=a.id,reviewed_at=now() where id=app.id;
      delete from fauxlore.application_provinces where application_id=app.id;
      insert into fauxlore.notifications(account_id,kind,title,message,application_id)
        values(app.account_id,'application_rejected','Анкета отклонена','Анкета «'||app.state_name||'» отклонена. Причина: '||reason_value,app.id);
      result:=jsonb_build_object('id',app.id,'status',status_value,'rejection_reason',reason_value);
    else
      perform 1 from fauxlore.provinces where id=any(app.province_ids) order by id for update;
      if exists(select 1 from fauxlore.province_values v where v.province_id=any(app.province_ids) and v.layer='states') then
        raise sqlstate '23505' using message='Выбранная провинция уже занята. Анкету нельзя принять.'; end if;
      perform pg_advisory_xact_lock(hashtextextended('fauxlore:state-category',0));
      select coalesce(max(id),0)+1 into state_value from fauxlore.map_categories where layer='states';
      state_name:=app.state_name; form_value:=fauxlore.government_form(app.principles);
      insert into fauxlore.map_categories(layer,id,name,color) values('states',state_value,app.state_name,app.state_color);
      insert into fauxlore.state_profiles(state_id,is_npc,principles,government_name,official_race_id,official_religion_id,
        created_by,emblem_base64,emblem_type,ruler_name,ruler_gender,ruler_title,ruler_age,state_history,capital_province_id,capital_name,treasury,prestige,recruits)
        values(state_value,false,app.principles,form_value,app.race_id,app.religion_id,a.id,app.emblem_base64,app.emblem_type,
          app.ruler_name,app.ruler_gender,app.ruler_title,app.ruler_age,app.history,app.capital_province_id,app.capital_name,(settings->>'treasury')::numeric,(settings->>'prestige')::numeric,0);
      insert into fauxlore.account_states(account_id,layer,state_id) values(app.account_id,'states',state_value);
      insert into fauxlore.province_values(province_id,layer,category_id) select unnest(app.province_ids),'states',state_value;
      insert into fauxlore.province_values(province_id,layer,category_id) values(app.capital_province_id,'races',app.race_id)
        on conflict(province_id,layer) do update set category_id=excluded.category_id;
      insert into fauxlore.province_values(province_id,layer,category_id) values(app.capital_province_id,'religions',app.religion_id)
        on conflict(province_id,layer) do update set category_id=excluded.category_id;
      update fauxlore.provinces set province_type=case when id=app.capital_province_id then 'Столичная' else 'Регион' end,
        has_capital_marker=(id=app.capital_province_id) where id=any(app.province_ids);
      update fauxlore.state_profiles set recruits=greatest(0,coalesce((fauxlore.state_recruitment(state_value)->>'recruit_limit')::integer,0)) where state_id=state_value;
      select * into province_item from fauxlore.provinces where id=app.capital_province_id;
      insert into fauxlore.map_markers(province_id,x,y,type,name,state_id)
        values(app.capital_province_id,coalesce(app.capital_x,(province_item.center->>0)::float8),coalesce(app.capital_y,(province_item.center->>1)::float8),'capital',app.capital_name,state_value);
      update fauxlore.state_applications set status=status_value,state_id=state_value,reviewed_by=a.id,reviewed_at=now() where id=app.id;
      delete from fauxlore.application_provinces where application_id=app.id;
      insert into fauxlore.notifications(account_id,kind,title,message,application_id)
        values(app.account_id,'application_accepted','Анкета принята','Создано государство «'||app.state_name||'». Казна: '||(settings->>'treasury')||' G, престиж: '||(settings->>'prestige')||' ОП. Начальный резерв рекрутов заполнен до текущего лимита.',app.id);
      result:=jsonb_build_object('id',app.id,'status',status_value,'state_id',state_value,'state_name',state_name,'form_name',form_value,
        'treasury',(settings->>'treasury')::numeric,'prestige',(settings->>'prestige')::numeric,'recruits',(select recruits from fauxlore.state_profiles where state_id=state_value),'recruit_limit',(fauxlore.state_recruitment(state_value)->>'recruit_limit')::integer);
      update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
    end if;
  elsif method='PATCH' and path='admin/registration/settings' then
    if a.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    perform pg_advisory_xact_lock(hashtextextended('fauxlore:registration-settings',0));
    if jsonb_typeof(body) is distinct from 'object' or body-array['province_limit','treasury','prestige']<>'{}'::jsonb then
      raise sqlstate '22023' using message='Неизвестные поля настроек регистрации'; end if;
    if jsonb_typeof(body->'province_limit') is distinct from 'number' or jsonb_typeof(body->'treasury') is distinct from 'number'
       or jsonb_typeof(body->'prestige') is distinct from 'number' then
      raise sqlstate '22023' using message='Все значения должны быть числами'; end if;
    if (body->>'province_limit')::numeric<>trunc((body->>'province_limit')::numeric) or (body->>'province_limit')::numeric not between 1 and 100 then
      raise sqlstate '22023' using message='Количество провинций — целое число от 1 до 100'; end if;
    if (body->>'treasury')::numeric<0 or (body->>'treasury')::numeric>1000000000 then
      raise sqlstate '22023' using message='Стартовая казна должна быть от 0 до 1 000 000 000'; end if;
    if (body->>'prestige')::numeric<0 or (body->>'prestige')::numeric>1000000 then
      raise sqlstate '22023' using message='Стартовый престиж должен быть от 0 до 1 000 000'; end if;
    settings:=jsonb_build_object('province_limit',(body->>'province_limit')::integer,'treasury',(body->>'treasury')::numeric,'prestige',(body->>'prestige')::numeric);
    update fauxlore._settings set value_json=settings where key='registration';
    if not found then insert into fauxlore._settings(key,value_json) values('registration',settings); end if;
    update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';
    result:=settings;  else raise sqlstate 'P0002' using message='Метод API анкет не найден';
  end if;
  insert into fauxlore.operations(account_id,request_id,fingerprint,result) values(a.id,registration_api.request_id,fingerprint,result);
  return result;
end $function$;
alter table fauxlore.state_applications drop constraint if exists state_applications_province_ids_check;
alter table fauxlore.state_applications add constraint state_applications_province_ids_check
  check (cardinality(province_ids) between 1 and 100);

do $seed$
begin
  if not exists(select 1 from fauxlore._settings where key='registration') then
    insert into fauxlore._settings(key,value_json)
      values('registration','{"province_limit":10,"treasury":15000,"prestige":10}'::jsonb);
  end if;
end $seed$;

notify pgrst,'reload schema';