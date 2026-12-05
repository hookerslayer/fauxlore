begin;
create or replace function fauxlore.unit_siege_power(unit_name text)
returns numeric language sql immutable set search_path='' as $fn$
  select case unit_name
    when 'Копейщик' then 2 when 'Лучник' then 3 when 'Арбалетчик' then 4
    when 'Пищальник' then 5 when 'Пикинёр' then 3 when 'Тяжелый пехотинец' then 4
    when 'Тяжёлый пехотинец' then 4 when 'Лёгкий всадник' then 2 when 'Легкий всадник' then 2
    when 'Конный лучник' then 3 when 'Жандарм' then 5
    when 'Чистокровный маг' then 40 when 'Чаромаг' then 20
    when 'Требушет' then 200 when 'Аркбаллиста' then 150 when 'Кулеврина' then 200
    when 'Лафетное орудие' then 300 when 'Бомбарда' then 500
    else 1 end
$fn$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$select coalesce(sum(u.quantity),0) into attack_power from fauxlore.military_formations f
    join fauxlore.military_formation_units u on u.formation_id=f.id
    where f.id=any(campaign.attacker_formation_ids) and f.active;$old$,
    $new$select coalesce(sum(u.quantity*fauxlore.unit_siege_power(c.name)),0) into attack_power
    from fauxlore.military_formations f
    join fauxlore.military_formation_units u on u.formation_id=f.id
    join fauxlore.military_unit_catalog c on c.id=u.unit_id
    where f.id=any(campaign.attacker_formation_ids) and f.active;$new$);
  fn:=replace(fn,$old$select coalesce(sum((x->>'quantity')::numeric),0) into defense_power
    from jsonb_array_elements(campaign.defender_units) x;$old$,
    $new$select coalesce(sum((x->>'quantity')::numeric*fauxlore.unit_siege_power(c.name)),0)*1.2 into defense_power
    from jsonb_array_elements(campaign.defender_units) x
    left join fauxlore.military_unit_catalog c on c.id=coalesce((x->>'unit_id')::bigint,0);$new$);
  fn:=replace(fn,$old$if defense_power=0 then select coalesce(sum(quantity),0) into defense_power from fauxlore.garrison_units where province_id=campaign.province_id; end if;$old$,
    $new$if defense_power=0 then
      select coalesce(sum(u.quantity*fauxlore.unit_siege_power(c.name)),0)*1.2 into defense_power
      from fauxlore.garrison_units u join fauxlore.military_unit_catalog c on c.id=u.unit_id
      where u.province_id=campaign.province_id;
    end if;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
