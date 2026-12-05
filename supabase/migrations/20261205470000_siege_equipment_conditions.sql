begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$    select c.prestige,c.gold into cost_prestige,cost_gold from fauxlore.siege_action_cost(body->>'action',campaign.fort_level) c;$old$,
    $new$    if body->>'side'='attacker' and body->>'action'='Выбить ворота'
        and not exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind='ram' and e.quantity>0) then
      raise sqlstate '22023' using message='Для выбивания ворот нужен таран';
    end if;
    select c.prestige,c.gold into cost_prestige,cost_gold from fauxlore.siege_action_cost(body->>'action',campaign.fort_level) c;$new$);
  execute fn;
end $patch$;

do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_assault_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$  select coalesce(sum(u.quantity*fauxlore.unit_siege_power(c.name)),0) into attack_power$old$,
    $new$  if campaign.breaches=0 and not campaign.gates_broken
      and not exists(select 1 from fauxlore.siege_equipment e where e.siege_id=siege_id_value and e.kind='ladders' and e.quantity>0) then
    raise sqlstate '22023' using message='Для штурма через стены нужны лестницы';
  end if;
  select coalesce(sum(u.quantity*fauxlore.unit_siege_power(c.name)),0) into attack_power$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
