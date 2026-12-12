-- 2026.12.12: маршрут статуса осад.

CREATE OR REPLACE FUNCTION public.fauxlore_api(path text, method text DEFAULT 'GET'::text, body jsonb DEFAULT '{}'::jsonb, request_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$ begin
 if path ~ '^admin/(markers/[0-9]+/position|characters/[0-9]+)$' then return fauxlore.admin_marker_character_edit_api(path,method,body,request_id); end if;
 if path ~ '^(my|admin)/states/[0-9]+/estate-tax-rates$' then return fauxlore.estate_tax_rates_api(path,method,body,request_id); end if; if path in ('economy/config','admin/economy/config') then return fauxlore.economy_config_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/politics$' and method='PATCH' then return fauxlore.group_status_api(path,method,body,request_id); end if;
if path ~ '^(my|admin)/states/[0-9]+/loans(/(borrow|[0-9]+/repay))?$' then return fauxlore.state_estate_loans_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/transit-toll$' then return fauxlore.transit_toll_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/provinces/[0-9]+/belonging$' then return fauxlore.province_belonging_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-duty$' then return fauxlore.state_trade_duty_api(path,method,body,request_id);
 elsif path in ('my/economy/treasuries','admin/economy/treasuries') or path ~ '^(my|admin)/states/[0-9]+/tax-rates$' then return fauxlore.state_tax_rates_api(path,method,body,request_id);
 elsif path in ('my/trade-agreements','my/trade-agreements/preview-route') or path ~ '^(my|admin)/trade-agreements/[0-9]+/(accept|decline|cancel)$' then return fauxlore.trade_api(path,method,body,request_id);
  elsif path='my/trade-settlements' then return fauxlore.trade_api(path,method,body,request_id);
  elsif path='my/trade-market' then return fauxlore.trade_market_api(path,method,body,request_id);
  elsif path ~ '^my/trade-availability/[0-9]+$' then return fauxlore.trade_availability_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/indicators$' then return fauxlore.state_indicators_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-overview$' then return fauxlore.trade_overview_api(path,method,body,request_id);
  elsif path ~ '^admin/provinces/[0-9]+/neutral-fortress$' then return fauxlore.neutral_fortress_api(path,method,body,request_id);
  elsif path='my/sieges' or path='my/sieges/lock' or path ~ '^(my|admin)/sieges/[0-9]+(/action|/approve)?$' then return fauxlore.siege_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/sieges/[0-9]+/assault$' then return fauxlore.siege_assault_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/fund$' then return fauxlore.siege_fund_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/equipment$' then return fauxlore.siege_equipment_api(path,method,body,request_id);
  elsif path ~ '^my/sieges/[0-9]+/assault-step$' then return fauxlore.siege_assault_step_api(path,method,body,request_id);
  elsif path ~ '^admin/sieges/[0-9]+/engines$' then return fauxlore.siege_defender_engines_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/tax-forecast$' then return fauxlore.state_tax_forecast_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/resource-forecast$' then return fauxlore.state_resource_forecast_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/trade-zone-share$' then return fauxlore.trade_zone_share_api(path,method,body,request_id);
  elsif path ~ '^(my|admin)/states/[0-9]+/transit-tolls$' then return fauxlore.trade_route_transit_api(path,method,body,request_id);

 elsif path='map/revision' and method='GET' then return fauxlore.map_revision();
 elsif path ~ '^my/states/[0-9]+/(birth-events|birth-events/[0-9]+/name|marriage-candidates|marriages/local)$' then return fauxlore.character_lifecycle_api(path,method,body,request_id);
 elsif path ~ '^my/states/[0-9]+/characters$' or path ~ '^admin/states/[0-9]+/characters$' then return fauxlore.characters_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/marriages(/[0-9]+/dissolve)?$' then return fauxlore.marriage_dissolution_api(path,method,body,request_id); elsif path='my/marriage-offers' or path ~ '^(my|admin)/marriage-offers/[0-9]+/(accept|reject)$' then return fauxlore.dynastic_marriage_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/abdicate$' then return fauxlore.abdicate_api(path,method,body,request_id);
 elsif path ~ '^(my|admin)/states/[0-9]+/(succession(/events/[0-9]+/choose)?|politics|designate)$' then return fauxlore.succession_api(path,method,body,request_id);
 elsif path='admin/traits' or path like 'admin/traits/%' or path ~ '^admin/characters/[0-9]+/traits$' then return fauxlore.admin_traits_api(path,method,body,request_id);
 elsif path in ('my/raids/preview','my/raids/execute','admin/raids/preview','admin/raids/execute') then return fauxlore.raid_api(path,method,body,request_id);
 elsif path='changelog' and method='GET' then return fauxlore.changelog_api(path,method,body,request_id);
 elsif path='admin/changelog' or path like 'admin/changelog/%' then return fauxlore.changelog_api(path,method,body,request_id);
 elsif path='my/applications' and method='GET' then return fauxlore.my_applications(); elsif path='my/applications' and method='POST' then return fauxlore.registration_api_with_surname(path,method,body,request_id);
 elsif path ~ '^admin/applications/[0-9]+$' and method='PATCH' then return fauxlore.registration_api_with_surname(path,method,body,request_id);
 elsif path in ('registration/settings','admin/registration/settings') then return fauxlore.registration_api(path,method,body,request_id);
 elsif path='my/applications' or path like 'admin/applications%' or path='notifications' or path like 'notifications/%' then return fauxlore.registration_api(path,method,body,request_id);
 elsif path ~ '^my/applications/[0-9]+$' then return fauxlore.application_details(path,method,body);
 elsif path ~ '^state-emblem/[0-9]+$' or path ~ '^admin/state-emblem/[0-9]+$' then return fauxlore.state_emblem_api(path,method,body,request_id);
 elsif path ~ '^admin/states/[0-9]+/army$' then return fauxlore.army_budget_api(path,method,body,request_id);
 elsif path='admin/turn/latest-report' then return fauxlore.turn_budget_report_api(path,method);
 elsif path='game/calendar' or path='admin/turn/advance' then return fauxlore.turn_api(path,method,body,request_id);
 elsif path='admin/states' then return fauxlore.state_api(path,method,body,request_id);
 elsif path='my/states' or path like 'admin/states/%' then return fauxlore.game_state_api(path,method,body,request_id);
 elsif path='my/diplomatic-proposals' or path ~ '^my/diplomatic-proposals/[0-9]+/(accept|reject|cancel|end)$' then return fauxlore.diplomatic_proposals_api(path,method,body,request_id); else return fauxlore.api(path,method,body,request_id); end if;
end $function$;

notify pgrst,'reload schema';
