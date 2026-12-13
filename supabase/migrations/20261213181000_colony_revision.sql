-- Перевод колоний в Поселения меняет данные карты (province_class), поэтому
-- поднимаем ревизию: клиенты и серверные проекции перечитают снимок.
update fauxlore._settings
set value_json = to_jsonb((value_json#>>'{}')::bigint + 1)
where key = 'data_revision';
