begin;
create or replace function fauxlore.siege_defender_engines_api(path text,method text,body jsonb,request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; campaign fauxlore.siege_campaigns; siege_id_value bigint; qty integer;
begin
  if path !~ '^admin/sieges/[0-9]+/engines$' or method<>'POST' then raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  if actor.id is null or actor.role<>'admin' then raise sqlstate '42501' using message='Только судья'; end if;
  siege_id_value:=split_part(path,'/',3)::bigint;
  select * into campaign from fauxlore.siege_campaigns where id=siege_id_value for update;
  if not found then raise sqlstate 'P0002' using message='Осада не найдена'; end if;
  qty:=greatest(0,coalesce((body->>'quantity')::integer,0));
  update fauxlore.siege_campaigns set defender_engines=qty,updated_at=now() where id=siege_id_value;
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'engines','Орудия защиты: '||qty,jsonb_build_object('quantity',qty));
  return fauxlore.siege_snapshot(siege_id_value);
end $fn$;
revoke all on function fauxlore.siege_defender_engines_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.siege_defender_engines_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,'''assault_stage'',c.assault_stage,','''assault_stage'',c.assault_stage,''defender_engines'',c.defender_engines,');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^my/sieges/[0-9]+/assault-step$' then return fauxlore.siege_assault_step_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^my/sieges/[0-9]+/assault-step$' then return fauxlore.siege_assault_step_api(path,method,body,request_id);
  elsif path ~ '^admin/sieges/[0-9]+/engines$' then return fauxlore.siege_defender_engines_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
