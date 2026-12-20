-- Не пытаться писать state_resource_modifier_cache из READ ONLY транзакции
-- projection snapshot builder: иначе map_payload_unfiltered/state_indicators падают
-- при смене data_revision, пока кэш не прогрет записывающей транзакцией.

create or replace function fauxlore.state_resource_modifier_rows(target_state integer)
returns jsonb language plpgsql volatile security definer set search_path to '' as $fn$
declare
  current_revision text;
  cached jsonb;
  computed jsonb;
begin
  if target_state is null then return '[]'::jsonb; end if;

  select coalesce((select value_json#>>'{}' from fauxlore._settings where key='data_revision'),'')||':'||
         coalesce((select value_json#>>'{}' from fauxlore._settings where key='live_revision'),'')
    into current_revision;

  select rows into cached
  from fauxlore.state_resource_modifier_cache
  where state_id=target_state and revision=current_revision;
  if cached is not null then return cached; end if;

  with consumption as (
    select c.resource_name, c.consumption
    from fauxlore.state_resource_consumption(target_state,true) c
  ),
  total as (
    select coalesce(sum(consumption),0)::numeric total from consumption
  ),
  scored as (
    select b.resource_name, b.status, e.modifier_key, e.effect, e.value, e.unit, e.scope, e.sort_order,
      case when b.status='deficit'
        then least(1, greatest(0, (0.5 - (b.amount + c.consumption) / nullif(c.consumption,0)) / 0.5))
        else least(1, greatest(0, ((b.amount + c.consumption) / nullif(c.consumption,0) - 1.5) / 0.5)) end as depth,
      case when c.consumption<=0 or total.total<=0 then 0
        else least(1, c.consumption / (0.05 * total.total)) end as relevance
    from fauxlore.state_resource_balances(target_state) b
    join consumption c on c.resource_name=b.resource_name
    join fauxlore.resource_balance_effects e on e.resource_name=b.resource_name and e.status=b.status
    left join fauxlore.state_profiles sp on sp.state_id=target_state
    left join fauxlore.map_categories rel on rel.layer='religions' and rel.id=sp.official_religion_id
    cross join total
    where e.exclude_religion is null or coalesce(rel.name,'')<>e.exclude_religion
  ),
  scaled as (
    select resource_name, status, modifier_key, effect, unit, scope, sort_order,
      case when unit in ('ур.','провинции','ОП/ход')
        then round(value*depth*relevance) else round(value*depth*relevance,6) end as scaled_value
    from scored
    where depth>0 and relevance>0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'source_kind','resource','source',resource_name,'key',modifier_key,'effect',effect,
    'value',scaled_value,'unit',unit,'scope',scope,'condition','','status','Активен',
    'duration',case status when 'deficit' then 'Пока дефицит' else 'Пока профицит' end,
    'target_province_id',null::integer,'target_trade_zone_id',null::integer)
    order by resource_name, sort_order), '[]'::jsonb)
  into computed
  from scaled
  where scaled_value<>0;

  if current_setting('transaction_read_only') <> 'on' then
    insert into fauxlore.state_resource_modifier_cache(state_id,revision,rows,updated_at)
    values(target_state,current_revision,computed,now())
    on conflict(state_id) do update
      set revision=excluded.revision,rows=excluded.rows,updated_at=excluded.updated_at;
  end if;
  return computed;
end $fn$;
