-- 2026.12.11: реестр персонажей государства.
-- Родственники текущего правителя собираются связным графом (родители, дети,
-- братья/сёстры, супруги и их родня) независимо от государства персонажа.
-- Остальные персонажи государства возвращаются отдельно с флагом
-- related_to_ruler=false и пометкой «Не родственник правителя».

create or replace function fauxlore.state_characters_payload(target_state_id integer) returns jsonb
 language sql security definer set search_path to ''
as $function$
  with recursive ruler as (
    select ch.* from fauxlore.state_characters ch
    where ch.state_id=target_state_id and (ch.is_current_ruler or not exists(
      select 1 from fauxlore.state_characters active where active.state_id=target_state_id and active.is_current_ruler))
    order by ch.is_current_ruler desc,ch.id desc limit 1
  ), kin(id) as (
    select id from ruler
    union
    select x.id
    from kin k
    cross join lateral (
      select c.id from fauxlore.state_characters c where c.father_id=k.id or c.mother_id=k.id
      union all
      select c.father_id from fauxlore.state_characters c where c.id=k.id and c.father_id is not null
      union all
      select c.mother_id from fauxlore.state_characters c where c.id=k.id and c.mother_id is not null
      union all
      select m.character_a_id from fauxlore.state_marriages m where m.character_b_id=k.id
      union all
      select m.character_b_id from fauxlore.state_marriages m where m.character_a_id=k.id
    ) x
  ), related as (
    select ch.*,true related_to_ruler,
      case
        when ch.id=(select id from ruler) then case when ch.is_current_ruler then 'Правитель' else 'Бывший правитель' end
        when exists(select 1 from fauxlore.state_marriages m where m.ended_at_turn is null and
          ((m.character_a_id=ch.id and m.character_b_id=(select id from ruler)) or (m.character_b_id=ch.id and m.character_a_id=(select id from ruler))))
          then case when ch.gender='Женский' then 'Супруга' else 'Супруг' end
        when exists(select 1 from fauxlore.state_marriages m where m.ended_at_turn is not null and
          ((m.character_a_id=ch.id and m.character_b_id=(select id from ruler)) or (m.character_b_id=ch.id and m.character_a_id=(select id from ruler))))
          then case when ch.gender='Женский' then 'Бывшая супруга' else 'Бывший супруг' end
        when ch.id in ((select father_id from ruler),(select mother_id from ruler)) then 'Родитель'
        when (select id from ruler) in (ch.father_id,ch.mother_id) then 'Ребёнок'
        when exists(select 1 from fauxlore.state_characters rr where rr.id=(select id from ruler)
          and ((rr.father_id is not null and rr.father_id in (ch.father_id,ch.mother_id)) or (rr.mother_id is not null and rr.mother_id in (ch.father_id,ch.mother_id))))
          then 'Брат/сестра'
        else 'Родственник' end relationship
    from fauxlore.state_characters ch where ch.id in (select id from kin)
  ), others as (
    select ch.*,false related_to_ruler,'Не родственник правителя'::text relationship
    from fauxlore.state_characters ch
    where ch.state_id=target_state_id and ch.id not in (select id from kin)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',r.id,'name',r.name,'surname',r.surname,'gender',r.gender,'title',r.title,'age',r.age,
    'race_id',r.race_id,'religion_id',r.religion_id,
    'race',(select c.name from fauxlore.map_categories c where c.layer='races' and c.id=r.race_id),
    'religion',(select c.name from fauxlore.map_categories c where c.layer='religions' and c.id=r.religion_id),
    'alive',r.alive,'legitimacy',r.legitimacy,'is_current_ruler',r.is_current_ruler,'is_regent',r.is_regent,
    'relationship',r.relationship,'related_to_ruler',r.related_to_ruler,'in_state',r.state_id=target_state_id,
    'state_name',(select c.name from fauxlore.map_categories c where c.layer='states' and c.id=r.state_id)
  ) order by r.related_to_ruler desc,r.is_current_ruler desc,r.is_regent desc,r.age desc,r.id),'[]'::jsonb)
  from (select * from related union all select * from others) r
$function$;

notify pgrst,'reload schema';
