-- 2026.12.12: Стена как форум — название поста и темы с активностью.

alter table fauxlore.wall_posts add column if not exists title text;

alter table fauxlore.wall_posts drop constraint if exists wall_posts_title_check;
alter table fauxlore.wall_posts add constraint wall_posts_title_check
  check (title is null or length(btrim(title)) between 1 and 200);

-- wall_api: название поста в create/edit_post/list и темы в filters:
-- Администратор всегда первым, дальше по последней активности, пустые государства тоже.
CREATE OR REPLACE FUNCTION fauxlore.wall_api(action text, payload jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare actor fauxlore.accounts; sid integer; pid bigint; cid bigint; verdict_state integer; expense_g integer; expense_op integer; image_item text; image_count integer; body_value text; title_value text; new_id bigint; item jsonb; effect_payload jsonb; verdict_mods jsonb; verdict_row record; current_balance numeric;
begin
  if auth.uid() is not null then actor:=fauxlore.current_account(); end if;
  if action='settings' then
    return (select jsonb_build_object('player_posting_enabled', player_posting_enabled) from fauxlore.wall_settings where singleton);
  end if;
  if action='set_posting' then
    if actor.id is null or actor.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    if jsonb_typeof(payload->'enabled') is distinct from 'boolean' then raise sqlstate '22023' using message='Укажите состояние публикации'; end if;
    update fauxlore.wall_settings set player_posting_enabled=(payload->>'enabled')::boolean where singleton;
    return (select jsonb_build_object('player_posting_enabled', player_posting_enabled) from fauxlore.wall_settings where singleton);
  end if;
  if action='filters' then
    return coalesce((select jsonb_agg(jsonb_build_object('key',q.key,'name',q.name,'post_count',q.post_count,'last_post_at',q.last_post_at) order by q.is_admin desc,q.last_post_at desc nulls last,q.name) from (
      select true as is_admin,'admin'::text as key,'Администратор'::text as name,count(p.id) as post_count,max(p.created_at) as last_post_at
      from fauxlore.accounts a left join fauxlore.wall_posts p on p.account_id=a.id
      where a.role='admin'
      union all
      select false,'s:'||s.id::text,s.name,count(p.id),max(p.created_at)
      from fauxlore.map_categories s left join fauxlore.wall_posts p on p.state_id=s.id
      where s.layer='states'
      group by s.id,s.name
      union all
      select false,'h:'||p.state_name,p.state_name,count(*),max(p.created_at)
      from fauxlore.wall_posts p where p.state_id is null and p.state_name is not null
      group by p.state_name
    ) q where q.name is not null),'[]'::jsonb);
  end if;
  if action='media' then
    return (select jsonb_build_object(
      'images',case when payload->>'defer_media'='true' then '[]'::jsonb else p.images end,
      'avatar',case when payload->>'defer_media'='true' and action='list' then null else case when a.avatar_base64 is not null and a.avatar_type is not null then 'data:'||a.avatar_type||';base64,'||a.avatar_base64 else null end end,
      'comments',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'avatar',case when payload->>'defer_media'='true' and action='list' then null else case when ca.avatar_base64 is not null and ca.avatar_type is not null then 'data:'||ca.avatar_type||';base64,'||ca.avatar_base64 else null end end) order by c.created_at,c.id) from fauxlore.wall_comments c join fauxlore.accounts ca on ca.id=c.account_id where c.post_id=p.id),'[]'::jsonb))
      from fauxlore.wall_posts p join fauxlore.accounts a on a.id=p.account_id where p.id=(payload->>'post_id')::bigint);
  end if;
  if action='list' then
    return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'can_edit',coalesce(actor.role='admin' and p.account_id=actor.id,false),'can_verdict',case when actor.role='admin' then true else exists(select 1 from fauxlore.judge_assignments j where j.judge_id=actor.id and j.player_id=p.account_id and j.judge_id<>j.player_id and exists(select 1 from fauxlore.account_states current_state where current_state.account_id=p.account_id and fauxlore.judge_can_review(actor.id,current_state.state_id))) end,'body',p.body,'rich_body',p.rich_body,'images',case when payload->>'defer_media'='true' then '[]'::jsonb else p.images end,'needs_verdict',p.needs_verdict,'created_at',p.created_at,
      'author',a.nickname,'avatar',case when payload->>'defer_media'='true' and action='list' then null else case when a.avatar_base64 is not null and a.avatar_type is not null then 'data:'||a.avatar_type||';base64,'||a.avatar_base64 else null end end,
      'role',a.role,'state',coalesce(s.name,p.state_name),'judge',coalesce((select string_agg(j.nickname,', ' order by j.nickname) from fauxlore.judge_assignments ja join fauxlore.accounts j on j.id=ja.judge_id where ja.player_id=p.account_id),(select ad.nickname from fauxlore.accounts ad where ad.role='admin' order by ad.id limit 1)),'judge_is_admin',not exists(select 1 from fauxlore.judge_assignments ja where ja.player_id=p.account_id),'likes',(select count(*) from fauxlore.wall_reactions r where r.post_id=p.id and r.reaction='like'),
      'dislikes',(select count(*) from fauxlore.wall_reactions r where r.post_id=p.id and r.reaction='dislike'),
      'my_reaction',(select r.reaction from fauxlore.wall_reactions r where r.post_id=p.id and r.account_id=actor.id),
      'comments',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'can_edit',coalesce(actor.role='admin' and c.account_id=actor.id,false),'body',c.body,'created_at',c.created_at,'author',ca.nickname,'avatar',case when payload->>'defer_media'='true' and action='list' then null else case when ca.avatar_base64 is not null and ca.avatar_type is not null then 'data:'||ca.avatar_type||';base64,'||ca.avatar_base64 else null end end,'role',ca.role,'state',cs.name,
      'likes',(select count(*) from fauxlore.wall_comment_reactions cr where cr.comment_id=c.id and cr.reaction='like'),
      'dislikes',(select count(*) from fauxlore.wall_comment_reactions cr where cr.comment_id=c.id and cr.reaction='dislike'),
      'my_reaction',(select cr.reaction from fauxlore.wall_comment_reactions cr where cr.comment_id=c.id and cr.account_id=actor.id)) order by c.created_at,c.id) from fauxlore.wall_comments c join fauxlore.accounts ca on ca.id=c.account_id left join fauxlore.account_states cas on cas.account_id=ca.id and cas.layer='states' left join fauxlore.map_categories cs on cs.layer='states' and cs.id=cas.state_id where c.post_id=p.id),'[]'::jsonb),
      'verdict',(select jsonb_build_object('body',v.body,'state',coalesce(vs.name,v.state_name),'treasury_expense',v.treasury_expense,'prestige_expense',v.prestige_expense,'created_at',v.created_at) from fauxlore.wall_verdicts v left join fauxlore.map_categories vs on vs.layer='states' and vs.id=v.state_id where v.post_id=p.id)) order by p.created_at desc,p.id desc)
      from (select wp.* from fauxlore.wall_posts wp
        join fauxlore.accounts wa on wa.id=wp.account_id
        where coalesce(payload->>'filter','all')='all'
          or (payload->>'filter'='admin' and wa.role='admin')
          or (payload->>'filter'='state' and
              case when wp.state_id is not null then 's:'||wp.state_id::text else 'h:'||wp.state_name end = payload->>'state_key')
        order by wp.created_at desc,wp.id desc limit greatest(1,least(1000,coalesce((payload->>'limit')::integer,5))) offset greatest(0,least(100000,coalesce((payload->>'offset')::integer,0)))) p
      join fauxlore.accounts a on a.id=p.account_id left join fauxlore.map_categories s on s.layer='states' and s.id=p.state_id),'[]'::jsonb);
  end if;
  if actor.id is null then raise sqlstate '42501' using message='Войдите в аккаунт'; end if;
  if action in ('edit_post','edit_comment') then
    if actor.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    if action='edit_post' then
      body_value:=case when payload ? 'rich_body' then fauxlore.wall_document_text(payload->'rich_body') else btrim(coalesce(payload->>'body','')) end;
      if length(body_value) not between 1 and 30000 then raise sqlstate '22023' using message='Пост должен содержать от 1 до 30000 символов'; end if;
      title_value:=case when payload ? 'title' then nullif(btrim(payload->>'title'),'') else null end;
    if payload ? 'title' and title_value is not null and length(title_value)>200 then raise sqlstate '22023' using message='Название поста должно быть не длиннее 200 символов'; end if;
    update fauxlore.wall_posts set body=body_value,rich_body=case when payload ? 'rich_body' then payload->'rich_body' else null end,title=case when payload ? 'title' then title_value else title end where id=(payload->>'post_id')::bigint and account_id=actor.id;
    else
      body_value:=btrim(coalesce(payload->>'body',''));
      if length(body_value) not between 1 and 3000 then raise sqlstate '22023' using message='Комментарий должен содержать от 1 до 3000 символов'; end if;
      update fauxlore.wall_comments set body=body_value where id=(payload->>'comment_id')::bigint and account_id=actor.id;
    end if;
    if not found then raise sqlstate '42501' using message='Можно редактировать только свои записи'; end if;
    return jsonb_build_object('updated',true);
  end if;
  if action='delete' then
    if actor.role<>'admin' then raise sqlstate '42501' using message='Нужна роль администратора'; end if;
    pid:=(payload->>'post_id')::bigint;
    delete from fauxlore.wall_posts where id=pid;
    if not found then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    return jsonb_build_object('deleted',true,'post_id',pid);
  elsif action='create' then
    if actor.role<>'admin' and not (select player_posting_enabled from fauxlore.wall_settings where singleton for share) then
      raise sqlstate '42501' using message='Сейчас выкладывание постов выключено, ожидайте нового хода!';
    end if;
    body_value:=case when payload ? 'rich_body' then fauxlore.wall_document_text(payload->'rich_body') else btrim(coalesce(payload->>'body','')) end;
    if length(body_value)>30000 or length(body_value)<(case when actor.role='admin' then 1 else 1500 end) then raise sqlstate '22023' using message=(case when actor.role='admin' then 'Пост должен содержать от 1 до 30000 символов' else 'Пост должен содержать от 1500 до 30000 символов' end); end if;
    title_value:=nullif(btrim(coalesce(payload->>'title','')),'');
    if title_value is not null and length(title_value)>200 then raise sqlstate '22023' using message='Название поста должно быть не длиннее 200 символов'; end if;
    if jsonb_typeof(coalesce(payload->'images','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(payload->'images','[]'::jsonb))>2 then raise sqlstate '22023' using message='Допустимо не более двух изображений'; end if;
    for image_item in select value from jsonb_array_elements_text(coalesce(payload->'images','[]'::jsonb)) value loop
      if image_item !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' or length(image_item)>2800000 then raise sqlstate '22023' using message='Изображение должно быть JPG, PNG или WebP, до 2 МБ'; end if;
      if octet_length(decode(split_part(image_item,',',2),'base64'))>2097152 then raise sqlstate '22023' using message='Изображение превышает 2 МБ'; end if;
    end loop;
    if actor.role<>'admin' then
      select state_id into sid from fauxlore.account_states where account_id=actor.id and layer='states' order by state_id limit 1;
      if sid is null then raise sqlstate '42501' using message='Публиковать могут только игроки с государством'; end if;
      update fauxlore.state_profiles set prestige=prestige-3 where state_id=sid and prestige>=3;
      if not found then raise sqlstate '22023' using message='Для публикации нужно 3 ОП'; end if;
    end if;
    insert into fauxlore.wall_posts(account_id,state_id,body,images,needs_verdict,title) values(actor.id,sid,body_value,coalesce(payload->'images','[]'::jsonb),coalesce((payload->>'needs_verdict')::boolean,false),title_value) returning id into new_id;
    if payload ? 'rich_body' then update fauxlore.wall_posts set rich_body=payload->'rich_body' where id=new_id; end if;
    if coalesce((payload->>'needs_verdict')::boolean,false) and actor.role<>'admin' then
      insert into fauxlore.notifications(account_id,kind,title,message) select id,'wall_verdict_request','Пост ожидает вердикта','Пост №'||new_id||' от государства требует вердикта администратора.' from fauxlore.accounts where role='admin';
    end if;
    return jsonb_build_object('id',new_id);
  elsif action='comment' then
    pid:=(payload->>'post_id')::bigint; body_value:=btrim(coalesce(payload->>'body',''));
    if length(body_value) not between 1 and 3000 then raise sqlstate '22023' using message='Комментарий должен содержать от 1 до 3000 символов'; end if;
    if not exists(select 1 from fauxlore.wall_posts where id=pid) then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    insert into fauxlore.wall_comments(post_id,account_id,body) values(pid,actor.id,body_value) returning id into new_id;
    return jsonb_build_object('id',new_id);
  elsif action='react' then
    pid:=(payload->>'post_id')::bigint;
    if payload->>'reaction' not in ('like','dislike') then raise sqlstate '22023' using message='Неизвестная реакция'; end if;
    if not exists(select 1 from fauxlore.wall_posts where id=pid) then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    if exists(select 1 from fauxlore.wall_reactions where post_id=pid and account_id=actor.id and reaction=payload->>'reaction') then
      delete from fauxlore.wall_reactions where post_id=pid and account_id=actor.id;
    else insert into fauxlore.wall_reactions(post_id,account_id,reaction) values(pid,actor.id,payload->>'reaction') on conflict(post_id,account_id) do update set reaction=excluded.reaction; end if;
    return jsonb_build_object('ok',true);
  elsif action='react_comment' then
    cid:=(payload->>'comment_id')::bigint;
    if payload->>'reaction' not in ('like','dislike') then raise sqlstate '22023' using message='Неизвестная реакция'; end if;
    if not exists(select 1 from fauxlore.wall_comments where id=cid) then raise sqlstate 'P0002' using message='Комментарий не найден'; end if;
    if exists(select 1 from fauxlore.wall_comment_reactions where comment_id=cid and account_id=actor.id and reaction=payload->>'reaction') then
      delete from fauxlore.wall_comment_reactions where comment_id=cid and account_id=actor.id;
    else
      insert into fauxlore.wall_comment_reactions(comment_id,account_id,reaction) values(cid,actor.id,payload->>'reaction')
      on conflict(comment_id,account_id) do update set reaction=excluded.reaction;
    end if;
    return jsonb_build_object('ok',true);
  elsif action='verdict' then
    if actor.role<>'admin' and (not fauxlore.judge_can_review(actor.id,nullif(payload->>'state_id','')::integer) or not exists(select 1 from fauxlore.wall_posts p join fauxlore.judge_assignments j on j.player_id=p.account_id where p.id=nullif(payload->>'post_id','')::bigint and j.judge_id=actor.id and p.account_id<>actor.id)) then raise sqlstate '42501' using message='Нет доступа к вердикту'; end if;
    pid:=(payload->>'post_id')::bigint; verdict_state:=(payload->>'state_id')::integer;body_value:=btrim(coalesce(payload->>'body',''));
    expense_g:=coalesce((payload->>'treasury_expense')::integer,0);expense_op:=coalesce((payload->>'prestige_expense')::integer,0);
    if length(body_value) not between 1 and 10000 or expense_g<0 or expense_op<0 or verdict_state is null then raise sqlstate '22023' using message='Проверьте вердикт и расходы'; end if;
    perform 1 from fauxlore.wall_posts where id=pid for update;
    if not found then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    if not exists(select 1 from fauxlore.state_profiles where state_id=verdict_state) then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
    insert into fauxlore.wall_verdicts(post_id,admin_account_id,state_id,body,treasury_expense,prestige_expense) values(pid,actor.id,verdict_state,body_value,expense_g,expense_op);
    if expense_g>0 then
      update fauxlore.state_treasuries set balance=balance-expense_g where state_id=verdict_state and estate='Корона' and balance>=expense_g;
      if not found then raise sqlstate '22023' using message='Недостаточно средств в Казне'; end if;
      update fauxlore.state_profiles set treasury=treasury-expense_g where state_id=verdict_state;
    end if;
    if expense_op>0 then
      update fauxlore.state_profiles set prestige=prestige-expense_op where state_id=verdict_state and prestige>=expense_op;
      if not found then raise sqlstate '22023' using message='Недостаточно ОП'; end if;
    end if;
    verdict_mods:=coalesce(payload->'modifiers','[]'::jsonb);
    if jsonb_typeof(verdict_mods)<>'array' or jsonb_array_length(verdict_mods)>10 then raise sqlstate '22023' using message='Допустимо не более десяти модификаторов'; end if;
    for item in select value from jsonb_array_elements(verdict_mods) value loop
      effect_payload:=item||jsonb_build_object('state_id',verdict_state,'target_kind',case when item->>'province_id' is null then 'state' else 'province' end);
      if item ? 'instant_effect' then
        perform public.instant_modifier_api(item||jsonb_build_object('effect',item->>'instant_effect','state_id',verdict_state));
      elsif item ? 'resource' then
        perform fauxlore.admin_modifiers_api('resource_assign',item||jsonb_build_object('state_id',verdict_state));
      else
        perform fauxlore.admin_modifiers_api('assign',effect_payload);
      end if;
    end loop;
    insert into fauxlore.notifications(account_id,kind,title,message) select account_id,'wall_verdict','Вердикт на пост','Администратор вынес вердикт по посту №'||pid||'.' from fauxlore.account_states where layer='states' and state_id=verdict_state;
    return jsonb_build_object('post_id',pid,'state_id',verdict_state);
  end if;
  raise sqlstate '22023' using message='Неизвестное действие Стены';
end $_$;
