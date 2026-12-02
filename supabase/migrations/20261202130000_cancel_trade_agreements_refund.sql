-- Отмена всех торговых договоров и возврат ОП (престижа) отправителю.
begin;
create temporary table cancelled_agreements on commit drop as
select id,from_state_id,proposal_cost
from fauxlore.trade_agreements
where status in ('pending','accepted');

update fauxlore.trade_agreements
set status='cancelled',answered_at=now()
where id in (select id from cancelled_agreements);

update fauxlore.state_profiles sp
set prestige=coalesce(sp.prestige,0)+r.amount
from (
  select from_state_id,sum(proposal_cost)::numeric amount
  from cancelled_agreements group by from_state_id
) r
where sp.state_id=r.from_state_id;

select count(*) as cancelled from cancelled_agreements;
select from_state_id,sum(proposal_cost) as refunded from cancelled_agreements group by 1 order by 1;
commit;
