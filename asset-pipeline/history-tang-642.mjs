// Rebuilt from the 632 catalogue. See docs/HISTORY_TANG_642.md for sources and date conventions.
// Retain the seven original indices, event IDs and the old successor order in existing saves.
export function reviseTang(roster, events, pack) {
  const scene = 'tang_755'
  const rows = roster[scene]
  if (!rows || rows[0]?.founder?.name !== '李隆基' || ![7, 8].includes(rows.length)) {
    throw new Error('Unexpected Tang roster')
  }
  if (rows.length === 8 && rows[7].founder.name !== '安禄山') throw new Error('Tang index 7 is already in use')
  // This scenario lives in HistoricalScenarios.swift, not the JSON expansion.
  if (pack?.scenarios?.some(s => s.id === scene)) throw new Error('Conflicting Tang scenarios')
  function minister(name, update) {
    const item = rows[0].notables.find(p => p.name === name)
    if (!item) throw new Error('Missing minister ' + name)
    Object.assign(item, update)
  }
  minister('郭子仪', {title:'九原太守', relationNote:'起兵后领朔方军', birthYear:697, deathYear:781})
  minister('李光弼', {title:'朔方将领', relationNote:'天宝十五载领河东军，出井陉', earliestYear:756, deathYear:764})
  minister('张巡', {title:'真源令', relationNote:'天宝十五载起兵，后守雍丘、睢阳', birthYear:708, age:48, earliestYear:756, deathYear:757})
  minister('封常清', {title:'安西节度使', relationNote:'起兵之际入朝，奉命赴东京募兵'})
  minister('颜真卿', {title:'平原太守', relationNote:'与常山颜杲卿相应'})
  minister('哥舒翰', {relationNote:'河陇边将，后奉命守潼关'})
  minister('李嗣业', {title:'安西将领', relationNote:'安西军中任职'})
  minister('仆固怀恩', {title:'朔方将领', relationNote:'朔方军中任职'})
  const heir = rows[0].successors.find(p => p.name === '李亨')
  if (!heir) throw new Error('Missing Li Heng')
  Object.assign(heir,{title:'唐肃宗', relationNote:'唐玄宗之子，原为皇太子'})
  // Only a unique declared clan qualifies. Do not create a separate bloodline for the army.
  function person(surname, given, title, age, stats, role, relationNote, years={}) {
    const [military,administrative,diplomatic,charisma]=stats
    return {name:surname+given,surname,given,title,age,gender:0,military,administrative,
      diplomatic,charisma,traits:[],role,relationNote,...years}
  }
  const shi = person('史','思明','范阳将领',51,[86,72,67,74],'WarCommander','随安禄山起兵，统领河北部众',{deathYear:761})
  const qing = person('安','庆绪','范阳将领',28,[71,56,52,62],'WarCommander','安禄山之子',{deathYear:759})
  rows[7] = {
    nationIndex:7,
    founder:person('安','禄山','范阳节度使',52,[88,73,83,85],'Ruler','兼领平卢、河东，起兵时尚未称帝',{deathYear:757}),
    successors:[
      {...qing,role:'Successor',title:'燕主',earliestYear:757},
      {...shi,role:'Successor',title:'燕主',earliestYear:759},
      person('史','朝义','燕主',32,[73,60,55,63],'Successor','史思明之子',{earliestYear:761,deathYear:763}),
    ],
    notables:[shi,qing],
    families:[
      {surname:'安',label:'营州安氏',influence:86,relationToRuler:70,isRuling:true},
      {surname:'史',label:'营州史氏',influence:74,relationToRuler:56,isRuling:false},
    ],
    parties:[], familyRelations:[],
    power:{...rows[0].power,industryIndex:1.15,manpowerScale:1.35,startingArmies:6,maxArmies:12,
      fleetCount:0,shipsPerFleet:0,navalPowerBonus:0,warSupport:65,stateTraits:['WellTrained']},
  }

  const map = new Map(events.map(e=>[e.id,e])), added=[]
  const tang='tang', fan='anlushan', hui='uyghur', bo='tibet', zhao='nanzhao'
  const pair=[tang,fan], origin='anshi_755', pass='mawei_mutiny_756', crown='tongguan_lingwu_756'
  const hold=(specId,...keywords)=>({type:'controlsCity',specId,keywords,minMatches:1})
  const near=(specId,...keywords)=>({type:'armyNearCity',specId,keywords,maxHops:1})
  const any=(...children)=>({type:'anyOf',children})
  const fighting=(specId,otherSpecId)=>({type:'atWar',specId,otherSpecId})
  const route=requiresEvent=>({requiresEvent,requiresHistoricalChoice:true})
  const civil={...route(origin),requireAtWar:pair}
  const titleOf=(y,m,d)=>y+'年'+m+'月'+(d?d+'日':'')
  function set(id, date, actor, target, title, headline, body, normal, other, gate={}) {
    const [y,m,d,label]=date
    let row=map.get(id)
    if (!row) {
      if(!id.startsWith('tang637_')) throw new Error('Missing Tang record '+id)
      row={id,scenarioIds:[scene],illustration:'scroll_anshi_755'}
      map.set(id,row)
      added.push(row)
    }
    if (row.scenarioIds.length!==1||row.scenarioIds[0]!==scene) throw new Error('Not Tang-specific '+id)
    const choices=[normal,other].map(([title,subtitle,effectCode],i)=>({
      title,subtitle:(label?.includes('局势推演')?(i?'另一选择 · ':'推演 · '):(i?'改写 · ':'史实路线 · '))+subtitle,effectCode,isHistorical:i===0,aiWeight:i?0.22:0.78
    }))
    const illustration = row.illustration === 'scroll_yancheng_1140' ? 'scroll_anshi_755' : row.illustration
    // No stale target, peace or victory guards from unrelated pre-637 cards.
    for (const key of Object.keys(row)) delete row[key]
    Object.assign(row,{id,scenarioIds:[scene],triggerYear:y,triggerMonth:m,...(d?{triggerDay:d}:{}),
      minDay:Math.max(0, Math.round((Date.UTC(y,m-1,d||1)-Date.UTC(755,11,16))/86400000)),maxYear:y,dateLabel:label||titleOf(y,m,d),title,headline,body,
      effectSummary:normal[1]+'。'+other[1]+'。',illustration,actorSpecId:actor,targetSpecId:target,choices,...gate})
  }

  set(origin,[755,12,16,'天宝十四载十一月初九（755 年 12 月 16 日）'],fan,tang,
    '安禄山起兵范阳','范阳军与唐廷决裂',
    '安禄山以讨杨国忠为名，自范阳起兵南下。史思明从军。安禄山还未在洛阳称帝，消息传到朝廷尚需数日。',
    ['继续南下','范阳军南进，唐廷征调朔方军','buff:anlushan:范阳南下:14:0:1.08:0:90|stability:tang:-8|mobilize_front:tang:洛阳/长安:2:60'],
    ['停止南下，重开谈判','范阳军与唐廷停战，后续平叛线中止','peace:anlushan:tang|stability:tang:-2'],
    {requireAtWar:pair})
  set('changshan_yan_756',[756,1,0,'天宝十五载初（756 年）'],tang,fan,
    '常山、平原举义','河北各郡面临抉择',
    '常山颜杲卿、平原颜真卿起兵响应朝廷。河北郡县的态度反复变化。郭子仪和李光弼还要设法打通道路。',
    ['联络河北州郡','唐军在河北获得响应','morale:tang:8|buff:tang:河北响应:6:8:1:0:60'],
    ['收拢部众','退守要地，暂不向东扩展','buff:tang:河东固守:0:12:1:0:60'],civil)
  set(pass,[756,7,15,'天宝十五载六月十四（756 年 7 月 15 日）'],tang,fan,
    '马嵬驿之变','西行途中，随驾军士哗变',
    '关中告急。玄宗西行，随驾军士在马嵬驿发难。史载杨国忠死于兵变，杨贵妃殒命，太子李亨随后与玄宗分途。',
    ['分兵北上','杨国忠退场，李亨北上，仍须具备灵武即位条件','stability:tang:-6|morale:tang:5'],
    ['护送朝廷同行','保留杨国忠，取消灵武即位分支','stability:tang:-3|gold_months:tang:-1'],
    {...civil,conditions:[any(hold(fan,'长安','潼关'),near(fan,'长安'))]})
  set(crown,[756,8,12,'至德元载七月十二（756 年 8 月 12 日）'],tang,fan,
    '灵武即位','朔方将吏劝太子即位',
    '长安已经失守。太子李亨抵达灵武，群臣劝进。历史上李亨在此即位，遥尊入蜀的李隆基为太上皇，改元至德。',
    ['李亨在灵武即位','李亨接掌唐廷，李隆基仍在世','stability:tang:6|morale:tang:8'],
    ['仍奉玄宗号令','李隆基继续在位，不触发新朝勤王','gold_months:tang:1'],
    {...route(pass),requireAtWar:pair,conditions:[hold(fan,'长安'),hold(tang,'灵武','灵州')]})
  set('v181_tang_shuofang_rally_756',[756,9],tang,fan,
    '朔方军会师','郭子仪、李光弼奉诏勤王',
    '肃宗在灵武重整朝廷。郭子仪、李光弼所部是唐廷倚重的力量。此时两京归属仍取决于战况。',
    ['调朔方军勤王','调动现有部队，提振士气','mobilize_front:tang:灵武/灵州:2:60|morale:tang:8'],
    ['就地固守','增强防守，保留各地兵力','buff:tang:守备:0:8:1:0:90'],
    {...route(crown),requireAtWar:pair,conditions:[hold(tang,'灵武','灵州')]})
  set('sui_yang_757',[756,3,0,'天宝十五载春（756 年）'],tang,fan,
    '张巡守雍丘','江淮北面的交通受到威胁',
    '真源令张巡起兵，与贾贲等守雍丘。此地位于开封以东，向东南便是睢阳，关系江淮往来的道路。',
    ['据守雍丘','增强唐军短期防守','buff:tang:雍丘守备:0:9:1:0:80'],
    ['后撤整编','保留军需','gold_months:tang:1'],civil)
  set('v39_tg_suiyang_zhangxun',[757,5,0,'至德二载（757 年）'],tang,fan,
    '睢阳告急','张巡、许远面对围城之困',
    '睢阳扼守江淮通道。张巡、许远合力守城，城中粮食渐尽。历史上睢阳终告失守，本局能否守住仍看战况。',
    ['协守睢阳','增强防守并消耗军需','buff:tang:睢阳守备:0:18:1:0:100|gold_months:tang:-1'],
    ['增援睢阳','调现有部队驰援','mobilize_front:tang:睢阳:2:90'],
    {...civil,conditions:[hold(tang,'睢阳'),near(fan,'睢阳')]})
  set('uyghur_cavalry_757',[757,9,0,'至德二载秋（757 年）'],hui,tang,
    '回纥援军入关','唐廷请回纥协同反攻',
    '回纥可汗遣叶护领兵助唐。此时两京尚待争夺，援军的到来不会直接改变城池归属。',
    ['同意出兵','回纥与唐结盟，对范阳军参战','ally:tang:uyghur|war:uyghur:anlushan:0|morale:tang:8'],
    ['暂不参战','保留回纥兵力','gold_months:uyghur:1'],
    {...civil,requireAtPeace:[tang,hui],conditions:[any(hold(fan,'长安'),hold(fan,'洛阳'))]})
  set('xiangjisi_changan_757',[757,10,0,'至德二载秋（757 年）'],tang,fan,
    '长安城南的决战','郭子仪等准备向长安推进',
    '历史上唐军与回纥援军会战于香积寺附近，随后收复长安。眼下长安仍在敌手，能否进城要看交战结果。',
    ['进取长安','动员现有部队并提高士气','mobilize_front:tang:长安:3:90|morale:tang:10'],
    ['暂缓推进','保存兵力，增强防守','buff:tang:整军:0:8:1:0:60'],
    {...civil,conditions:[hold(fan,'长安')]})
  set('luoyang_recovery_757',[757,12,0,'至德二载冬（757 年）'],tang,fan,
    '东都战局','长安已在唐廷控制下，东都仍待收复',
    '历史上唐军先取长安，继而东进洛阳。本局东都仍由敌方掌握，不能提前宣告收复。',
    ['东进洛阳','向东都调兵','mobilize_front:tang:洛阳:2:90|morale:tang:6'],
    ['休整关中','充实军需','gold_months:tang:1'],
    {...civil,conditions:[hold(tang,'长安'),hold(fan,'洛阳')]})

  const first='tang637_an_qingxu', next='tang637_shi_siming', last='tang637_shi_chaoyi'
  set(first,[757,1,0,'至德二载初（757 年）'],fan,tang,
    '范阳军内变','安庆绪与安禄山的亲信发生冲突',
    '安禄山病重，父子失和。史载安庆绪一方与严庄等谋划更换首领，此后安庆绪继位。',
    ['拥立安庆绪','安禄山身亡，安庆绪接掌部众','stability:anlushan:-10'],
    ['维持原有统属','安禄山留任，后续两次夺位中止','morale:anlushan:-6'],civil)
  set(next,[759,4,0,'乾元二年春（759 年）'],fan,tang,
    '安史两部争权','史思明与安庆绪争夺主导权',
    '史思明曾向唐廷归降，之后复叛。邺城解围后，史思明兼并安庆绪所部，诸军统属随之改变。',
    ['推史思明为主','安庆绪身亡，史思明接掌部众','stability:anlushan:-8|morale:anlushan:6'],
    ['仍奉安庆绪','安庆绪留任，取消史朝义夺位','morale:anlushan:-6'],
    {...route(first),requireAtWar:pair})
  set(last,[761,4,0,'上元二年春（761 年）'],fan,tang,
    '史朝义夺位','史氏父子之间的矛盾激化',
    '史思明和儿子史朝义发生冲突。史实中史思明死于此次内变，此后各地将领对史朝义的号令并不一致。',
    ['史朝义接掌诸军','史思明身亡，史朝义接掌部众','stability:anlushan:-12'],
    ['仍奉史思明','史思明继续统领诸军','morale:anlushan:-6'],
    {...route(next),requireAtWar:pair})
  set('heishuo_fanzhen_763',[763,3,0,'广德元年春（763 年）'],tang,null,
    '河朔善后','如何安置归附的将领',
    '史实中史朝义兵败后，唐廷让部分原属叛军的将领继续统领当地军政。眼下双方已经停战或范阳军已失去根据地，朝廷须权衡地方治理。',
    ['就地安置','减轻动荡，节省开支','stability:tang:6|gold_months:tang:1'],
    ['改派官吏','增加开支，强化治理','gold_months:tang:-1|tech:tang:state:20'],
    {...route(origin),conditions:[any({type:'nationDead',specId:fan},{type:'atPeace',specId:tang,otherSpecId:fan})]})

  set('tibet_hexi_crisis_760',[760,8,0,'上元年间（760 年起）'],bo,tang,
    '陇右边防告急','吐蕃东进，唐军面临多线压力',
    '安史乱起后，唐军从西北抽调兵力。吐蕃逐步向陇右、河西扩张，各城归属随战局变化。',
    ['向陇右推进','吐蕃与唐交战','war:tibet:tang:0|morale:tibet:6'],
    ['保持接触','与唐议定互不侵犯','pact:tibet:tang:2'],{requireAtPeace:[bo,tang]})
  set('tibet_hexi_763',[763,10,0,'广德元年秋（763 年）'],bo,tang,
    '吐蕃进逼关中','唐蕃战线向东延伸',
    '历史上吐蕃一度进入长安。此处只按在局形势调兵，不直接改变两国边界。',
    ['向关中进军','吐蕃调集军队','mobilize_front:tibet:长安:2:75|morale:tibet:6'],
    ['暂停进兵','唐蕃停战','peace:tibet:tang'],{requireAtWar:[bo,tang]})
  set('tibet_changan_763',[763,11,0,'广德元年冬（763 年）'],tang,bo,
    '长安再陷','郭子仪奉命收集散兵',
    '吐蕃已经控制长安。唐廷要重新组织力量，能否收复城池仍看战局。泾阳与回纥的交涉发生在两年之后。',
    ['整军收复长安','唐军向长安调兵','mobilize_front:tang:长安:2:75|morale:tang:6'],
    ['暂守外线','加强防守','buff:tang:外线守备:0:10:1:0:60'],
    {requireAtWar:[bo,tang],conditions:[hold(bo,'长安')]})
  set('v39_tg_guozhiyi_uyghur',[765,10,0,'永泰元年秋（765 年）'],tang,hui,
    '泾阳交涉','郭子仪与回纥将领相见',
    '历史上仆固怀恩引吐蕃、回纥等部南下。郭子仪在泾阳与回纥交涉，促使回纥转而与唐军合力对付吐蕃。',
    ['与回纥修好','唐回结盟，回纥加入对吐蕃的战事','peace:tang:uyghur|ally:tang:uyghur|war:uyghur:tibet:0'],
    ['暂不结盟','唐军加强防守','buff:tang:泾阳守备:0:12:1:0:60'],
    {requireAtWar:[tang,bo],conditions:[fighting(tang,hui)]})
  set('tang_two_tax_760',[763,6,0,'广德年间（763 年起）'],tang,null,
    '战后转运','刘晏整顿漕运和盐政',
    '战乱令关中运输困难，唐廷需要疏通江淮至关中的转运渠道。刘晏先后整顿漕运、盐务等事务，此处合并为一项财政选择。',
    ['整顿转运','补充国库，发展经济','gold_months:tang:2|tech:tang:economy:30'],
    ['暂缓改革','维持地方稳定','stability:tang:4'])
  set('anxi_lonely_army_766',[766,9,0,'大历初年（766 年起）'],tang,bo,
    '西域音问渐疏','河西交通受阻，安西、北庭面临孤立',
    '唐廷与西域驻军的陆路联系逐渐困难。史载驻军长期坚守，不能据此预断本局各镇仍能守住多少年。',
    ['支援西域诸镇','消耗军需，鼓舞士气','gold_months:tang:-1|morale:tang:8'],
    ['固守内地','加强内地防守','buff:tang:内地守备:0:10:1:0:90'],
    {conditions:[hold(tang,'安西','庭州')]})
  set('nanzhao_alliance_756',[756,6,0,'天宝末年（756 年）'],zhao,bo,
    '南诏与吐蕃','洱海地区的外交选择',
    '南诏在安史乱前已与吐蕃结好。剧本在此让双方决定是否继续合作，并不把这一年当作结盟之始。',
    ['延续合作','巩固南诏与吐蕃的关系','ally:tibet:nanzhao'],
    ['保持距离','优先维持本地秩序','stability:nanzhao:4'],{requireAtPeace:[zhao,bo]})
  set('nanzhao_tianbao_756',[756,11,0,'756 年冬 · 局势推演'],zhao,tang,
    '剑南边防','战乱之中，西南诸地面临粮运压力',
    '天宝年间唐军曾多次进兵南诏。北方战事发生后，双方怎样部署西南边防取决于本局形势。',
    ['稳固边防','南诏加强守备','buff:nanzhao:边防守备:0:10:1:0:90'],
    ['重开边市','双方获得贸易收入','gold_months:nanzhao:1|gold_months:tang:1'],{requireAtPeace:[zhao,tang]})
  set('v39_tg_nanzhao_alliance',[770,4,0,'770 年 · 局势推演'],zhao,bo,
    '南诏与诸镇往来','南诏权衡与周边势力的关系',
    '南诏仍需考虑与吐蕃、唐廷的往来。此处只处理当下的物资和边防安排，苍山会盟另有其时。',
    ['往来互市','增加贸易收入','gold_months:nanzhao:1|gold_months:tibet:1'],
    ['收紧边境','提升守备','buff:nanzhao:洱海守备:0:10:1:0:60'],{requireAtPeace:[zhao,bo]})
  set('nanzhao_reconcile_768',[794,2,0,'贞元十年（794 年）'],tang,zhao,
    '苍山会盟','唐使与南诏重议关系',
    '在剑南西川节度使韦皋推动下，唐使与南诏王异牟寻在苍山会盟。历史上两国由此重归于好。',
    ['与南诏会盟','唐诏修好并结盟','peace:tang:nanzhao|ally:tang:nanzhao|morale:nanzhao:4'],
    ['继续观望','暂不结盟','gold_months:nanzhao:1'])
  set('yuanhe_revival_772',[817,11,0,'元和十二年冬（817 年）'],tang,null,
    '淮西战局','李愬谋取蔡州',
    '历史上李愬自文城进兵，乘雪夜进入蔡州，擒获吴元济。此处以整军与财政支出表现平藩进程，不强制改变城池归属。',
    ['进兵蔡州','付出军需，鼓舞士气','gold_months:tang:-1|morale:tang:10'],
    ['重议招抚','降低开支','gold_months:tang:1'])
  set('guiyijun_hexi_776',[848,6,0,'大中二年（848 年）'],tang,bo,
    '沙州起事','张议潮组织沙州军民',
    '历史上沙州军民借吐蕃内乱起事，河西各州此后陆续归唐。多年的进程不能合为一日，也不能预先决定本局城池归属。',
    ['支持沙州起事','唐军士气提高，吐蕃在河西承压','morale:tang:8|morale:tibet:-6'],
    ['暂缓响应','保存军需','gold_months:tang:1'],{conditions:[hold(bo,'敦煌','沙州')]})
  // Regional records with no corroborated day retain a period label; commercial choices are simulations.
  const trade=(id,date,actor,target,title,subtitle,body)=>set(id,date,actor,target,title,subtitle,body,
    ['维持往来','双方获得贸易收入','gold_months:'+actor+':1|gold_months:'+target+':1'],
    ['减少往来','本地稳定提高','stability:'+actor+':3'],{requireAtPeace:[actor,target]})
  trade('bohai_haidong_758',[758,4,0,'758 年 · 局势推演'],'bohai',tang,
    '渤海与唐廷','往来的使团沟通东北与中原','渤海在大钦茂时期与唐朝保持往来。上京营建、迁都的具体年代另有考证，本局不在这个月份强制迁都。')
  trade('abbasid_silkroad_759',[759,7,0,'759 年 · 局势推演'],'abbasid',tang,
    '西域商路','中亚的往来随局势变化','怛罗斯战后，中亚的政治格局不断变化。造纸术向西传播经历了漫长的过程，此处不设单一传入日期。')
  trade('abbasid_baghdad_trade_765',[765,4,0,'765 年 · 局势推演'],'abbasid',tang,
    '商旅往来','往来货物经中亚转运','商贸往来取决于路途是否通畅。此处只体现贸易收益，西境据点不等同于巴格达。')
  trade('v39_tg_bohai_silla_sea',[762,6,0,'762 年 · 局势推演'],'bohai','silla',
    '东北亚海路','沿岸商旅往返','渤海与新罗之间既有交往也有竞争。海上贸易受当时两国关系影响。')
  return added
}
