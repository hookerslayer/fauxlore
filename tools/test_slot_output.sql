-- Проверка серверного расчёта по трём ячейкам.
-- Запуск: psql -d <db> -v ON_ERROR_STOP=1 -f tools/test_slot_output.sql
-- Работает в транзакции с откатом, данные не меняет.
begin;

do $check$
declare
  bad integer;
  sample integer[];
  before_total numeric;
  after_total numeric;
begin
  select count(*) into bad
  from fauxlore.province_resources_slot s
  join fauxlore.map_categories c on c.layer='resources' and c.id=s.resource_id
  where s.slot=1 and c.name not in ('Зерно','Морепродукты','Животноводство','Фрукты');
  if bad>0 then raise exception 'Первая ячейка не еда: %', bad; end if;

  select count(*) into bad from (
    select province_id,resource_id,count(*) c
    from fauxlore.province_resources_slot group by 1,2 having count(*)>1
  ) duplicates;
  if bad>0 then raise exception 'Дубли ресурсов в провинции: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_resources_slot s
  join fauxlore.provinces p on p.id=s.province_id
  where p.landform='ephemeral_wastes' and s.slot>1;
  if bad>0 then raise exception 'У эфемерной пустоши есть 2/3 ячейки: %', bad; end if;

  select array_agg(id) into sample
  from (select id from fauxlore.provinces
        where kind='land' and coalesce(population,0)>0
        order by id limit 300) x;

  select count(*) into bad
  from unnest(sample) id
  where not exists(select 1 from fauxlore.province_slot_output(id));
  if bad>0 then raise exception 'Нет расчёта для % провинций выборки', bad; end if;

  select count(*) into bad
  from unnest(sample) id
  cross join lateral fauxlore.province_slot_output(id) o
  where o.amount<0;
  if bad>0 then raise exception 'Отрицательное производство: %', bad; end if;

  select count(*) into bad
  from fauxlore.province_type_rules r
  where not (
    (r.province_type='Колония' and r.control_cap=20 and r.slot1_factor=.50 and r.slot2_factor=0 and r.slot3_factor=0)
    or (r.province_type='Поселение' and r.control_cap=60 and r.slot1_factor=1 and r.slot2_factor=.35 and r.slot3_factor=.35)
    or (r.province_type='Городок' and r.control_cap=80 and r.slot1_factor=1 and r.slot2_factor=.70 and r.slot3_factor=.50)
    or (r.province_type='Город' and r.control_cap=100 and r.slot1_factor=1 and r.slot2_factor=1 and r.slot3_factor=.70)
    or (r.province_type='Столица' and r.control_cap=100 and r.slot1_factor=1 and r.slot2_factor=1 and r.slot3_factor=1)
  );
  if bad>0 then raise exception 'Неверные правила типов провинций: %', bad; end if;

  select count(*) into bad
  from fauxlore.economy_parameters p
  cross join lateral jsonb_array_elements(p.config->'resources') r
  where p.singleton=true and (
    (r->>'name'='Зерно' and (r->>'production')::numeric<>0.40) or
    (r->>'name'='Лес' and (r->>'production')::numeric<>0.20) or
    (r->>'name'='Морепродукты' and (r->>'production')::numeric<>0.25) or
    (r->>'name'='Животноводство' and (r->>'production')::numeric<>0.15) or
    (r->>'name'='Фрукты' and (r->>'production')::numeric<>0.10) or
    (r->>'name'='Селитра' and (r->>'production')::numeric<>0.05)
  );
  if bad>0 then raise exception 'Неверные коэффициенты ресурсов: %', bad; end if;

  select count(*) into bad
  from fauxlore.economy_parameters p
  where p.singleton=true and (p.config->>'productionBase') is null;
  if bad>0 then raise exception 'Не задан базовый выпуск на жителя'; end if;

  select count(*) into bad
  from fauxlore.economy_parameters p
  cross join lateral (
    select sum((r->>'consumption')::numeric) total
    from jsonb_array_elements(p.config->'resources') r
  ) c
  where p.singleton=true and abs(c.total-1)>0.0001;
  if bad>0 then raise exception 'Сумма долей потребления не равна 1'; end if;

  select count(*) into bad
  from fauxlore.provinces p
  join fauxlore.province_type_rules r on r.province_type=p.province_class
  cross join lateral fauxlore.province_slot_output(p.id) o
  where p.kind='land'
    and ((o.slot=2 and r.slot2_factor=0) or (o.slot=3 and r.slot3_factor=0))
    and o.amount<>0;
  if bad>0 then raise exception 'Ячейка с нулевым множителем производит: %', bad; end if;

  select count(*) into bad
  from fauxlore.provinces p
  where p.kind='land'
    and exists(select 1 from fauxlore.colonization_missions m where m.province_id=p.id and m.status='active')
    and p.province_class<>'Колония';
  if bad>0 then raise exception 'Активные колонии без класса Колония: %', bad; end if;

  if to_regprocedure('fauxlore.province_production_bonus(integer,integer)') is not null then
    raise exception 'Дублирующий бонус province_production_bonus всё ещё существует';
  end if;
  if position('province_production_bonus' in pg_get_functiondef('fauxlore.province_slot_output(integer)'::regprocedure))>0
     or position('province_production_bonus' in pg_get_functiondef('fauxlore.province_slot_output_base(integer)'::regprocedure))>0 then
    raise exception 'Дублирующий бонус всё ещё применяется в расчёте ячеек';
  end if;

  select sum(o.amount) into before_total
  from unnest(sample) id
  cross join lateral fauxlore.province_slot_output(id) o;
  update fauxlore.economy_parameters ep
  set config = jsonb_set(ep.config, '{resources}', (
    select jsonb_agg(case when r->>'name'='Зерно' then jsonb_set(r,'{production}',to_jsonb(9)) else r end order by ord)
    from jsonb_array_elements(ep.config->'resources') with ordinality t(r,ord)))
  where ep.singleton=true;
  select sum(o.amount) into after_total
  from unnest(sample) id
  cross join lateral fauxlore.province_slot_output(id) o;
  if after_total<>before_total then
    raise exception 'Коэффициент ресурса всё ещё влияет на выпуск: % <> %', before_total, after_total;
  end if;

  raise notice 'Slot output checks passed on % sample provinces', cardinality(sample);
end $check$;

rollback;
