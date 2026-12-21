export const requestedModifiers={
  tax_efficiency:['Эффективность налогообложения','п.п.'],corruption_pp:['Коррупция','п.п.'],crime_pp:['Преступность','п.п.'],
  development_limit_flat:['Лимит развития','ур.'],state_stability_flat:['Стабильность государства','п.п.'],population_growth_pp:['Прирост населения','п.п.'],
  nobility_loyalty:['Лояльность Знати','п.п.'],clergy_loyalty:['Лояльность Духовенства','п.п.'],burgher_loyalty:['Лояльность Горожан','п.п.'],peasant_loyalty:['Лояльность Крестьян','п.п.'],
  nobility_influence_pp:['Влияние Знати','п.п.'],clergy_influence_pp:['Влияние Духовенства','п.п.'],burgher_influence_pp:['Влияние Горожан','п.п.'],peasant_influence_pp:['Влияние Крестьян','п.п.'],
  nobility_stabilization:['Стабилизация Знати','п.п.'],clergy_stabilization:['Стабилизация Духовенства','п.п.'],burgher_stabilization:['Стабилизация Горожан','п.п.'],peasant_stabilization:['Стабилизация Крестьян','п.п.'],
  race_human_loyalty:['Лояльность Людей','п.п.'],race_dwarf_loyalty:['Лояльность Дварфов','п.п.'],race_elf_loyalty:['Лояльность Эльфов','п.п.'],race_halfelf_loyalty:['Лояльность Полуэльфов','п.п.'],race_beast_loyalty:['Лояльность Зверолюдей','п.п.'],
  development:['Постоянное изменение развития','ед./ход'],race_assimilation_turns:['Ассимиляция расы','ход'],religion_assimilation_turns:['Ассимиляция религии','ход'],
  production:['Производство','п.п.'],internal_trade_income:['Внутренняя торговля','п.п.'],trade_zone_income:['Доход от торговой зоны','п.п.'],recruit_growth:['Прирост рекрутов','п.п.'],recruit_limit:['Лимит рекрутов','п.п.'],trade_influence:['Торговое влияние','п.п.'],control_modifier_pp:['КМ','п.п.'],
  loan_nobility_rate:['Процентная ставка займов у Знати','п.п.'],loan_clergy_rate:['Процентная ставка займов у Духовенства','п.п.'],loan_burgher_rate:['Процентная ставка займов у Горожан','п.п.'],loan_peasant_rate:['Процентная ставка займов у Крестьян','п.п.'],
  military_tradition_pp:['Военные традиции','п.п.'],naval_tradition_pp:['Морские традиции','п.п.'],leader_limit_flat:['Лимит полководцев','ед.'],leader_prestige_cost_flat:['Стоимость полководца','ОП'],
  garrison_limit_flat:['Лимит гарнизонов','ед.'],garrison_hire_cost:['Стоимость найма в гарнизон','п.п.'],garrison_upkeep:['Стоимость содержания гарнизонов','п.п.'],fortification_upkeep:['Содержание укреплений','%'],port_upkeep:['Содержание портов','%'],militia_coefficient:['Коэффициент сбора ополчения','коэфф.'],
  mercenary_hire_cost:['Стоимость наемников','%'],mercenary_upkeep:['Содержание наемников','%'],infantry_hire_cost:['Стоимость пехоты','%'],cavalry_hire_cost:['Стоимость кавалерии','%'],siege_hire_cost:['Стоимость осадных орудий','%'],artillery_hire_cost:['Стоимость артиллерии','%'],fleet_hire_cost:['Стоимость флота','%'],infantry_upkeep:['Содержание пехоты','%'],cavalry_upkeep:['Содержание кавалерии','%'],siege_upkeep:['Содержание осадных орудий','%'],artillery_upkeep:['Содержание артиллерии','%'],fleet_upkeep:['Содержание флота','%'],
  // Ранее эти эффекты можно было назначить только через местные события.
  prestige:['Престиж за ход','ОП/ход'],prestige_action_cost:['Стоимость действий за ОП','ОП/действие'],prestige_contract_cost:['Стоимость договора за ОП','ОП/договор'],prestige_limit_flat:['Лимит ОП','ОП'],
  consumption:['Потребление ресурсов','%'],precious_consumption:['Потребление Драгоценных металлов','%'],other_consumption:['Потребление остальных ресурсов','%'],
  land_trade_range:['Длина сухопутного маршрута','провинции'],sea_trade_range:['Длина морского маршрута','провинции'],
  colonization_chance:['Шанс колонизации','п.п.'],colonization_duration:['Срок колонизации','ход'],
  estate_loyalty:['Лояльность сословий','п.п.'],peasant_influence:['Влияние Крестьян','%'],other_race_loyalty:['Лояльность других рас','п.п.'],other_religion_loyalty:['Лояльность других религий','п.п.'],
  militia_nobility:['Мобилизационный потенциал ополчения (Знать)','%'],militia_clergy:['Мобилизационный потенциал ополчения (Духовенство)','%'],militia_potential:['Мобилизационный потенциал ополчения (общий)','%'],
  militia_cog_per_development:['Когги от созыва ополчения',null],
  garrison_limit:['Лимит гарнизона','%'],population_growth:['Прирост населения (базовый)','%'],
  regular_hire_cost:['Стоимость найма регулярной армии','%'],regular_upkeep:['Содержание регулярной армии','%'],
  archer_hire_cost:['Стоимость найма лучников','%'],archer_upkeep:['Содержание лучников','%'],
  crossbow_hire_cost:['Стоимость найма арбалетчиков','%'],crossbow_upkeep:['Содержание арбалетчиков','%'],
  firearms_hire_cost:['Стоимость найма пищальников и артиллерии','%'],firearms_upkeep:['Содержание пищальников и артиллерии','%'],
  ranged_hire_cost:['Стоимость найма лучников, арбалетчиков, пищальников и артиллерии','%'],ranged_upkeep:['Содержание лучников, арбалетчиков, пищальников и артиллерии','%'],
  ship_hire_cost:['Стоимость найма кораблей','%'],ship_upkeep:['Содержание кораблей','%']
};
// Порядок групп для сортировки модификаторов по смыслу эффекта.
export const MODIFIER_GROUP_ORDER=[
  'Государство и экономика','Сословия','Расы и религии','Военное дело',
  'Гарнизоны и укрепления','Торговля и ресурсы','Престиж и займы','Колонизация','Прочее'
];
const MODIFIER_GROUP_BY_KEY={
  tax_efficiency:'Государство и экономика',corruption_pp:'Государство и экономика',crime_pp:'Государство и экономика',
  development_limit_flat:'Государство и экономика',state_stability_flat:'Государство и экономика',
  control_modifier_pp:'Государство и экономика',population_growth:'Государство и экономика',
  population_growth_pp:'Государство и экономика',development:'Государство и экономика',production:'Государство и экономика',
  recruit_growth:'Государство и экономика',recruit_limit:'Государство и экономика',
  nobility_loyalty:'Сословия',clergy_loyalty:'Сословия',burgher_loyalty:'Сословия',peasant_loyalty:'Сословия',
  nobility_influence_pp:'Сословия',clergy_influence_pp:'Сословия',burgher_influence_pp:'Сословия',peasant_influence_pp:'Сословия',
  nobility_stabilization:'Сословия',clergy_stabilization:'Сословия',burgher_stabilization:'Сословия',peasant_stabilization:'Сословия',
  estate_loyalty:'Сословия',peasant_influence:'Сословия',
  race_human_loyalty:'Расы и религии',race_dwarf_loyalty:'Расы и религии',race_elf_loyalty:'Расы и религии',
  race_halfelf_loyalty:'Расы и религии',race_beast_loyalty:'Расы и религии',race_assimilation_turns:'Расы и религии',
  religion_assimilation_turns:'Расы и религии',other_race_loyalty:'Расы и религии',other_religion_loyalty:'Расы и религии',
  military_tradition_pp:'Военное дело',naval_tradition_pp:'Военное дело',leader_limit_flat:'Военное дело',
  leader_prestige_cost_flat:'Военное дело',militia_coefficient:'Военное дело',militia_nobility:'Военное дело',
  militia_clergy:'Военное дело',militia_potential:'Военное дело',militia_cog_per_development:'Военное дело',
  mercenary_hire_cost:'Военное дело',mercenary_upkeep:'Военное дело',infantry_hire_cost:'Военное дело',
  infantry_upkeep:'Военное дело',cavalry_hire_cost:'Военное дело',cavalry_upkeep:'Военное дело',
  siege_hire_cost:'Военное дело',siege_upkeep:'Военное дело',artillery_hire_cost:'Военное дело',
  artillery_upkeep:'Военное дело',fleet_hire_cost:'Военное дело',fleet_upkeep:'Военное дело',
  regular_hire_cost:'Военное дело',regular_upkeep:'Военное дело',archer_hire_cost:'Военное дело',
  archer_upkeep:'Военное дело',crossbow_hire_cost:'Военное дело',crossbow_upkeep:'Военное дело',
  firearms_hire_cost:'Военное дело',firearms_upkeep:'Военное дело',ranged_hire_cost:'Военное дело',
  ranged_upkeep:'Военное дело',ship_hire_cost:'Военное дело',ship_upkeep:'Военное дело',
  garrison_limit:'Гарнизоны и укрепления',garrison_limit_flat:'Гарнизоны и укрепления',
  garrison_hire_cost:'Гарнизоны и укрепления',garrison_upkeep:'Гарнизоны и укрепления',
  fortification_upkeep:'Гарнизоны и укрепления',port_upkeep:'Гарнизоны и укрепления',
  internal_trade_income:'Торговля и ресурсы',trade_zone_income:'Торговля и ресурсы',trade_influence:'Торговля и ресурсы',
  consumption:'Торговля и ресурсы',precious_consumption:'Торговля и ресурсы',other_consumption:'Торговля и ресурсы',
  land_trade_range:'Торговля и ресурсы',sea_trade_range:'Торговля и ресурсы',
  prestige:'Престиж и займы',prestige_action_cost:'Престиж и займы',prestige_contract_cost:'Престиж и займы',prestige_limit_flat:'Престиж и займы',
  loan_nobility_rate:'Престиж и займы',loan_clergy_rate:'Престиж и займы',loan_burgher_rate:'Престиж и займы',
  loan_peasant_rate:'Престиж и займы',
  colonization_chance:'Колонизация',colonization_duration:'Колонизация'
};
export function modifierGroup(key){return MODIFIER_GROUP_BY_KEY[key]||'Прочее';}
export function modifierTypes(definitions){
  const types=new Map();
  definitions.forEach((d,index)=>{const label=requestedModifiers[d.key];if(label&&!types.has(d.key))types.set(d.key,{...d,index,effect:label[0],unit:label[1]??d.unit,group:modifierGroup(d.key)});});
  return [...types.values()].sort((a,b)=>MODIFIER_GROUP_ORDER.indexOf(a.group)-MODIFIER_GROUP_ORDER.indexOf(b.group)||a.effect.localeCompare(b.effect,'ru'));
}

export const resourceModifiers=[
  {id:'turn_treasury_income',label:'Постоянный доход казны, G/ход'},
  {id:'turn_treasury_expense',label:'Постоянный расход казны, G/ход'},
  {id:'once_treasury_income',label:'Разовый доход казны, G'},
  {id:'once_treasury_expense',label:'Разовый расход казны, G'},
  {id:'turn_prestige_income',label:'Постоянный доход Престижа, ОП/ход'},
  {id:'turn_prestige_expense',label:'Постоянный расход Престижа, ОП/ход'},
  {id:'once_prestige_income',label:'Разовый доход Престижа, ОП'},
  {id:'once_prestige_expense',label:'Разовый расход Престижа, ОП'}
];
export const isResourceModifier=id=>/^(once|turn)_(prestige|treasury)_(income|expense)$/.test(id);
export function resourceModifierPayload(id,value){const [timing,resource,direction]=id.split('_');return {timing,resource,value:Math.abs(value)*(direction==='expense'?-1:1)};}

export const instantModifiers=[{id:'instant_population',label:'Население, чел.'},{id:'instant_development',label:'Разовое изменение развития, ур.'}];
export const isInstantModifier=id=>/^instant_(population|development)$/.test(id);
