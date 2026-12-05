begin;
create or replace function fauxlore.state_tax_forecast(target_state integer)
returns table(estate text,amount numeric)
language sql stable security definer set search_path='' as $fn$
  with cfg as (select config from fauxlore.economy_parameters where singleton=true),
  profile as (
    select sp.state_id,
      fauxlore.effective_social_rate(sp.state_id,'crime',coalesce(sp.crime,.2)) crime,
      fauxlore.effective_social_rate(sp.state_id,'corruption',coalesce(sp.corruption,.2)) corruption
    from fauxlore.state_profiles sp where sp.state_id=target_state
  ),
  controlled as (
    select p.id,
      case
        when ov.category_id=target_state and (p.occupation is null or lower(p.occupation)=lower(target_name.name)) then 1::numeric
        when lower(p.occupation)=lower(target_name.name) then coalesce((cfg.config->>'occupationMultiplier')::numeric,.5)
        else 0::numeric
      end share
    from fauxlore.provinces p
    join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
    left join fauxlore.map_categories target_name on target_name.layer='states' and target_name.id=target_state
    cross join cfg
    where p.kind='land'
  ),
  lines as (
    select g.estate,g.gross,c.id province_id
    from controlled c
    cross join cfg
    cross join lateral fauxlore.province_estate_gross_tax(c.id,target_state,c.share,cfg.config) g
    where c.share>0
  )
  select l.estate,
    coalesce(sum(floor((fauxlore.state_tax_breakdown(l.gross,p.crime,p.corruption,cfg.config)->>'net')::numeric
      *fauxlore.effective_province_tax_efficiency(target_state,l.province_id)
      *greatest(0,least(100,fauxlore.effective_province_control(l.province_id,target_state)))::numeric/100)),0)::numeric amount
  from lines l cross join profile p cross join cfg
  group by l.estate
$fn$;
revoke all on function fauxlore.state_tax_forecast(integer) from public,anon,authenticated;

create or replace function fauxlore.state_tax_forecast_api(path text, method text, body jsonb, request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare actor fauxlore.accounts; target_state integer;
begin
  if path !~ '^(my|admin)/states/[0-9]+/tax-forecast$' or method<>'GET' or body<>'{}'::jsonb then
    raise sqlstate 'P0002' using message='Метод API не найден'; end if;
  actor:=fauxlore.current_account();
  target_state:=split_part(path,'/',3)::integer;
  if split_part(path,'/',1)='admin' and actor.role<>'admin' then raise sqlstate '42501' using message='Доступ запрещён'; end if;
  if actor.role<>'admin' and not exists(select 1 from fauxlore.account_states
    where account_id=actor.id and layer='states' and state_id=target_state) then
    raise sqlstate '42501' using message='Доступ запрещён'; end if;
  return jsonb_build_object('state_id',target_state,'estates',coalesce((
    select jsonb_agg(jsonb_build_object('estate',t.estate,'amount',t.amount) order by t.estate)
    from fauxlore.state_tax_forecast(target_state) t),'[]'::jsonb));
end $fn$;
revoke all on function fauxlore.state_tax_forecast_api(text,text,jsonb,uuid) from public,anon,authenticated;
grant execute on function fauxlore.state_tax_forecast_api(text,text,jsonb,uuid) to authenticated;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('public.fauxlore_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);$old$,
    $new$elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/tax-forecast$' then return fauxlore.state_tax_forecast_api(path,method,body,request_id);$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
