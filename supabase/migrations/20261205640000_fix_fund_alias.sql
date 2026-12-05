begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_fund_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,$old$update fauxlore.state_treasuries set balance=fauxlore.state_treasuries.balance-gold_value,updated_at=now()
      where state_id=campaign.attacker_state_id and estate='Корона' and fauxlore.state_treasuries.balance>=gold_value returning balance into balance;$old$,
    $new$update fauxlore.state_treasuries t set balance=t.balance-gold_value,updated_at=now()
      where t.state_id=campaign.attacker_state_id and t.estate='Корона' and t.balance>=gold_value returning t.balance into balance;$new$);
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
