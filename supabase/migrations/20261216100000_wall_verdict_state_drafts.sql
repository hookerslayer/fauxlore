-- Вердикт по посту выносится государству автора поста; черновики вердикта.
begin;

create table if not exists fauxlore.wall_verdict_drafts(
  post_id bigint not null references fauxlore.wall_posts(id) on delete cascade,
  account_id bigint not null references fauxlore.accounts(id) on delete cascade,
  body text not null default '',
  treasury_expense integer not null default 0 check (treasury_expense >= 0),
  prestige_expense integer not null default 0 check (prestige_expense >= 0),
  modifiers jsonb not null default '[]'::jsonb check (jsonb_typeof(modifiers) = 'array'),
  updated_at timestamptz not null default now(),
  primary key (post_id, account_id)
);
alter table fauxlore.wall_verdict_drafts enable row level security;
revoke all on fauxlore.wall_verdict_drafts from public,anon,authenticated;

do $mig$
declare
  def text;
  old_text text;
  new_text text;
begin
  def := pg_get_functiondef('fauxlore.wall_api(text,jsonb)'::regprocedure);
  def := replace(def, E'\r\n', E'\n');
  if position('post_author bigint;' in def)>0 then return; end if;

  old_text := $d$declare actor fauxlore.accounts; sid integer; pid bigint; cid bigint; verdict_state integer;$d$;
  if position(old_text in def)=0 then raise exception 'wall_api declaration marker not found'; end if;
  def := replace(def, old_text, $d$declare actor fauxlore.accounts; sid integer; pid bigint; cid bigint; verdict_state integer; post_author bigint;$d$);

  old_text := $c$'can_verdict',case when actor.role='admin' then true else exists(select 1 from fauxlore.judge_assignments j where j.judge_id=actor.id and j.player_id=p.account_id and j.judge_id<>j.player_id and exists(select 1 from fauxlore.account_states current_state where current_state.account_id=p.account_id and fauxlore.judge_can_review(actor.id,current_state.state_id))) end$c$;
  new_text := $c$'can_verdict',case when p.state_id is null then false when actor.role='admin' then true else exists(select 1 from fauxlore.judge_assignments j where j.judge_id=actor.id and j.player_id=p.account_id and j.judge_id<>j.player_id) and fauxlore.judge_can_review(actor.id,p.state_id) end$c$;
  if position(old_text in def)=0 then raise exception 'wall_api can_verdict marker not found'; end if;
  def := replace(def, old_text, new_text);

  old_text := $s$'role',a.role,'state',coalesce(s.name,p.state_name),$s$;
  new_text := $s$'role',a.role,'state',coalesce(s.name,p.state_name),'state_id',p.state_id,$s$;
  if position(old_text in def)=0 then raise exception 'wall_api state marker not found'; end if;
  def := replace(def, old_text, new_text);

  old_text := $vold$elsif action='verdict' then
    if actor.role<>'admin' and (not fauxlore.judge_can_review(actor.id,nullif(payload->>'state_id','')::integer) or not exists(select 1 from fauxlore.wall_posts p join fauxlore.judge_assignments j on j.player_id=p.account_id where p.id=nullif(payload->>'post_id','')::bigint and j.judge_id=actor.id and p.account_id<>actor.id)) then raise sqlstate '42501' using message='Нет доступа к вердикту'; end if;
    pid:=(payload->>'post_id')::bigint; verdict_state:=(payload->>'state_id')::integer;body_value:=btrim(coalesce(payload->>'body',''));
    expense_g:=coalesce((payload->>'treasury_expense')::integer,0);expense_op:=coalesce((payload->>'prestige_expense')::integer,0);
    if length(body_value) not between 1 and 10000 or expense_g<0 or expense_op<0 or verdict_state is null then raise sqlstate '22023' using message='Проверьте вердикт и расходы'; end if;
    perform 1 from fauxlore.wall_posts where id=pid for update;
    if not found then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    if not exists(select 1 from fauxlore.state_profiles where state_id=verdict_state) then raise sqlstate 'P0002' using message='Государство не найдено'; end if;$vold$;
  new_text := $vnew$elsif action='verdict' then
    pid:=(payload->>'post_id')::bigint;
    select p.state_id, p.account_id into verdict_state, post_author
      from fauxlore.wall_posts p where p.id=pid for update;
    if not found then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    if verdict_state is null then raise sqlstate '22023' using message='У поста нет государства для вердикта'; end if;
    if actor.role<>'admin' and (not exists(select 1 from fauxlore.judge_assignments j where j.player_id=post_author and j.judge_id=actor.id and j.judge_id<>j.player_id) or not fauxlore.judge_can_review(actor.id,verdict_state)) then raise sqlstate '42501' using message='Нет доступа к вердикту'; end if;
    body_value:=btrim(coalesce(payload->>'body',''));
    expense_g:=coalesce((payload->>'treasury_expense')::integer,0);expense_op:=coalesce((payload->>'prestige_expense')::integer,0);
    if length(body_value) not between 1 and 10000 or expense_g<0 or expense_op<0 then raise sqlstate '22023' using message='Проверьте вердикт и расходы'; end if;
    if not exists(select 1 from fauxlore.state_profiles where state_id=verdict_state) then raise sqlstate 'P0002' using message='Государство не найдено'; end if;
    delete from fauxlore.wall_verdict_drafts where post_id=pid;$vnew$;
  if position(old_text in def)=0 then raise exception 'wall_api verdict block marker not found'; end if;
  def := replace(def, old_text, new_text);

  old_text := $r$    return jsonb_build_object('post_id',pid,'state_id',verdict_state);$r$;
  new_text := $rnew$return jsonb_build_object('post_id',pid,'state_id',verdict_state);
  elsif action in ('get_verdict_draft','save_verdict_draft') then
    pid:=(payload->>'post_id')::bigint;
    select p.state_id, p.account_id into verdict_state, post_author from fauxlore.wall_posts p where p.id=pid;
    if not found then raise sqlstate 'P0002' using message='Пост не найден'; end if;
    if actor.role<>'admin' and (verdict_state is null or not exists(select 1 from fauxlore.judge_assignments j where j.player_id=post_author and j.judge_id=actor.id and j.judge_id<>j.player_id) or not fauxlore.judge_can_review(actor.id,verdict_state)) then raise sqlstate '42501' using message='Нет доступа к вердикту'; end if;
    if action='get_verdict_draft' then
      return (select jsonb_build_object('body',d.body,'treasury_expense',d.treasury_expense,'prestige_expense',d.prestige_expense,'modifiers',d.modifiers,'updated_at',d.updated_at)
        from fauxlore.wall_verdict_drafts d where d.post_id=pid and d.account_id=actor.id);
    end if;
    if verdict_state is null then raise sqlstate '22023' using message='У поста нет государства для вердикта'; end if;
    if exists(select 1 from fauxlore.wall_verdicts where post_id=pid) then raise sqlstate '22023' using message='Вердикт уже вынесен'; end if;
    body_value:=coalesce(payload->>'body','');
    if length(body_value)>10000 then raise sqlstate '22023' using message='Текст вердикта не должен превышать 10000 символов'; end if;
    expense_g:=coalesce((payload->>'treasury_expense')::integer,0);expense_op:=coalesce((payload->>'prestige_expense')::integer,0);
    if expense_g<0 or expense_op<0 then raise sqlstate '22023' using message='Расходы не могут быть отрицательными'; end if;
    if jsonb_typeof(coalesce(payload->'modifiers','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(payload->'modifiers','[]'::jsonb))>10 or pg_column_size(coalesce(payload->'modifiers','[]'::jsonb))>100000 then
      raise sqlstate '22023' using message='Некорректный список модификаторов черновика'; end if;
    insert into fauxlore.wall_verdict_drafts(post_id,account_id,body,treasury_expense,prestige_expense,modifiers,updated_at)
      values(pid,actor.id,btrim(body_value),expense_g,expense_op,coalesce(payload->'modifiers','[]'::jsonb),now())
      on conflict(post_id,account_id) do update set body=excluded.body,treasury_expense=excluded.treasury_expense,prestige_expense=excluded.prestige_expense,modifiers=excluded.modifiers,updated_at=now();
    return jsonb_build_object('saved',true);$rnew$;
  if position(old_text in def)=0 then raise exception 'wall_api verdict return marker not found'; end if;
  def := replace(def, old_text, new_text);

  execute def;
end $mig$;

create or replace function fauxlore.wall_verdict_many(payload jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
begin
  -- Совместимость: вердикт всегда относится к государству автора поста.
  return fauxlore.wall_api('verdict', (payload - 'state_ids') - 'state_id');
end $$;

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-16','2026.12.16.2','Вердикт по посту и черновики',
  'Вердикт теперь всегда выносится государству, которое написало пост: выбирать государство вручную больше не нужно. В окне вердикта можно сохранить черновик — текст, расходы и добавленные модификаторы — и вернуться к нему позже; после публикации вердикта черновик удаляется. Поля модификатора больше не сдвигаются при поиске.',
  'mechanics'
where not exists(select 1 from fauxlore.changelog_entries where title='Вердикт по посту и черновики');

notify pgrst, 'reload schema';

commit;
