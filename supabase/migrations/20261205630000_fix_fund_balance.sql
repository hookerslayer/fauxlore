begin;
do $patch$
declare fn text;
begin
  fn:=pg_get_functiondef('fauxlore.siege_fund_api(text,text,jsonb,uuid)'::regprocedure);
  fn:=replace(fn,'update fauxlore.state_treasuries set balance=balance-gold_value,updated_at=now()
      where state_id=campaign.attacker_state_id and estate=''Корона'' and balance>=gold_value returning balance into balance;',
    'update fauxlore.state_treasuries set balance=fauxlore.state_treasuries.balance-gold_value,updated_at=now()
      where state_id=campaign.attacker_state_id and estate=''Корона'' and fauxlore.state_treasuries.balance>=gold_value returning balance into balance;');
  execute fn;
end $patch$;
notify pgrst,'reload schema';
commit;
