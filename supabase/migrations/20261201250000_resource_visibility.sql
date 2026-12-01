-- Видимость ресурсов: игрок видит ячейки только в своих и оккупированных провинциях.
create or replace function fauxlore.map_payload()
returns jsonb language plpgsql stable security definer set search_path='' as $function$
declare
  result jsonb := fauxlore.map_payload_unfiltered();
  account_row fauxlore.accounts;
  allowed_states integer[] := '{}'::integer[];
  is_admin boolean := false;
  provinces jsonb;
  categories jsonb;
begin
  if auth.uid() is not null then
    select * into account_row from fauxlore.accounts where auth_user_id=auth.uid();
    if account_row.role = 'admin' then
      is_admin:=true;
      select coalesce(array_agg(id), '{}'::integer[]) into allowed_states
      from fauxlore.map_categories where layer='states';
    else
      select coalesce(array_agg(state_id), '{}'::integer[]) into allowed_states
      from fauxlore.account_states where account_id=account_row.id;
    end if;
  end if;

  select coalesce(jsonb_agg(
    case when province->'layers'->'states' is null
      or (province->'layers'->'states'->>'id')::integer = any(allowed_states)
      then province
      else jsonb_set(province, '{layers,states}',
        coalesce(province->'layers'->'states','{}'::jsonb)
          - 'crime' - 'corruption' - 'estate_tax_rates', true)
    end
    - case when exists (
      select 1 from fauxlore.map_categories state
      where state.layer='states' and state.id=any(allowed_states)
        and lower(state.name)=lower(province->>'occupation')
    ) then '__none__' else 'occupation_estate_tax_rates' end
    - case when exists (
      select 1 from fauxlore.map_categories state
      where state.layer='states' and state.id=any(allowed_states)
        and lower(state.name)=lower(province->>'occupation')
    ) then '__none__' else 'occupation_crime' end
    - case when exists (
      select 1 from fauxlore.map_categories state
      where state.layer='states' and state.id=any(allowed_states)
        and lower(state.name)=lower(province->>'occupation')
    ) then '__none__' else 'occupation_corruption' end
    order by (province->>'id')::integer), '[]'::jsonb)
    into provinces from jsonb_array_elements(result->'provinces') province;

  select coalesce(jsonb_agg(
    case when (category->>'id')::integer = any(allowed_states)
      or category->>'layer'<>'states' then category
      else category - 'crime' - 'corruption' - 'estate_tax_rates' end
    order by category->>'layer', (category->>'id')::integer), '[]'::jsonb)
    into categories from jsonb_array_elements(result->'categories') category;

  select coalesce(jsonb_agg((select coalesce(jsonb_object_agg(field.key,field.value),'{}'::jsonb)
      from jsonb_each(province) field where field.key=any(array['id','kind','name','center','bbox','area','population','development','province_type','province_class','trade_status','control','occupation','terrain_type','relief','landform','soil','has_capital_marker','has_city_marker','layers','occupation_color','application_pending','race_assimilation_target_id','race_assimilation_turns','religion_assimilation_target_id','religion_assimilation_turns','occupation_estate_tax_rates','occupation_crime','occupation_corruption'])) order by (province->>'id')::integer),'[]'::jsonb)
    into provinces from jsonb_array_elements(provinces) province;

  -- Игрок не видит ресурсы нейтральных и чужих провинций; админ видит все.
  select coalesce(jsonb_agg(
    case when is_admin
      or (province->'layers'->'states'->>'id')::integer = any(allowed_states)
      or exists(select 1 from fauxlore.map_categories st
        where st.layer='states' and st.id=any(allowed_states)
          and lower(st.name)=lower(province->>'occupation'))
      then province
      else jsonb_set(province,'{layers}',coalesce(province->'layers','{}'::jsonb)-'resources')
    end
    order by (province->>'id')::integer),'[]'::jsonb)
    into provinces from jsonb_array_elements(provinces) province;

  return (jsonb_set(jsonb_set(result,'{provinces}',provinces),'{categories}',categories) || jsonb_build_object('resource_slots',coalesce((
    select jsonb_object_agg(s.province_id::text,s.slots)
    from (
      select s.province_id,jsonb_agg(c.name order by s.slot) slots
      from fauxlore.province_resources_slot s
      join fauxlore.provinces p on p.id=s.province_id
      join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
      where p.kind='land' and (is_admin
        or exists(select 1 from fauxlore.province_values ov where ov.province_id=p.id and ov.layer='states' and ov.category_id=any(allowed_states))
        or exists(select 1 from fauxlore.map_categories st where st.layer='states' and st.id=any(allowed_states) and lower(st.name)=lower(p.occupation)))
      group by s.province_id
    ) s
  ),'{}'::jsonb))) - 'economy_config';
end
$function$;
notify pgrst,'reload schema';
