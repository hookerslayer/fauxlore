-- 2026.12.10: стартовый лимит провинций поднят до 15. Значение хранится в
-- _settings (ключ registration) и редактируется в Мастерской; здесь задаём
-- новое значение для уже существующей установки.

CREATE OR REPLACE FUNCTION fauxlore.registration_settings() RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  select jsonb_build_object(
    'province_limit',greatest(1,least(100,coalesce((select (value_json->>'province_limit')::integer from fauxlore._settings where key='registration'),15))),
    'treasury',coalesce((select (value_json->>'treasury')::numeric from fauxlore._settings where key='registration'),15000),
    'prestige',coalesce((select (value_json->>'prestige')::numeric from fauxlore._settings where key='registration'),10))
$$;

update fauxlore._settings
   set value_json=jsonb_set(value_json,'{province_limit}','15'::jsonb,true)
 where key='registration' and (value_json->>'province_limit')::integer=10;

notify pgrst,'reload schema';
