-- P0.2: убрать двойной учёт производственных бонусов.
-- Все бонусы принципов, структуры и рас уже заданы в
-- permanent_modifier_definitions и учитываются в
-- state_permanent_modifier_total. province_production_bonus добавлял их
-- повторно (и применял расовый бонус ко всем ячейкам провинции), поэтому
-- вызов убирается из расчёта ячеек, а сама функция удаляется.
-- P0.3: карта получает предел контроля класса и базовый производственный
-- контроль, чтобы карточка провинции показывала эффективный контроль
-- сразу, ещё до загрузки проекции.

begin;

do $migration$
declare
  fn text;
  definition text;
  functions text[] := array['fauxlore.province_slot_output(integer)', 'fauxlore.province_slot_output_base(integer)'];
begin
  foreach fn in array functions loop
    definition := pg_get_functiondef(fn::regprocedure);
    if position('+fauxlore.province_production_bonus(slots.id,slots.controller_id)' in definition) = 0 then
      raise exception 'Не найдено выражение province_production_bonus в %', fn;
    end if;
    definition := replace(definition, '+fauxlore.province_production_bonus(slots.id,slots.controller_id)', '');
    if position('province_production_bonus' in definition) > 0 then
      raise exception 'В % осталась ссылка на province_production_bonus', fn;
    end if;
    execute definition;
  end loop;
  drop function if exists fauxlore.province_production_bonus(integer, integer);
end
$migration$;

do $migration$
declare definition text;
begin
  definition := pg_get_functiondef('fauxlore.map_payload_unfiltered()'::regprocedure);
  if position('left join fauxlore.map_categories c on c.layer=''states'' and lower(c.name)=lower(p.occupation))' in definition) = 0 then
    raise exception 'В map_payload_unfiltered не найден join владельца';
  end if;
  definition := replace(definition,
    'left join fauxlore.map_categories c on c.layer=''states'' and lower(c.name)=lower(p.occupation))',
    'left join fauxlore.map_categories c on c.layer=''states'' and lower(c.name)=lower(p.occupation) left join fauxlore.province_type_rules ptr on ptr.province_type=p.province_class)');
  if position('''occupation_corruption'',(select r.corruption from state_social_rates r where r.id=c.id))' in definition) = 0 then
    raise exception 'В map_payload_unfiltered не найдены поля оккупации';
  end if;
  definition := replace(definition,
    '''occupation_corruption'',(select r.corruption from state_social_rates r where r.id=c.id))',
    '''occupation_corruption'',(select r.corruption from state_social_rates r where r.id=c.id),''control_cap'',coalesce(ptr.control_cap,100),''base_production_control'',least(coalesce(p.control,100),coalesce(ptr.control_cap,100)))');
  execute definition;
end
$migration$;

update fauxlore._settings
set value_json = to_jsonb((value_json#>>'{}')::bigint + 1)
where key = 'data_revision';
delete from fauxlore.state_resource_modifier_cache;
notify pgrst, 'reload schema';

commit;
