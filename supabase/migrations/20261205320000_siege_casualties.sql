begin;
create table if not exists fauxlore.siege_casualties (
  id bigint generated always as identity primary key,
  siege_id bigint not null references fauxlore.siege_campaigns(id) on delete cascade,
  side text not null check (side in ('attacker','defender')),
  unit_name text not null,
  quantity integer not null,
  lost integer not null,
  created_at timestamp with time zone not null default now()
);
alter table fauxlore.siege_casualties enable row level security;
revoke all on fauxlore.siege_casualties from public,anon,authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$loss:=greatest(5,least(30,round((case when success then 8 else 18 end)::numeric,2)));$old$,
    $new$loss:=greatest(5,least(30,round((case when success then 8 else 18 end)::numeric,2)));
  insert into fauxlore.siege_casualties(siege_id,side,unit_name,quantity,lost)
    select siege_id_value,'attacker',c.name,u.quantity,floor(u.quantity*loss/100)
    from fauxlore.military_formations f join fauxlore.military_formation_units u on u.formation_id=f.id
    join fauxlore.military_unit_catalog c on c.id=u.unit_id
    where f.id=any(campaign.attacker_formation_ids) and f.active;
  insert into fauxlore.siege_casualties(siege_id,side,unit_name,quantity,lost)
    select siege_id_value,'defender',c.name,(x->>'quantity')::integer,floor((x->>'quantity')::numeric*loss/100)
    from jsonb_array_elements(campaign.defender_units) x
    left join fauxlore.military_unit_catalog c on c.id=coalesce((x->>'unit_id')::bigint,0);$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_snapshot(bigint)'::regprocedure);
  fn:=replace(fn,$old$'log',coalesce((select jsonb_agg(to_jsonb(l) order by l.id) from fauxlore.siege_log l where l.siege_id=c.id),'[]'::jsonb))$old$,
    $new$'log',coalesce((select jsonb_agg(to_jsonb(l) order by l.id) from fauxlore.siege_log l where l.siege_id=c.id),'[]'::jsonb),
    'casualties',coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from fauxlore.siege_casualties x where x.siege_id=c.id),'[]'::jsonb))$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
