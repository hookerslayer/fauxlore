-- Этап 2.2d: отчёт о еде считает производство по трём ячейкам.
do $migration$
declare
  fn text; start_pos integer; end_pos integer;
  start_marker text:=$m$    province_output as ($m$;
  end_marker text:=$m$    production as ($m$;
  replacement text;
begin
  fn:=pg_get_functiondef('fauxlore.report_food_security_after_turn()'::regprocedure);
  start_pos:=position(start_marker in fn); end_pos:=position(end_marker in fn);
  if start_pos=0 or end_pos<=start_pos then raise exception 'Food report production block changed'; end if;
  replacement:=$m$    province_output as (
      select case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else owner.id end state_id,
        o.resource_name,o.amount
      from fauxlore.provinces p
      cross join lateral fauxlore.province_slot_output(p.id) o
      left join fauxlore.province_values ov on ov.province_id=p.id and ov.layer='states'
      left join fauxlore.map_categories owner on owner.layer='states' and owner.id=ov.category_id
      left join fauxlore.map_categories occupier on occupier.layer='states' and lower(occupier.name)=lower(p.occupation)
      where p.kind='land' and o.resource_name in ('Зерно','Морепродукты','Животноводство','Фрукты')
        and (case when p.occupation is not null and lower(p.occupation)<>lower(coalesce(owner.name,'')) then occupier.id else owner.id end) is not null
    ),
$m$;
  execute left(fn,start_pos-1)||replacement||substr(fn,end_pos);
end $migration$;
notify pgrst,'reload schema';
