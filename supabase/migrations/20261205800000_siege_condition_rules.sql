begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Отравить источники воды' then
      update fauxlore.siege_campaigns$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Отравить источники воды' then
      if not exists(select 1 from fauxlore.province_values pv join fauxlore.map_categories mc on mc.id=pv.category_id
        where pv.province_id=campaign.province_id and mc.layer='river' and mc.name='Река') then
        raise sqlstate '22023' using message='Для отравления воды нужна река'; end if;
      update fauxlore.siege_campaigns$new$);
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      action_roll:=1+floor(random()*100)::integer;$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Зажечь стены' then
      if campaign.fort_level>2 then raise sqlstate '22023' using message='Поджог доступен для форта и крепостей 1–2 уровня'; end if;
      action_roll:=1+floor(random()*100)::integer;$new$);
  fn:=replace(fn,$old$    elsif body->>'side'='attacker' and body->>'action'='Ограбить местных' then
      action_roll:=1+floor(random()*15)::integer;$old$,
    $new$    elsif body->>'side'='attacker' and body->>'action'='Ограбить местных' then
      if campaign.burned then raise sqlstate '22023' using message='После выжигания окрестностей грабёж невозможен'; end if;
      if campaign.loot_count>=2 then raise sqlstate '22023' using message='Грабёж уже использован дважды'; end if;
      action_roll:=1+floor(random()*15)::integer;$new$);
  fn:=replace(fn,'update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer)),updated_at=now() where id=siege_id_value;',
    'update fauxlore.siege_campaigns set attack_supply=least(100,attack_supply+action_roll),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*3)::integer)),loot_count=loot_count+1,updated_at=now() where id=siege_id_value;');
  fn:=replace(fn,'update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),updated_at=now() where id=siege_id_value;',
    'update fauxlore.siege_campaigns set defense_supply=greatest(0,defense_supply-3),attack_supply=greatest(0,attack_supply-1),
        attack_morale=greatest(0,attack_morale-(1+floor(random()*10)::integer)),burned=true,updated_at=now() where id=siege_id_value;');
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'roll_value:=1+floor(random()*100)::integer;','defense_power:=coalesce(defense_power,0)+campaign.defender_engines*200;
  roll_value:=1+floor(random()*100)::integer;');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
