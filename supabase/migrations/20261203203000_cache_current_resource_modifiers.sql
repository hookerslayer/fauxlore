-- Cache current resource modifier rows per state and data revision.
-- The cache is internal and invalidated whenever map/data revisions change.
create table if not exists fauxlore.state_resource_modifier_cache(
  state_id integer primary key,
  revision text not null,
  rows jsonb not null,
  updated_at timestamptz not null default now()
);
alter table fauxlore.state_resource_modifier_cache enable row level security;
revoke all on fauxlore.state_resource_modifier_cache from public,anon,authenticated;

create or replace function fauxlore.state_resource_modifier_rows(target_state integer)
returns jsonb language plpgsql volatile security definer set search_path='' as $fn$
declare
  current_revision text;
  cached jsonb;
  computed jsonb;
begin
  select coalesce((select value_json#>>'{}' from fauxlore._settings where key='data_revision'),'')||':'||
         coalesce((select value_json#>>'{}' from fauxlore._settings where key='live_revision'),'')
    into current_revision;

  select rows into cached
  from fauxlore.state_resource_modifier_cache
  where state_id=target_state and revision=current_revision;
  if cached is not null then return cached; end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'source_kind','resource','source',b.resource_name,'key',e.modifier_key,'effect',e.effect,
    'value',e.value,'unit',e.unit,'scope',e.scope,'condition','','status','Активен',
    'duration',case b.status when 'deficit' then 'Пока дефицит' else 'Пока профицит' end,
    'target_province_id',null::integer,'target_trade_zone_id',null::integer)
    order by b.resource_name,e.sort_order),'[]'::jsonb)
    into computed
  from fauxlore.state_resource_balances(target_state) b
  join fauxlore.resource_balance_effects e on e.resource_name=b.resource_name and e.status=b.status
  left join fauxlore.state_profiles sp on sp.state_id=target_state
  left join fauxlore.map_categories rel on rel.layer='religions' and rel.id=sp.official_religion_id
  where e.exclude_religion is null or coalesce(rel.name,'')<>e.exclude_religion;

  insert into fauxlore.state_resource_modifier_cache(state_id,revision,rows,updated_at)
  values(target_state,current_revision,computed,now())
  on conflict(state_id) do update
    set revision=excluded.revision,rows=excluded.rows,updated_at=excluded.updated_at;
  return computed;
end $fn$;
revoke all on function fauxlore.state_resource_modifier_rows(integer) from public,anon,authenticated;

notify pgrst,'reload schema';
