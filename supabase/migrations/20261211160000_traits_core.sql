-- 2026.12.11: трейты персонажей. Каталог, носители и базовые расчёты.
-- Генетические трейты наследуются при рождении, личностные появляются каждые 10 лет.

create table if not exists fauxlore.trait_definitions (
  key text primary key,
  name text not null,
  description text not null default '',
  category text not null check (category in ('genetic','personality')),
  is_dangerous boolean not null default false,
  is_harmful boolean not null default false,
  generation_chance numeric not null default 0 check (generation_chance between 0 and 1),
  inherit_chance_one numeric not null default 0 check (inherit_chance_one between 0 and 1),
  inherit_chance_both numeric not null default 0 check (inherit_chance_both between 0 and 1),
  effects jsonb not null default '[]'::jsonb,
  incompatible text[] not null default '{}',
  active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists fauxlore.character_traits (
  character_id bigint not null references fauxlore.state_characters(id) on delete cascade,
  trait_key text not null references fauxlore.trait_definitions(key) on delete cascade,
  source text not null default 'birth' check (source in ('birth','life','admin','migration')),
  acquired_turn integer,
  acquired_at timestamptz not null default now(),
  primary key (character_id, trait_key)
);

insert into fauxlore.trait_definitions(key,name,description,category,is_dangerous,is_harmful,generation_chance,inherit_chance_one,inherit_chance_both,effects,incompatible,sort_order) values
-- Генетические полезные
('strong','Крепкий','От природы крепкое телосложение.','genetic',false,false,0.04,0.45,0.70,
 '[{"key":"recruit_limit","value":0.05,"label":"Лимит рекрутов","unit":"%"},{"key":"military_tradition_pp","value":0.02,"label":"Военные традиции","unit":"п.п."},{"key":"death_chance","value":-0.01,"label":"Шанс смерти","unit":"п.п."}]','{}',10),
('clever','Сметливый','Быстрый ум и хорошая память.','genetic',false,false,0.03,0.45,0.70,
 '[{"key":"tax_efficiency","value":0.03,"label":"Эффективность налогов","unit":"п.п."},{"key":"development","value":0.02,"label":"Развитие","unit":"ед./ход"}]','{}',11),
('handsome','Видный','Приятная наружность, располагающая людей.','genetic',false,false,0.04,0.45,0.70,
 '[{"key":"prestige","value":1,"label":"Престиж","unit":"ОП/ход"},{"key":"estate_loyalty","value":0.01,"label":"Лояльность сословий","unit":"п.п."}]','{}',12),
('long_lived','Долговечный','Крепкое здоровье и долгий век.','genetic',false,false,0.02,0.40,0.65,
 '[{"key":"death_chance","value":-0.02,"label":"Шанс смерти","unit":"п.п."}]','{}',13),
-- Генетические вредные
('sickly','Хилый','Слабое здоровье с рождения.','genetic',false,true,0.03,0.50,0.75,
 '[{"key":"death_chance","value":0.02,"label":"Шанс смерти","unit":"п.п."},{"key":"recruit_limit","value":-0.05,"label":"Лимит рекрутов","unit":"%"}]','{}',20),
('dull','Простоватый','Медленно соображает и плохо считает.','genetic',false,true,0.03,0.45,0.70,
 '[{"key":"tax_efficiency","value":-0.03,"label":"Эффективность налогов","unit":"п.п."},{"key":"development","value":-0.02,"label":"Развитие","unit":"ед./ход"}]','{}',21),
('ugly','Некрасивый','Отталкивающая наружность.','genetic',false,true,0.04,0.45,0.70,
 '[{"key":"prestige","value":-1,"label":"Престиж","unit":"ОП/ход"},{"key":"estate_loyalty","value":-0.01,"label":"Лояльность сословий","unit":"п.п."}]','{}',22),
('dwarfish','Малорослый','Низкий рост и слабое сложение.','genetic',false,true,0.01,0.40,0.60,
 '[{"key":"recruit_limit","value":-0.05,"label":"Лимит рекрутов","unit":"%"},{"key":"prestige","value":-1,"label":"Престиж","unit":"ОП/ход"}]','{}',23),
-- Опасные генетические
('infertile','Бесплодный','Не может иметь детей.','genetic',true,true,0.005,0.50,0.80,'[]','{}',30),
('hemophilia','Кровоточивый','Кровь не останавливается от малых ран.','genetic',true,true,0.005,0,0,
 '[{"key":"death_chance","value":0.04,"label":"Шанс смерти","unit":"п.п."},{"key":"prestige","value":-1,"label":"Престиж","unit":"ОП/ход"}]','{}',31),
('hemophilia_carrier','Носитель кровоточивости','Передаёт болезнь детям, но сам не страдает.','genetic',false,false,0.002,0,0,'[]','{}',32),
('falling_sickness','Падучий','Приступы падучей болезни.','genetic',true,true,0.005,0.30,0.50,
 '[{"key":"death_chance","value":0.03,"label":"Шанс смерти","unit":"п.п."},{"key":"prestige","value":-1,"label":"Престиж","unit":"ОП/ход"}]','{}',33),
-- Личностные
('wrathful','Гневливый','Вспыльчив и скор на расправу.','personality',false,false,0,0,0,
 '[{"key":"control_modifier_pp","value":0.03,"label":"КМ","unit":"п.п."},{"key":"nobility_loyalty","value":-0.02,"label":"Лояльность Знати","unit":"п.п."}]','{meek,merciful}',40),
('envious','Завистливый','Чужое добро не даёт покоя.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":0.02,"label":"Эффективность налогов","unit":"п.п."},{"key":"estate_loyalty","value":-0.02,"label":"Лояльность сословий","unit":"п.п."}]','{generous}',41),
('avaricious','Сребролюбивый','Деньги для него важнее людей.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":0.03,"label":"Эффективность налогов","unit":"п.п."},{"key":"burgher_loyalty","value":-0.02,"label":"Лояльность Горожан","unit":"п.п."},{"key":"peasant_loyalty","value":-0.02,"label":"Лояльность Крестьян","unit":"п.п."}]','{generous}',42),
('generous','Щедрый','Не жалеет ни золота, ни милости.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":-0.03,"label":"Эффективность налогов","unit":"п.п."},{"key":"estate_loyalty","value":0.03,"label":"Лояльность сословий","unit":"п.п."}]','{avaricious,envious}',43),
('proud','Горделивый','Высоко себя ставит и требует почёта.','personality',false,false,0,0,0,
 '[{"key":"prestige","value":1,"label":"Престиж","unit":"ОП/ход"},{"key":"estate_loyalty","value":-0.01,"label":"Лояльность сословий","unit":"п.п."}]','{meek}',44),
('meek','Кроткий','Мягок в обращении и уступчив.','personality',false,false,0,0,0,
 '[{"key":"estate_loyalty","value":0.02,"label":"Лояльность сословий","unit":"п.п."},{"key":"control_modifier_pp","value":-0.03,"label":"КМ","unit":"п.п."}]','{wrathful,proud}',45),
('cunning','Хитроумный','Умеет обернуть дело в свою пользу.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":0.02,"label":"Эффективность налогов","unit":"п.п."},{"key":"estate_loyalty","value":0.01,"label":"Лояльность сословий","unit":"п.п."}]','{}',46),
('godfearing','Богобоязненный','Живёт по вере и чтит церковь.','personality',false,false,0,0,0,
 '[{"key":"clergy_loyalty","value":0.02,"label":"Лояльность Духовенства","unit":"п.п."},{"key":"clergy_influence_pp","value":0.03,"label":"Влияние Духовенства","unit":"п.п."}]','{}',47),
('cruel','Жестокосердый','Не знает жалости к слабым.','personality',false,false,0,0,0,
 '[{"key":"control_modifier_pp","value":0.05,"label":"КМ","unit":"п.п."},{"key":"estate_loyalty","value":-0.03,"label":"Лояльность сословий","unit":"п.п."}]','{merciful}',48),
('thrifty','Рачительный','Бережлив и заботится о хозяйстве.','personality',false,false,0,0,0,
 '[{"key":"development","value":0.03,"label":"Развитие","unit":"ед./ход"},{"key":"tax_efficiency","value":0.02,"label":"Эффективность налогов","unit":"п.п."}]','{carefree}',49),
('carefree','Беспечный','Живёт сегодняшним днём.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":-0.02,"label":"Эффективность налогов","unit":"п.п."},{"key":"estate_loyalty","value":0.02,"label":"Лояльность сословий","unit":"п.п."}]','{thrifty}',50),
('drunkard','Пьяница','Ищет утешения в вине.','personality',false,false,0,0,0,
 '[{"key":"tax_efficiency","value":-0.02,"label":"Эффективность налогов","unit":"п.п."},{"key":"estate_loyalty","value":-0.01,"label":"Лояльность сословий","unit":"п.п."},{"key":"death_chance","value":0.01,"label":"Шанс смерти","unit":"п.п."}]','{}',51),
('stubborn','Упрямый','Стоит на своём до конца.','personality',false,false,0,0,0,
 '[{"key":"control_modifier_pp","value":0.03,"label":"КМ","unit":"п.п."},{"key":"tax_efficiency","value":-0.02,"label":"Эффективность налогов","unit":"п.п."}]','{}',52),
('merciful','Милостивый','Прощает и щадит даже врагов.','personality',false,false,0,0,0,
 '[{"key":"estate_loyalty","value":0.02,"label":"Лояльность сословий","unit":"п.п."},{"key":"control_modifier_pp","value":-0.03,"label":"КМ","unit":"п.п."}]','{wrathful,cruel}',53)
on conflict (key) do nothing;

notify pgrst,'reload schema';
