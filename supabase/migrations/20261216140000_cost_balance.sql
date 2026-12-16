-- 2026.12.16.5: удвоение базовых затрат и базового лимита развития.
-- Затраты на колонизацию и содержание колоний уже умножаются на
-- state_cost_multiplier (1 + преступность + коррупция); сохраняем это.

begin;

alter table fauxlore.state_profiles alter column development_limit set default 2000;
update fauxlore.state_profiles set development_limit=development_limit*2;

update fauxlore.military_unit_catalog set hire_cost=hire_cost*2,upkeep=upkeep*2;

do $migration$
declare
  def text;
  old_text text;
  new_text text;
begin
  -- Содержание фортов и крепостей: 400/800/1200/1600; бесплатный форт
  -- столицы III уровня компенсируется на 1200, чтобы столица осталась без платы.
  def:=pg_get_functiondef('fauxlore.garrison_site_upkeep(integer)'::regprocedure);
  old_text:='case s.fort_level when 1 then 200 when 2 then 400 when 3 then 600 when 4 then 800 else 0 end';
  new_text:='case s.fort_level when 1 then 400 when 2 then 800 when 3 then 1200 when 4 then 1600 else 0 end';
  if position(old_text in def)=0 then raise exception 'garrison fort upkeep marker not found'; end if;
  def:=replace(def,old_text,new_text);
  old_text:='-case when s.free_fort then 600 else 0 end';
  new_text:='-case when s.free_fort then 1200 else 0 end';
  if position(old_text in def)=0 then raise exception 'free fort marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  -- Содержание порта: 400 -> 800 G за ход.
  def:=pg_get_functiondef('fauxlore.port_upkeep(integer)'::regprocedure);
  old_text:='floor(400*fauxlore.state_cost_multiplier(target_state)';
  new_text:='floor(800*fauxlore.state_cost_multiplier(target_state)';
  if position(old_text in def)=0 then raise exception 'port upkeep marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  def:=pg_get_functiondef('public.military_api(text,integer,jsonb)'::regprocedure);
  old_text:=$old$'port_upkeep_per_turn',floor(400*fauxlore.state_cost_multiplier(sid))$old$;
  new_text:=$new$'port_upkeep_per_turn',floor(800*fauxlore.state_cost_multiplier(sid))$new$;
  if position(old_text in def)=0 then raise exception 'military port upkeep marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  -- Колонизация: 1200 -> 2400 (суша) и 2400 -> 4800 (море); содержание 1000 -> 2000.
  def:=pg_get_functiondef('fauxlore.colonization_api(text,integer,jsonb)'::regprocedure);
  old_text:='case when sea_value then 2400 else 1200 end';
  new_text:='case when sea_value then 4800 else 2400 end';
  if position(old_text in def)=0 then raise exception 'colonization cost marker not found'; end if;
  def:=replace(def,old_text,new_text);
  old_text:='floor(1000*fauxlore.state_cost_multiplier(m.state_id))';
  new_text:='floor(2000*fauxlore.state_cost_multiplier(m.state_id))';
  if position(old_text in def)=0 then raise exception 'colonization upkeep snapshot marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;

  def:=pg_get_functiondef('fauxlore.advance_colonization_missions()'::regprocedure);
  old_text:='floor(1000*fauxlore.state_cost_multiplier(m.state_id))';
  new_text:='floor(2000*fauxlore.state_cost_multiplier(m.state_id))';
  if position(old_text in def)=0 then raise exception 'colonization upkeep charge marker not found'; end if;
  def:=replace(def,old_text,new_text);
  execute def;
end $migration$;

update fauxlore._settings set value_json=to_jsonb((value_json#>>'{}')::bigint+1) where key='data_revision';

insert into fauxlore.changelog_entries(published_at,version,title,body,category)
select date '2026-12-16','2026.12.16.5','Базовый лимит и затраты удвоены',
  'Базовый лимит развития государств увеличен с 1000 до 2000. Вдвое увеличены базовое содержание фортов, крепостей и портов, стоимость найма и содержания всех юнитов (включая флот, артиллерию и осадные орудия), стоимость колонизации и содержание колоний. Преступность и коррупция по-прежнему увеличивают эти расходы.',
  'mechanics'
where not exists(select 1 from fauxlore.changelog_entries where title='Базовый лимит и затраты удвоены');

notify pgrst,'reload schema';

commit;
