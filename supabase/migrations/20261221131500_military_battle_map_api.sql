-- Компактный read-only слой для значков боёв на карте.
begin;

create or replace function public.military_battle_map_api()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor fauxlore.accounts;
  v_year integer;
  v_turn integer;
  v_battles jsonb;
begin
  begin
    actor:=fauxlore.current_account();
  exception when sqlstate '28000' or sqlstate '42501' then
    return jsonb_build_object('battles','[]'::jsonb,'calendar',null);
  end;
  if actor.id is null then return jsonb_build_object('battles','[]'::jsonb); end if;
  select year,turn into v_year,v_turn from fauxlore.game_calendar where singleton;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',b.id,'province_id',b.province_id,'province_name',p.name,
    'domain',b.domain,'status',b.status,'year',b.year,'turn',b.turn,
    'resolved_year',b.resolved_year,'resolved_turn',b.resolved_turn,
    'attacker_state_id',b.attacker_state_id,'attacker_state_name',att.name,'attacker_color',att.color,
    'defender_state_id',b.defender_state_id,'defender_state_name',def.name,'defender_color',def.color,
    'winner_state_id',b.winner_state_id,
    'winner_side',case when b.winner_state_id=b.attacker_state_id then 'attacker'
      when b.winner_state_id=b.defender_state_id then 'defender' else null end,
    'participant_formation_ids',coalesce((
      select jsonb_agg(bp.formation_id order by bp.formation_id)
      from fauxlore.military_battle_participants bp
      where bp.battle_id=b.id and not bp.passenger and bp.side in ('attacker','defender')
    ),'[]'::jsonb)
  ) order by case b.status when 'pending' then 0 when 'needs_admin' then 1 else 2 end,b.id desc),'[]'::jsonb)
  into v_battles
  from fauxlore.military_battles b
  join fauxlore.provinces p on p.id=b.province_id
  left join fauxlore.map_categories att on att.layer='states' and att.id=b.attacker_state_id
  left join fauxlore.map_categories def on def.layer='states' and def.id=b.defender_state_id
  where (
      b.status in ('pending','needs_admin')
      or (b.status='resolved' and (
        (b.resolved_year=v_year-1 and b.resolved_turn=v_turn-1)
        or (b.resolved_year=v_year and b.resolved_turn=v_turn)
      ))
    )
    and (
      actor.role='admin'
      or exists(
        select 1 from fauxlore.account_states ast
        where ast.account_id=actor.id and ast.state_id in (b.attacker_state_id,b.defender_state_id)
      )
    );
  return jsonb_build_object('battles',v_battles,
    'calendar',jsonb_build_object('year',v_year,'turn',v_turn));
end $$;
revoke all on function public.military_battle_map_api() from public,anon;
grant execute on function public.military_battle_map_api() to authenticated;

notify pgrst,'reload schema';
commit;
