-- Государственно-ограниченный read-only слой для пометки замороженных
-- формирований во вкладке «Военное дело». Не является мировым срезом карты.
begin;

create or replace function public.military_battle_state_api(target_state integer)
returns jsonb
language plpgsql stable security definer set search_path=''
as $$
declare
  actor fauxlore.accounts;
begin
  actor:=fauxlore.current_account();
  if target_state is null then raise sqlstate '22023' using message='Не выбрано государство'; end if;
  if not exists(select 1 from fauxlore.state_profiles where state_id=target_state) then
    raise sqlstate '22023' using message='Государство не найдено';
  end if;
  if actor.role<>'admin' and not exists(
    select 1 from fauxlore.account_states
    where account_id=actor.id and state_id=target_state
  ) then
    raise sqlstate '42501' using message='Нет доступа к государству';
  end if;
  return jsonb_build_object(
    'state_id',target_state,
    'battles',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',b.id,
        'province_id',b.province_id,
        'province_name',pr.name,
        'domain',b.domain,
        'status',b.status,
        'participant_formation_ids',coalesce((
          select jsonb_agg(bp.formation_id order by bp.formation_id)
          from fauxlore.military_battle_participants bp
          where bp.battle_id=b.id and bp.state_id=target_state and not bp.passenger
        ),'[]'::jsonb)
      ) order by b.id desc)
      from fauxlore.military_battles b
      join fauxlore.provinces pr on pr.id=b.province_id
      where b.status in ('pending','needs_admin')
        and (b.attacker_state_id=target_state or b.defender_state_id=target_state)
    ),'[]'::jsonb)
  );
end $$;

revoke all on function public.military_battle_state_api(integer) from public,anon;
grant execute on function public.military_battle_state_api(integer) to authenticated;

notify pgrst,'reload schema';
commit;
