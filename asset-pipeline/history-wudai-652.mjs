import assert from 'node:assert/strict'

// 936 年冬为局势截面。日期沿用史籍月序，不把旧历某日假作公历日。
// 生年、享年推算、未详三类严格分开。见 docs/HISTORY_WUDAI_652.md。
export function reviseWudai(roster, events, pack) {
  const rows = roster.wudai_936
  assert.deepEqual(rows.map(r => r.nationIndex), [0,1,2,3,4,5,6,7,8,9])
  const year = birthYear => ({ birthYear, age: 936 - birthYear, ageEvidence: 'year' })
  const approximate = age => ({ age, ageEvidence: 'estimated' })
  const unknown = { ageEvidence: 'unknown' }
  const heads = [
    ['石敬瑭','后晋皇帝',year(892),'在晋阳受册'],
    ['耶律德光','契丹皇帝',year(902),'契丹太祖次子'],
    ['杨溥','吴帝',approximate(35),'杨吴在位君主，徐知诰掌实权'],
    ['孟昶','后蜀皇帝',approximate(17),'孟知祥之子，934 年即位'],
    ['钱元瓘','吴越王',approximate(49),'钱镠之子'],
    ['马希范','楚王',approximate(37),'马殷之子'],
    ['刘龑','南汉皇帝',approximate(47),'在广州称帝'],
    ['王昶','闽帝',unknown,'原名王继鹏，即位后更名昶'],
    ['高从诲','南平王',approximate(45),'高季兴之子'],
    ['李彝殷','定难节度使',unknown,'李彝超之弟，935 年接掌夏州']
  ]
  heads.forEach(([name, title, age, relationNote], i) => {
    const h = rows[i].founder
    assert(h.name === name || (i === 7 && h.name === '王继鹏'))
    const surname = i === 1 ? '耶律' : name[0]
    Object.assign(h, {name, surname, given:name.slice(surname.length), title, relationNote}, age)
    if (i === 9) Object.assign(rows[i].families.find(f => f.isRuling), {surname:'李',label:'李氏'})
  })
  const office = (i, name, title, relationNote, age = unknown, earliestYear) => {
    const p = rows[i].notables.find(p => p.name === name)
    assert(p, name)
    Object.assign(p, {title, relationNote}, age)
    if (earliestYear) p.earliestYear = earliestYear
    return p
  }
  office(0,'桑维翰','权知枢密使事','石敬瑭掌书记，受册后掌枢密')
  const liu = office(0,'刘知远','侍卫军都指挥使','晋阳旧部，尚未出镇河东',year(895))
  const guo = office(0,'郭威','刘知远部属','后唐末随军至晋祠，后入刘知远幕下',year(904),937)
  const chai = office(0,'柴荣','左监门卫将军','郭威养子，后汉初受职',year(921),947)
  office(1,'耶律屋质','惕隐','会同年间任惕隐，掌宗族事务',unknown,939)
  office(1,'赵延寿','枢密使','原属后唐，入契丹后掌枢密',unknown,937)
  const xu = office(2,'徐知诰','大元帅','镇金陵，总揽吴政，后复姓李',approximate(48))
  office(2,'宋齐丘','吴臣','与徐知诰共谋吴政')
  office(2,'林仁肇','南唐将领','原为闽将，后入南唐，淮南之役见载',unknown,956)
  office(4,'水丘昭券','内都监使','主张救援福州',unknown,946)
  // 同一人兼有名臣与继任两种身份时沿用全部个人数据。新加的数值属性仅用于模拟。
  const next = (name, title, earliestYear, relationNote, age = unknown, person) => {
    const surname = name.startsWith('耶律') ? '耶律' : name[0]
    const profile = person || {gender:0,age:30,military:60,administrative:60,diplomatic:60,charisma:60,traits:[]}
    return {...profile, name, surname, given:name.slice(surname.length), role:'Successor', title,
      earliestYear, relationNote, ...age}
  }
  rows[0].successors = [
    next('石重贵','后晋皇帝',942,'石敬瑭兄子，收为养子',year(914)),
    next('刘知远','后汉皇帝',947,'由河东起兵，另建后汉',year(895),liu),
    next('刘承祐','后汉皇帝',948,'刘知远次子',year(931)),
    next('郭威','后周皇帝',951,'后汉枢密使，另建后周',year(904),guo),
    next('柴荣','后周皇帝',954,'郭威养子',year(921),chai)
  ]
  rows[1].successors = [next('耶律阮','契丹皇帝',947,'耶律德光之侄，耶律倍之子')]
  rows[2].successors = [
    next('徐知诰','受禅之君',937,'受吴禅，李昪为后来姓名',approximate(48),xu),
    next('李璟','南唐皇帝',943,'李昪长子，初名景通')
  ]
  rows[4].successors = [next('钱弘佐','吴越王',941,'钱元瓘之子',approximate(12)),
    next('钱弘倧','吴越王',947,'钱弘佐之弟'),next('钱弘俶','吴越王',948,'钱弘倧之弟')]
  rows[5].successors = [next('马希广','楚王',947,'马希范同母弟'),next('马希萼','楚王',950,'马希广之兄')]
  rows[6].successors = [next('刘玢','南汉皇帝',942,'刘龑之子，原名弘度'),next('刘晟','南汉皇帝',943,'刘玢之弟，原名弘熙')]
  rows[7].successors = [next('王曦','闽主',939,'王昶之叔，原名延羲')]
  rows[8].successors = [next('高保融','荆南节度使',948,'高从诲之子',approximate(28))]
  const jin='later_jin_936', liao='liao_936', wu='southern_tang_936', shu='later_shu_936'
  const chu='chu_936', min='min_936', yue='wuyue_936'
  const added = []
  const choice = (title, line, effectCode, isHistorical) => ({
    title, subtitle:(isHistorical?'史实路线 · ':'改写 · ')+line, effectCode, isHistorical,
    aiWeight:isHistorical?0.78:0.22
  })
  function card(id, actorSpecId, date, title, headline, body, yes, no, other={}) {
    const [triggerYear, triggerMonth, dateLabel] = date
    const prev = events.find(e=>e.id===id)
    if (!prev) assert(id.startsWith('wd643_'), 'missing original '+id)
    if (prev) assert.deepEqual(prev.scenarioIds,['wudai_936'])
    const e = {id,scenarioIds:['wudai_936'],triggerYear,triggerMonth,minDay:30,
      maxYear:triggerYear,dateLabel,title,headline,body,effectSummary:yes[1]+'。'+no[1]+'。',
      illustration:'scroll_silkroad_peace',actorSpecId,choices:[choice(...yes,true),choice(...no,false)],...other}
    if(e.requiresEvent) e.requiresHistoricalChoice=true
    if(prev) {
      for(const k of Object.keys(prev)) if(!(k in e)) delete prev[k]
      Object.assign(prev,e)
    } else added.push(e)
  }
  const founding='v3885_wd_nantang_founding', restore='wd643_wu_restore_939', jing='wd643_li_jing_943'
  const jinChange='wd643_shi_chonggui_942', invasion='wd936_liao_southward_944'
  const han='wd643_liu_zhiyuan_947', zhou='v3885_wd_guowei_later_zhou', gaoping='wd936_zhongyuan_revival'
  card(founding,wu,[937,10,'吴天祚三年冬（937 年）'],'吴主禅位与金陵受册','杨溥交出帝位，徐知诰在金陵受册',
    '徐知诰掌吴政多年，吴廷遣使到金陵授玺。新朝初号有齐、唐两说，本局依《新五代史》先称齐。徐知诰此时仍用徐姓。',
    ['奉玺至金陵','杨溥退位，徐知诰即位，国号齐','stability:'+wu+':5'],
    ['保留杨吴','杨溥留任，停止受禅及后续复姓','gold_months:'+wu+':1'])
  card(restore,wu,[939,2,'升元三年春（939 年）'],'徐知诰复姓改名','金陵朝臣议定宗庙与姓氏',
    '群臣请国主恢复李姓。徐知诰先同意复姓，继而改名昪。本局按先齐后唐的记载处理国号，不把传说中的唐室世系写入族谱。',
    ['复姓李，改名昪','原在位者改名李昪，改称南唐','stability:'+wu+':4'],
    ['仍称徐氏','保留原名与国号，停止李氏继位线','gold_months:'+wu+':1'],{requiresEvent:founding})
  card(jing,wu,[943,2,'升元七年二月（943 年）'],'李璟继位','李昪病重，金陵商议继任',
    '李昪病势加重。朝臣先请齐王李璟监国，史实中他随后继位，改元保大。闽地和湖南此时尚未由南唐取得。',
    ['奉齐王继位','李昪病逝，李璟继位','stability:'+wu+':4'],
    ['暂缓交接','保留现任，停止李璟亲政线','stability:'+wu+':-3'],{requiresEvent:restore})
  card('wd936_southern_tang_expansion',wu,[945,8,'保大三年八月（945 年）'],'建州之争','南唐军进逼建州，闽地各州去向未定',
    '闽地内争延续多年。史实中南唐攻取建州，王延政投降，但福州另有守军，不能据此认定闽地各州已尽归南唐。湖南的马氏之争还在后面。',
    ['进取建州','与闽开战，州郡归属由战局决定','war:'+wu+':'+min],
    ['暂缓入闽','不因本次选择开战，安定江南','stability:'+wu+':5'],{requiresEvent:jing,targetSpecId:min})
  card('wd643_chu_951',wu,[951,10,'保大九年秋冬（951 年）'],'湖南马氏内争','马氏宗室相争，南唐谋入长沙',
    '马希范去世后，马希广、马希萼等先后争夺湖南。史实中南唐派边镐入长沙，次年局势又变。是否介入湖南，应由眼下的局势决定。',
    ['介入湖南','与马楚开战，不预先划归湖南','war:'+wu+':'+chu],
    ['留兵江南','本次不向马楚开战','gold_months:'+wu+':1'],{requiresEvent:jing,targetSpecId:chu})
  card('v3885_wd_yanyun_aftermath',jin,[938,10,'天福三年（938 年）'],'燕云交割与岁输','兑现晋阳受册时的承诺',
    '石敬瑭在晋阳受册时已许割幽、蓟等十六州，每年另输帛三十万匹。此时讨论的是履约与岁输，不再把十六州割让一次。',
    ['依约岁输','后晋转交财货，维持两国约定','gold_months:'+jin+':-2|gold_months:'+liao+':2|pact:'+jin+':'+liao+':4'],
    ['停输备边','停止本次给付，局势趋紧','tension:10'],{targetSpecId:liao,requireAtPeace:[jin,liao]})
  card(jinChange,jin,[942,6,'天福七年六月（942 年）'],'石重贵与晋廷继承','石敬瑭病危，大臣推举年长的齐王',
    '石敬瑭曾向冯道托付幼子。冯道、景延广等认为局势不稳，需要年长的君主，转而拥立石敬瑭的侄子兼养子石重贵。新君对契丹的称谓将影响两国关系。',
    ['迎立石重贵','石敬瑭病逝，石重贵继位','stability:'+jin+':4'],
    ['另议继承','暂不交位，停止石重贵的外交争端','stability:'+jin+':-3'])
  card(invasion,liao,[944,1,'天福九年正月（944 年）'],'晋契称谓之争与南下','拒绝称臣的争端由来已久',
    '石重贵继位后向契丹称孙而不称臣。双方交涉未果，耶律德光率军南下。此时后晋仍在，攻入大梁是后来几次交锋的结果。',
    ['南下问罪','解除旧盟，两国开战','war:'+liao+':'+jin],
    ['重开交涉','暂不南下，停止刘知远另立一朝的剧情','pact:'+liao+':'+jin+':3'],
    {requiresEvent:jinChange,targetSpecId:jin,requireAtPeace:[liao,jin]})
  card(han,jin,[947,2,'天福十二年二月（947 年）'],'刘知远在晋阳称帝','契丹军入大梁后，河东另立政权',
    '史实中石重贵被迁往北方，刘知远在晋阳称帝，先沿用天福年号，入汴后才改国号汉。本局将这段政权更替合为一次选择，只交接仍受本方控制的州郡。',
    ['奉刘知远为主','石重贵离任，刘知远接管中原一方，改称后汉','stability:'+jin+':-4'],
    ['仍奉晋室','保留后晋，停止后汉和后周的交接','stability:'+jin+':2'],
    {requiresEvent:invasion,targetSpecId:liao,requireAtWar:[jin,liao],conditions:[{type:'controlsCity',specId:jin,keywords:['晋阳','太原'],minMatches:1}]})
  card(zhou,jin,[951,1,'乾祐三年冬至广顺元年正月（950–951 年）'],'后汉内变与郭威建周','从后汉宫廷内变到郭威受拥立',
    '后汉君臣猜忌加剧。史实中刘承祐兵败身亡，郭威在澶州被军士拥立，次年正月即位。本局合并这段内变和交接，不把后晋直接换成后周。',
    ['拥立郭威','刘承祐身亡，郭威接掌，改称后周','stability:'+jin+':-4'],
    ['维持后汉','刘承祐留任，停止郭威和柴荣的交接','stability:'+jin+':2'],{requiresEvent:han})
  card(gaoping,jin,[954,3,'显德元年三月（954 年）'],'高平战后的禁军整顿','柴荣检讨禁军表现',
    '史实中高平之战的对手是北汉，契丹也曾出兵。北汉未在本局单列，这里只讨论后周整军，不将南唐设为高平的敌方，也不预设本局已经取胜。',
    ['选练禁军','提高军心，支付整训开支','morale:'+jin+':9|gold_months:'+jin+':-1'],
    ['保留原制','暂缓整训，节省开支','gold_months:'+jin+':1'],{requiresEvent:zhou})
  card('v3885_wd_chairong_reforms',jin,[955,5,'显德二年（955 年）'],'显德年间的寺院与铸钱政策','后周清查寺额，并收铜铸钱',
    '柴荣在位时，朝廷裁撤未经许可的寺院，限制私度僧尼，又另令收取民间铜器以供铸钱。两道政令并非同日颁行，也不能把所有寺院等同处理。',
    ['清查寺额并收铜','增加财政收入，民心受损','gold_months:'+jin+':2|stability:'+jin+':-6'],
    ['从缓执行','减轻动荡，收入较少','stability:'+jin+':3'],{requiresEvent:gaoping})
  card('wd936_huainan_campaign',jin,[956,1,'显德三年（956 年）'],'柴荣亲征淮南','后周军围绕寿州与南唐相持',
    '显德二年末周军已经进攻淮南，次年柴荣亲征。寿州攻守反复，双方后来才议定割地。此处决定是否继续用兵，不能提前判定十四州归属。',
    ['继续用兵','与南唐交战，鼓舞军心','war:'+jin+':'+wu+'|morale:'+jin+':5'],
    ['罢兵议和','与南唐停战','peace:'+jin+':'+wu],{requiresEvent:gaoping,targetSpecId:wu})
  card('v3885_wd_later_shu_culture',shu,[941,4,'局势推演 · 941 年'],'孟昶治下的蜀中政务','成都朝廷权衡川内民生与边地开支',
    '孟昶继位数年。蜀中既需维持各地供给，也要防范边地生变。本局以此推演财政取舍，不把后来多年的刻经、营建和用兵都写成这一月的史事。',
    ['休养蜀中','缓征赋役，安定民心','stability:'+shu+':6|gold_months:'+shu+':-1'],
    ['增修边防','拨款整修防务','fortify:'+shu+':2|gold_months:'+shu+':-1'])
  card('wd936_wuyue_peace_policy',yue,[950,4,'局势推演 · 950 年'],'吴越保境与福建争端','吴越在沿海用兵与休养之间权衡',
    '此前福州曾向吴越求援，援兵与南唐军交锋。本局沿用吴越经营沿海的背景，推演是否继续介入福建争端，不把保境安民写成一纸当月颁布的家训。',
    ['保境息民','减少外线负担，安定民心','stability:'+yue+':6'],
    ['备战海疆','修筑防务，不自动向邻国开战','fortify:'+yue+':2'])
  return added
}
