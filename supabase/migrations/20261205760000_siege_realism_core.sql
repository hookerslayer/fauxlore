begin;
create table if not exists fauxlore.siege_actions (
  id bigint generated always as identity primary key,
  siege_id bigint not null references fauxlore.siege_campaigns(id) on delete cascade,
  siege_year smallint not null,
  month_index smallint not null,
  side text not null check (side in ('attacker','defender')),
  action text not null,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamp with time zone not null default now()
);
alter table fauxlore.siege_actions enable row level security;
revoke all on fauxlore.siege_actions from public,anon,authenticated;

alter table fauxlore.siege_casualties add column if not exists unit_id bigint;
alter table fauxlore.siege_campaigns add column if not exists mage_disabled boolean not null default false;

create or replace function fauxlore.siege_apply_step_losses(target_siege bigint,target_stage integer)
returns void language plpgsql security definer set search_path='' as $fn$
declare c fauxlore.siege_campaigns; r record;
begin
  select * into c from fauxlore.siege_campaigns where id=target_siege;
  if not found then return; end if;
  for r in select side,unit_id,lost from fauxlore.siege_casualties where siege_id=target_siege and stage=target_stage and unit_id is not null loop
    if r.side='defender' then
      update fauxlore.garrison_units set quantity=greatest(0,quantity-r.lost) where province_id=c.province_id and unit_id=r.unit_id;
    else
      update fauxlore.military_formation_units u set quantity=greatest(0,u.quantity-r.lost)
        from fauxlore.military_formations f
        where u.formation_id=f.id and f.id=any(c.attacker_formation_ids) and u.unit_id=r.unit_id;
    end if;
  end loop;
end $fn$;
revoke all on function fauxlore.siege_apply_step_losses(bigint,integer) from public,anon,authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'select coalesce(sum(u.quantity*fauxlore.unit_siege_power(c.name)),0) into attack_power',
    'select coalesce(sum(u.quantity*case when c.domain=''siege'' or c.category in (''Артиллерия'',''Осада'') then 0 else fauxlore.unit_siege_power(c.name) end),0) into attack_power');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_step_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'select siege_id_value,stage_value,''attacker'',c.name,u.quantity,floor(u.quantity*loss_pct/100)',
    'select siege_id_value,stage_value,''attacker'',u.unit_id,c.name,u.quantity,floor(u.quantity*loss_pct/100)');
  fn:=replace(fn,'select siege_id_value,stage_value,''defender'',c.name,(x->>''quantity'')::integer,floor((x->>''quantity'')::numeric*loss_pct/100)',
    'select siege_id_value,stage_value,''defender'',(x->>''unit_id'')::bigint,c.name,(x->>''quantity'')::integer,floor((x->>''quantity'')::numeric*loss_pct/100)');
  fn:=replace(fn,$old$  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$old$,
    $new$  perform fauxlore.siege_apply_step_losses(siege_id_value,stage_value);
  insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
    values(siege_id_value,campaign.month_index,actor.role,'assault_step',$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,campaign.month_index,actor.role,body->>''side'',''Действие: ''||coalesce(body->>''action'',''—''),body);',
    'insert into fauxlore.siege_actions(siege_id,siege_year,month_index,side,action,payload)
      values(siege_id_value,campaign.siege_year,campaign.month_index,body->>''side'',body->>''action'',body);
    insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message,payload)
      values(siege_id_value,campaign.month_index,actor.role,body->>''side'',''Действие: ''||coalesce(body->>''action'',''—''),body);');
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Расплавить стену фаерболами' then$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Расплавить стену фаерболами' then
      if campaign.mage_disabled then raise sqlstate '22023' using message='Маги уже поражены магической болезнью'; end if;$new$);
  fn:=replace(fn,'insert ... ''fireball'',''Маги пострадали от магической болезни'');','update fauxlore.siege_campaigns set mage_disabled=true where id=siege_id_value;\n        insert into fauxlore.siege_log(siege_id,month_index,actor,kind,message) values(siege_id_value,campaign.month_index,actor.role,''fireball'',''Маги пострадали от магической болезни'');');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
