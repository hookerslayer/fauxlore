-- 2026.12.10: ускорение хода, часть 3. Содержание гарнизонов и портов:
-- расчёт без записи, пакетные обновления и одна перезапись отчёта вместо
-- повторной перезаписи всего отчёта по каждому государству.

create or replace function fauxlore.charge_port_upkeep_before_turn() returns trigger
 language plpgsql security definer set search_path to ''
as $function$
declare r record; expense numeric; ids integer[]:='{}'; expenses numeric[]:='{}';
  closing numeric; tax jsonb; patches jsonb:='{}'; i integer;
begin
  if (new.year,new.turn)=(old.year,old.turn) then return new; end if;
  for r in select state_id from fauxlore.state_profiles order by state_id loop
    expense:=fauxlore.port_upkeep(r.state_id);
    if coalesce(expense,0)<=0 then continue; end if;
    if not exists(select 1 from fauxlore.state_treasuries where state_id=r.state_id and estate='Корона') then
      raise exception 'Missing crown treasury for port upkeep';
    end if;
    ids:=ids||r.state_id; expenses:=expenses||expense;
  end loop;
  if cardinality(ids)=0 then return new; end if;
  update fauxlore.state_treasuries t set balance=t.balance-x.expense,updated_at=now()
    from unnest(ids,expenses) as x(id,expense)
   where t.state_id=x.id and t.estate='Корона';
  insert into fauxlore.state_budget_ledger(state_id,estate,year,turn,kind,cash_delta,debt_delta,details)
    select x.id,'Корона',old.year,old.turn,'port_upkeep',-x.expense,0,'{}'::jsonb
    from unnest(ids,expenses) as x(id,expense);
  update fauxlore.state_profiles sp
     set treasury=(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=sp.state_id)
   where sp.state_id=any(ids);
  for i in 1..cardinality(ids) loop
    select coalesce(sum(balance),0) into closing from fauxlore.state_treasuries where state_id=ids[i];
    select jsonb_object_agg(estate,balance) into tax from fauxlore.state_treasuries where state_id=ids[i];
    patches:=patches||jsonb_build_object(ids[i],jsonb_build_object('port_upkeep',expenses[i],
      'closing_treasury',closing,'tax_buckets',coalesce(tax,'{}'::jsonb)));
  end loop;
  update fauxlore.turn_economy_reports rep
     set report=(select jsonb_agg(case when patches ? (e.value->>'id') then e.value||(patches->(e.value->>'id')) else e.value end order by e.ord)
                 from jsonb_array_elements(rep.report) with ordinality e(value,ord))
   where rep.year=old.year and rep.turn=old.turn;
  return new;
end
$function$;

create or replace function fauxlore.charge_garrison_before_turn() returns trigger
 language plpgsql security definer set search_path to ''
as $function$
declare state_row record; site jsonb; sites jsonb; troop_cost numeric; total_cost numeric; fort_cost numeric;
  payer_row record; payers jsonb; closing numeric; tax jsonb; patches jsonb:='{}';
  s_ids integer[]:='{}'; s_troop numeric[]:='{}'; s_fort numeric[]:='{}'; s_payers jsonb[]:='{}';
  p_states integer[]:='{}'; p_payers text[]:='{}'; p_amounts numeric[]:='{}';
  i integer;
begin
  if new.year=old.year and new.turn=old.turn then return new; end if;
  for state_row in select state_id from fauxlore.state_profiles order by state_id loop
    select jsonb_agg(jsonb_build_object('sponsor',g.sponsor_estate,
        'cost',fauxlore.garrison_site_upkeep(g.province_id),
        'troop',fauxlore.garrison_troop_upkeep(g.province_id)))
      into sites
      from fauxlore.garrison_sites g where g.state_id=state_row.state_id;
    if sites is null then continue; end if;
    troop_cost:=0; total_cost:=0; payers:='{}'::jsonb;
    for site in select value from jsonb_array_elements(sites) loop
      total_cost:=total_cost+(site->>'cost')::numeric;
      troop_cost:=troop_cost+(site->>'troop')::numeric;
      payers:=jsonb_set(payers,array[site->>'sponsor'],
        to_jsonb(coalesce((payers->>(site->>'sponsor'))::numeric,0)+(site->>'cost')::numeric),true);
    end loop;
    fort_cost:=total_cost-troop_cost;
    if total_cost<=0 then continue; end if;
    for payer_row in select key,value from jsonb_each(payers) where (value)::text::numeric>0 loop
      if not exists(select 1 from fauxlore.state_treasuries where state_id=state_row.state_id and estate=payer_row.key) then
        raise exception 'Missing treasury for garrison sponsor %',payer_row.key;
      end if;
      p_states:=p_states||state_row.state_id; p_payers:=p_payers||payer_row.key;
      p_amounts:=p_amounts||(payer_row.value)::text::numeric;
    end loop;
    s_ids:=s_ids||state_row.state_id; s_troop:=s_troop||troop_cost; s_fort:=s_fort||fort_cost;
    s_payers:=s_payers||payers;
  end loop;
  if cardinality(s_ids)=0 then return new; end if;
  update fauxlore.state_treasuries t set balance=t.balance-x.amount,updated_at=now()
    from unnest(p_states,p_payers,p_amounts) as x(id,payer,amount)
   where t.state_id=x.id and t.estate=x.payer;
  insert into fauxlore.garrison_charges(state_id,year,turn,troops,fortifications,payers)
    select x.id,old.year,old.turn,x.troop,x.fort,x.payers
    from unnest(s_ids,s_troop,s_fort,s_payers) as x(id,troop,fort,payers);
  update fauxlore.state_profiles sp
     set treasury=(select coalesce(sum(t.balance),0) from fauxlore.state_treasuries t where t.state_id=sp.state_id)
   where sp.state_id=any(s_ids);
  for i in 1..cardinality(s_ids) loop
    select coalesce(sum(balance),0) into closing from fauxlore.state_treasuries where state_id=s_ids[i];
    select jsonb_object_agg(estate,balance) into tax from fauxlore.state_treasuries where state_id=s_ids[i];
    patches:=patches||jsonb_build_object(s_ids[i],jsonb_build_object(
      'troop',s_troop[i],'fort',s_fort[i],'total',s_troop[i]+s_fort[i],'payers',s_payers[i],
      'closing',closing,'tax',coalesce(tax,'{}'::jsonb)));
  end loop;
  update fauxlore.turn_economy_reports r
     set report=(select jsonb_agg(case
         when patches ? (e.value->>'id') then e.value||jsonb_build_object(
           'garrison_upkeep',(patches->(e.value->>'id')->>'troop')::numeric,
           'fortification_upkeep',(patches->(e.value->>'id')->>'fort')::numeric,
           'garrison_payers',patches->(e.value->>'id')->'payers',
           'army_upkeep',coalesce((e.value->>'army_upkeep')::numeric,0)+(patches->(e.value->>'id')->>'total')::numeric,
           'army_upkeep_paid',coalesce((e.value->>'army_upkeep_paid')::numeric,0)+(patches->(e.value->>'id')->>'total')::numeric,
           'closing_treasury',(patches->(e.value->>'id')->>'closing')::numeric,
           'tax_buckets',patches->(e.value->>'id')->'tax')
         else e.value end order by e.ord)
       from jsonb_array_elements(r.report) with ordinality e(value,ord))
   where r.year=old.year and r.turn=old.turn;
  return new;
end
$function$;

notify pgrst,'reload schema';
