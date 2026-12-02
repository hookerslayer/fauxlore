-- Модификаторы экономики для пяти классов провинций.
update fauxlore.economy_parameters
set config = config
  || jsonb_build_object('provinceModifiers', coalesce(config->'provinceModifiers','{}'::jsonb)||'{
       "Колония":{"tax":0,"production":0,"trade":0.3,"tradeBase":1},
       "Поселение":{"tax":0.3,"production":0.5,"trade":0.5,"tradeBase":2},
       "Городок":{"tax":0.5,"production":0.8,"trade":1,"tradeBase":10},
       "Город":{"tax":0.65,"production":1,"trade":1.5,"tradeBase":15},
       "Столица":{"tax":0.7,"production":1,"trade":1.5,"tradeBase":15}
     }'::jsonb)
  || jsonb_build_object('recruitGrowthModifiers', coalesce(config->'recruitGrowthModifiers','{}'::jsonb)||
       '{"Колония":0.3,"Поселение":0.5,"Городок":0.75,"Город":1,"Столица":1.5}'::jsonb)
  || jsonb_build_object('recruitLimitModifiers', coalesce(config->'recruitLimitModifiers','{}'::jsonb)||
       '{"Колония":0.3,"Поселение":0.5,"Городок":0.75,"Город":1,"Столица":1.5}'::jsonb)
where singleton=true;

notify pgrst,'reload schema';
