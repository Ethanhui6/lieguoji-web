// Opening wars require two actual belligerents. A treaty or a contingent in
// an ally's force alone does not open a national front. Sources and calendar
// conventions for these two scenarios are in docs/HISTORY_ALLIANCES_642.md.
const war = (specId, otherSpecId) => ({type: 'atWar', specId, otherSpecId})
const peace = (specId, otherSpecId) => ({type: 'atPeace', specId, otherSpecId})
const alive = specId => ({type: 'nationAlive', specId})
const after = requiresEvent => ({requiresEvent, requiresHistoricalChoice: true})

function reviseChu(get, add, pack) {
  const scene = pack.scenarios.find(s => s.id === 'chu_han_206bce')
  if (!scene || scene.year !== -206 || scene.startMonth !== 5) throw new Error('Unexpected Chu-Han opening')
  Object.assign(scene, {
    subtitle: '汉元年五月 · 诸侯就国，齐地生变 · 12 势力',
    description: '诸侯四月就国。刘邦在汉中，章邯、司马欣、董翳分据关中。田荣反对项羽在齐地的分封。英布受封九江王，吴芮受封衡山王，各自统兵。吴芮与临江王共敖的辖地在这张地图上合并表示。',
    openingWars: [], openingAlliances: [], openingVassals: [],
  })
  const ch = prefix => get('v39_ch_' + prefix)
  const appointment = ch('01_dengtan')
  Object.assign(appointment, {
    title: '南郑拜将 · 韩信献策', dateLabel: '汉元年夏，出兵陈仓前',
    headline: '萧何举荐韩信，汉王在南郑拜将',
    body: '诸将东归心切。萧何追回韩信，力劝刘邦郑重拜将。韩信分析项羽的处境和关中人心，建议及早东归。出兵仍待汉王决断。',
    effectSummary: '任用韩信筹备东归，或继续在巴蜀积粮。拜将不直接开战。',
  })
  Object.assign(appointment.choices[0], {title: '拜韩信为大将', subtitle: '筹备东归关中', effectCode: 'buff:han_liu:登坛拜将:18:10:1.14:0:220'})
  const chencang = ch('02_chencang')
  delete chencang.requireAtWar
  Object.assign(chencang, {
    title: '八月出故道 · 陈仓迎战', headline: '章邯在陈仓迎战，塞王与翟王面临去留',
    body: '刘邦采用韩信之计，由故道进军关中。史书载章邯在陈仓、好畤失利后退守废丘，司马欣与董翳则先后降汉。三秦各有选择。',
    actorSpecId: 'han_liu', targetSpecId: 'yong_qin', ...after(appointment.id),
    conditions: [peace('han_liu', 'yong_qin'), alive('sai_qin'), alive('di_qin')],
    obsoleteIf: [{type: 'nationDead', specId: 'yong_qin'}],
    effectSummary: '出兵只与雍王交战，以归附表示塞、翟降汉。暂缓则继续积粮。',
  })
  Object.assign(chencang.choices[0], {title: '进军陈仓，接受塞翟归降', subtitle: '雍王抵抗，塞翟归附', effectCode: 'war:han_liu:yong_qin:0|vassal:han_liu:sai_qin|vassal:han_liu:di_qin|buff:han_liu:还定三秦:16:8:1.10:0:200'})
  Object.assign(chencang.choices[1], {title: '暂缓东进', subtitle: '互通使节，继续积粮'})
  const qi = ch('03_tianrong_qi')
  Object.assign(qi, {
    headline: '田都奔楚，田荣并齐，项羽开始面对齐地反抗',
    body: '田荣拒绝项羽安排的分封，五月击走田都，六月杀田市，七月杀田安而兼并三齐。齐地先发生内争，项羽随后才亲自北上。',
    effectSummary: '田荣整合齐地并抗拒分封，或退让。西楚亲征由后续局势决定。',
  })
  Object.assign(qi.choices[0], {title: '并三齐，抗拒分封', subtitle: '整合齐地，准备应对西楚', effectCode: 'buff:qi_tian:三齐同仇:12:18:1.06:0:210'})
  Object.assign(qi.choices[1], {effectCode: 'gold_months:qi_tian:2.5|pact:xichu:qi_tian:2'})
  const qiex = add('v642_ch_qi_campaign', qi, -205, 1, null, '汉二年正月', 'xichu', 'qi_tian', {
    title: '项羽亲征齐地', headline: '齐地反抗未平，西楚决定是否亲征',
    body: '田荣支持陈余在赵地起兵，又授印彭越。项羽北上攻齐，九江王英布称病，只派部将率少量人马随行。楚系诸侯并未全部参战。',
    effectSummary: '西楚与齐交战，或暂缓北上。九江、衡山不自动参战。',
    ...after(qi.id), conditions: [peace('xichu', 'qi_tian')],
  }, ['率军北上', '西楚与齐交战', 'war:xichu:qi_tian:0'], ['暂留彭城', '继续交涉', 'gold_months:xichu:1'])
  const yidi = ch('04_yidi_assassination')
  Object.assign(yidi, {
    title: '义帝南迁遇害', dateLabel: '汉二年冬十月（公元前 206 年）',
    headline: '义帝被迫南迁，诸侯间再生嫌隙',
    body: '项羽催促义帝迁往郴县，义帝途中遇害。史籍关于执行者的记载不一。刘邦在洛阳为义帝发丧，是此后的另一件事。',
    effectSummary: '义帝遇害会动摇西楚的威望。若保护义帝，汉王失去以此讨楚的理由。',
  })
  Object.assign(yidi.choices[0], {title: '义帝南迁途中遇害', subtitle: '诸侯质疑西楚的处置', effectCode: 'stability:xichu:-6'})
  Object.assign(yidi.choices[1], {title: '护送义帝就国', subtitle: '花费财力，安抚诸侯'})
  const luoyang = add('v642_ch_luoyang', yidi, -205, 3, null, '汉二年三月', 'han_liu', 'xichu', {
    title: '洛阳发丧 · 汉王讨楚', headline: '董公告以义帝之死，汉王号召诸侯',
    body: '汉王至洛阳，新城三老董公向他陈述义帝死事。刘邦为义帝发丧三日，告诸侯共同讨伐项羽。各地诸侯仍需自己决定是否响应。',
    effectSummary: '汉王举兵讨楚，或暂缓东进。', ...after(yidi.id),
    conditions: [peace('xichu', 'han_liu'), {type: 'eventFired', eventId: chencang.id}, {type: 'anyOf', children: [
      war('han_liu', 'yong_qin'), {type: 'nationDead', specId: 'yong_qin'},
      {type: 'occupiedRatio', specId: 'han_liu', otherSpecId: 'yong_qin', minRatio: 0.5},
    ]}],
  }, ['发丧讨楚', '汉与西楚交战', 'war:han_liu:xichu:0|buff:han_liu:兴师伐楚:14:12:1.08:0:210'], ['暂缓东进', '整顿后方', 'gold_months:han_liu:2'])
  const pengcheng = ch('05_pengcheng')
  Object.assign(pengcheng, {
    ...after(luoyang.id), conditions: [war('xichu', 'han_liu'), {type: 'eventFired', eventId: qiex.id},
      {type: 'anyOf', children: [war('xichu', 'qi_tian'), {type: 'nationDead', specId: 'qi_tian'}]}],
    title: '彭城之战', headline: '汉军入彭城，项羽率军回救',
    body: '趁项羽在外，刘邦率诸侯军进入彭城。项羽带精兵回救。史书记载的双方兵数相差悬殊，此处胜负仍由本局决定。',
  })
  for (const id of ['06_xingyang_canal', '11_chenping_fanzeng', '13_pengyue_guerrilla', '14_honggou_treaty']) {
    ch(id).conditions = [war('han_liu', 'xichu')]
  }
  Object.assign(ch('09_yan_submission'), after(ch('08_jingxing').id))
  const bu = ch('10_suihe_yingbu')
  Object.assign(bu, {
    ...after(pengcheng.id), triggerYear: -205, triggerMonth: 6, dateLabel: '彭城战后，汉二年至三年间',
    title: '随何出使九江 · 英布的选择', headline: '九江王屡次未从征，汉使前来游说',
    body: '项羽征齐时，英布称病，只遣部将领数千人同行。彭城一役，他又未亲自助楚。刘邦战败后派随何出使九江。英布若转向汉军，将面对项羽兴师问罪。',
    conditions: [war('han_liu', 'xichu'), peace('han_liu', 'jiujiang'), peace('jiujiang', 'xichu'), alive('xichu')],
    effectSummary: '英布归汉才会与楚交战。若谢绝汉使，九江自行守境。',
  })
  Object.assign(bu.choices[1], {title: '谢绝汉使，留兵自守', subtitle: '九江不参加楚汉之战', effectCode: 'gold_months:jiujiang:2|pact:xichu:jiujiang:2'})
  const gaixia = ch('15_gaixia_ambush')
  Object.assign(gaixia, {headline: '汉军围攻垓下，项羽面临突围抉择'})
  const throne = ch('18_han_empire_founding')
  Object.assign(throne, {...after(gaixia.id), conditions: [{type: 'anyOf', children: [
    {type: 'nationDead', specId: 'xichu'}, peace('han_liu', 'xichu'),
    {type: 'occupiedRatio', specId: 'han_liu', otherSpecId: 'xichu', minRatio: 0.5},
  ]}]})
  const rui = ch('17_hengshan_wurui')
  Object.assign(rui, {
    ...after(throne.id), triggerYear: -202, triggerMonth: 2, dateLabel: '汉五年，汉王即帝位后',
    title: '衡山王吴芮徙封长沙', headline: '汉廷论功，议定吴芮与南方诸地的关系',
    body: '吴芮曾率百越之兵助诸侯反秦，项羽封他为衡山王。汉廷建立后，刘邦念其旧功及部将梅鋗随军入关之功，徙封吴芮为长沙王。临江王共敖并非吴芮。',
    conditions: [peace('han_liu', 'hengshan'), peace('han_liu', 'xichu')],
    effectSummary: '接受徙封后向汉廷称臣。地图合并表示衡山与临江，关系以吴芮为主。',
  })
  Object.assign(rui.choices[0], {title: '接受徙封，向汉廷称臣', subtitle: '衡山一方归附汉廷', effectCode: 'vassal:han_liu:hengshan|gold_months:hengshan:2.5'})
  Object.assign(rui.choices[1], {title: '保留衡山旧封', subtitle: '自守荆湘'})
}

function reviseEurope(get, add) {
  const europe = id => get(id)
  const mainWar = war('france', 'russia')
  const british = war('britain', 'france')
  const peninsular = [british, war('portugal', 'france'), war('spain', 'france')]
  const east = [mainWar, war('prussia', 'france')]
  const allies = [...east, war('austria', 'france')]
  const niemen = europe('niemen_crossing_1812')
  Object.assign(niemen, {
    title: '大军团开始渡过涅曼河', headline: '法军主力在科夫诺附近渡河，俄军后撤',
    body: '6 月 24 日，法军主力开始渡河。各路军团分批行动。普鲁士辅助军编入北翼，奥地利辅助军担任南翼任务。远征总兵力并非当天集中渡河的人数。',
    conditions: [mainWar],
  })
  const vilnius = europe('vilnius_entry_1812')
  Object.assign(vilnius, {
    triggerMonth: 6, triggerDay: 28, dateLabel: '1812 年 6 月 28 日', minDay: 4,
    headline: '俄军撤离维尔纽斯，大军团面临补给压力',
    body: '巴克莱指挥的俄军第一西方集团军向内地撤退。拿破仑进入维尔纽斯，既要追击俄军，又要整顿从后方延伸而来的补给线。此时库图佐夫尚未受命统率各军。',
    ...after(niemen.id), conditions: [mainWar],
  })
  const orebro = add('v642_np_orebro_1812', niemen, 1812, 7, 18, '1812 年 7 月 18 日', 'britain', 'russia', {
    title: '厄勒布鲁和约 · 英俄恢复和平', headline: '两国同意结束名义上的敌对状态',
    body: '英国与俄国此前虽处于名义上的战争状态，实际交锋已经沉寂。双方在瑞典签署和约，恢复和平与通商。此次签约不使半岛盟国一同参加东线战事。',
    effectSummary: '确立英俄互不侵犯关系，或推迟缔约。',
    conditions: [peace('britain', 'russia'), mainWar, british], illustration: 'scroll_silkroad_peace',
  }, ['签署和约', '恢复英俄关系', 'pact:britain:russia:2'], ['暂缓签约', '各自应对法国', 'gold:britain:80'])
  const salamanca = europe('salamanca_1812')
  Object.assign(salamanca, {
    title: '萨拉曼卡会战', headline: '威灵顿伯爵与马尔蒙在萨拉曼卡附近交锋',
    body: '英葡联军与西班牙部队在萨拉曼卡附近迎战法军。马尔蒙的部队展开过远，威灵顿抓住机会反击。胜负将影响联军能否向西班牙腹地推进。',
    effectSummary: '联军获胜后可继续向东推进，或由法军稳住阵脚。', conditions: peninsular,
  })
  Object.assign(salamanca.choices[0], {title: '联军在萨拉曼卡取胜', subtitle: '法军撤退，东进道路打开'})
  add('v642_np_madrid_1812', salamanca, 1812, 8, 12, '1812 年 8 月 12 日', 'britain', 'france', {
    title: '威灵顿进入马德里', headline: '萨拉曼卡战后，联军进抵西班牙首都',
    body: '约瑟夫撤出马德里。威灵顿抵达时受到居民迎接。联军必须决定是在城内补给，还是把有限兵力用于追击。此次入城并未永久结束法国在西班牙的统治。',
    effectSummary: '选择稳定首都或继续追击。不会把马德里永久划给英国。',
    ...after(salamanca.id), conditions: [...peninsular, {type: 'anyOf', children: [
      ...['spain', 'britain', 'portugal'].map(specId => ({type: 'controlsCity', specId, keywords: ['马德里', 'Madrid'], minMatches: 1})),
      {type: 'armyNearCity', specId: 'britain', keywords: ['马德里', 'Madrid'], maxHops: 1},
    ]}],
  }, ['在马德里休整', '提振西班牙士气', 'morale:spain:12|gold:spain:120'], ['继续追击', '联军补给承压', 'gold_months:britain:-1|morale:britain:8'])
  europe('borodino_1812').conditions = [mainWar]
  const winter = europe('russian_winter_1812')
  winter.choices[0].effectCode = winter.choices[0].effectCode.replace('war:russia:france:1|', '')
  const river = europe('berezina_crossing_1812')
  Object.assign(river, {
    title: '别列津纳河 · 法军开始渡河', headline: '法军工兵在斯图坚卡附近架桥',
    body: '撤退中的法军抵达别列津纳河。埃布莱率工兵在寒冷的河水中架桥。法军能否撤出仍取决于两岸的战况。',
    effectSummary: '保护渡口组织撤离，或由俄军阻断退路。',
  })
  Object.assign(river.choices[0], {title: '架桥掩护渡河', subtitle: '争取撤离时间'})
  const riverEnd = europe('v39_np_berezina_crossing')
  Object.assign(riverEnd, {
    ...after(river.id), triggerDay: 28, dateLabel: '1812 年 11 月 28 日', conditions: [mainWar],
    title: '别列津纳河 · 两岸激战', headline: '两岸的交锋威胁仍在过河的人员',
    body: '桥梁通行之后，河两岸仍在交战。法军后卫掩护拥堵的撤退队伍，追击的俄军试图压缩渡口周围的空间。',
    effectSummary: '选择掩护撤离，或集中力量守住桥头。',
  })
  Object.assign(riverEnd.choices[0], {title: '掩护撤离', subtitle: '保持撤退秩序'})
  const tau = europe('v39_np_tauroggen_prussia')
  Object.assign(tau, {
    triggerYear: 1812, triggerMonth: 12, triggerDay: 30, dateLabel: '1812 年 12 月 30 日', minDay: 180,
    title: '陶罗根协定 · 约克军团中立', headline: '普鲁士辅助军脱离法军，柏林尚未决定转向',
    body: '约克与俄军将领迪比奇议定其部保持中立。普王起初否认曾授权约克单独行事。此时普俄尚未订立国家间同盟，普鲁士也没有向法国宣战。',
    effectSummary: '允许辅助军保持中立，或继续履行对法军约。', conditions: [mainWar, peace('france', 'prussia'), alive('russia')],
  })
  Object.assign(tau.choices[0], {title: '同意军团保持中立', subtitle: '等待普王作出决定', effectCode: 'morale:prussia:8'})
  Object.assign(tau.choices[1], {title: '维持对法军约', subtitle: '不启动普俄结盟进程', effectCode: 'pact:prussia:france:2|gold:prussia:120'})
  const kalisz = add('v642_np_kalisz_1813', tau, 1813, 2, 28, '1813 年 2 月 28 日', 'prussia', 'russia', {
    title: '卡利什条约 · 普俄结盟', headline: '普鲁士与俄国商定共同对法',
    body: '陶罗根事件后，普鲁士王室与俄国展开谈判。双方在二月底议定同盟，约定共同出兵。何时与法国正式交战仍待决定。',
    effectSummary: '普鲁士与俄国结盟。此举本身不向法国宣战。', illustration: 'scroll_silkroad_peace',
    ...after(tau.id), conditions: [mainWar, peace('france', 'prussia'), peace('prussia', 'russia')],
  }, ['签署普俄同盟条约', '准备共同对法', 'ally:russia:prussia'], ['拒绝结盟', '维持与法国的和平', 'pact:prussia:france:2'])
  const prussia = europe('prussia_liberation_1813')
  Object.assign(prussia, {
    ...after(kalisz.id), conditions: [mainWar, peace('france', 'prussia'), peace('prussia', 'russia')],
    title: '普王发布《告我国民书》', headline: '普俄结盟后，普王号召臣民参加对法战争',
    body: '腓特烈·威廉三世在布雷斯劳发布文告，动员臣民参与对法战争。铁十字勋章已于此前设立。此时决定是否把结盟变为正式参战。',
    effectSummary: '普鲁士可以向法国宣战，或保持盟约但暂不参战。',
  })
  Object.assign(prussia.choices[0], {title: '出兵对法', subtitle: '普鲁士与法国交战', effectCode: 'war:prussia:france:0|buff:prussia:普鲁士解放战争:28:18:1.18:0:180|morale:prussia:25'})
  Object.assign(prussia.choices[1], {title: '暂不对法开战', subtitle: '保留普俄同盟，暂缓出兵'})
  const sweden = europe('sweden_coalition_1813')
  const stockholm = add('v642_np_sweden_treaty_1813', sweden, 1813, 3, 3, '1813 年 3 月 3 日', 'sweden', 'britain', {
    title: '斯德哥尔摩条约 · 英瑞结盟', headline: '英国同意资助瑞典，双方商定在欧洲大陆合作',
    body: '英国承诺给予瑞典财政支持并支持瑞典对挪威的要求。瑞典则答应向欧洲大陆派兵。签约当日不等于瑞军已在德意志或丹麦交战。',
    effectSummary: '接受英国补助并结盟，或继续保持距离。', illustration: 'scroll_silkroad_peace',
    conditions: [british, peace('britain', 'sweden'), peace('sweden', 'france')],
  }, ['接受英国补助', '缔结英瑞同盟', 'ally:britain:sweden|gold:sweden:240'], ['拒绝结盟', '暂不向大陆派兵', 'gold:sweden:80'])
  Object.assign(sweden, {
    title: '瑞典王储抵达德意志', headline: '王储卡尔·约翰率部进入瑞属波美拉尼亚',
    body: '英瑞缔约后，瑞典王储卡尔·约翰抵达施特拉尔松德。北方诸军如何协同仍待商议。北德对法行动与丹麦战事分开处理。',
    ...after(stockholm.id), targetSpecId: 'france', obsoleteIf: [{type: 'nationDead', specId: 'france'}],
    conditions: [british, peace('france', 'sweden'), peace('britain', 'sweden')],
    effectSummary: '瑞典参加对法战事，或暂缓出兵。丹麦不自动参战。',
  })
  Object.assign(sweden.choices[0], {title: '向德意志派兵', subtitle: '瑞典参加对法战事', effectCode: 'war:sweden:france:0|buff:sweden:北德协同:22:16:1.15:18:150'})
  Object.assign(sweden.choices[1], {title: '暂留北欧', subtitle: '暂缓大陆战事', effectCode: 'gold:sweden:150'})
  const truce = europe('armistice_plaswitz_1813')
  Object.assign(truce, {
    triggerDay: 4, dateLabel: '1813 年 6 月 4 日', conditions: [...east, peace('austria', 'france')],
    title: '普莱斯维茨停战 · 奥地利调停', headline: '法国与俄普两国暂时休战，奥地利推动谈判',
    body: '法军与俄普联军同意暂时休战。梅特涅推动各方谈判，奥地利在争取调停的同时继续备战。短期休战并未终结战争。',
    effectSummary: '双方整顿兵力等待和谈，或接受长期和解。和解会终止俄普与法国的战争。',
  })
  Object.assign(truce.choices[0], {title: '暂歇战事，继续谈判', subtitle: '奥地利保持备战，等待和谈结果'})
  Object.assign(truce.choices[1], {title: '接受全面和解', subtitle: '俄普与法媾和，奥地利不再介入', effectCode: 'unlock_war:france:russia|peace:france:russia|peace:france:prussia|pact:france:austria:5|stability:france:16'})
  const austria = europe('austria_coalition_1813')
  Object.assign(austria, {
    title: '布拉格谈判破裂 · 奥地利转向', headline: '梅特涅调停未果，维也纳选择是否正式对法参战',
    body: '布拉格谈判未能达成和约。外交大臣梅特涅建议奥地利站到俄普一方，奥皇弗朗茨一世面临是否向法国宣战的决定。',
    ...after(truce.id), conditions: [...east, peace('austria', 'france'), peace('austria', 'russia')],
    effectSummary: '奥地利与俄国结盟并向法国宣战，或继续保持和平。',
  })
  Object.assign(austria.choices[0], {effectCode: 'ally:russia:austria|war:austria:france:0|buff:austria:波希米亚大军团:24:20:1.12:0:180'})
  const dresden = europe('dresden_1813')
  Object.assign(dresden, {...after(austria.id), conditions: allies})
  const leipzig = europe('leipzig_nations_1813')
  Object.assign(leipzig, {...after(austria.id), conditions: allies,
    title: '莱比锡会战打响', headline: '俄、普、奥联军向莱比锡附近的法军发起进攻',
    body: '拿破仑在莱比锡集结兵力。首日激战尚未决定胜负，法军仍有机会争取突围。其他国家能否参战要看各自的决定。',
    effectSummary: '联军持续施压，或法军夺回主动。'})
  Object.assign(leipzig.choices[0], {title: '联军持续施压', subtitle: '多线进攻牵制法军', effectCode: 'buff:austria:莱比锡会战:16:12:1.06:0:55|buff:prussia:多线策应:14:10:1.08:0:55'})
  const retreat = europe('v39_np_leipzig_nations')
  Object.assign(retreat, {...after(leipzig.id), conditions: allies, triggerDay: 19, dateLabel: '1813 年 10 月 19 日',
    title: '莱比锡会战 · 法军撤离', headline: '法军退出莱比锡，联军决定如何追击',
    body: '激战数日后，法军撤出莱比锡。白埃尔斯特河桥过早被毁，部分法军与盟军被留在河东。联军面临追击或整顿的选择。',
    effectSummary: '联军追击或暂缓行动。此事不会替奥地利再次宣战。'})
  Object.assign(retreat.choices[0], {title: '继续追击', subtitle: '向莱茵河方向推进', effectCode: 'buff:austria:联军追击:16:12:1.10:0:90'})
  Object.assign(retreat.choices[1], {title: '整顿联军', subtitle: '等待补给', effectCode: 'gold_months:austria:2'})
  const holstein = add('v642_np_holstein_1813', sweden, 1813, 12, null, '1813 年 12 月', 'sweden', 'denmark', {
    title: '北方军转向荷尔斯泰因', headline: '丹麦辅助军北撤，瑞典王储向北施压',
    body: '莱比锡战后，丹麦辅助军由北德退向本土。瑞典王储转兵北上，丹军在博恩赫韦德和泽黑施泰特附近迎战。是否继续推进将影响丹麦能否保住挪威。',
    effectSummary: '瑞典与丹麦直接交战，或放弃追击。此处以双方在北德的实际交锋为准。',
    ...after(sweden.id), conditions: [war('sweden', 'france'), war('denmark', 'britain'), peace('denmark', 'sweden'),
      {type: 'eventFired', eventId: retreat.id}],
  }, ['继续北上', '瑞典与丹麦交战', 'war:sweden:denmark:0'], ['暂缓北上', '放弃向丹麦施压', 'pact:sweden:denmark:2'])
  const kiel = europe('treaty_of_kiel_1814')
  Object.assign(kiel, {
    ...after(holstein.id), conditions: [war('sweden', 'denmark'), war('denmark', 'britain')],
    title: '基尔和约 · 丹麦放弃对挪威的王权', headline: '丹麦分别与瑞典、英国议和，挪威的归属仍有变数',
    body: '丹麦国王在条约中放弃对挪威的权利，转予瑞典国王。挪威人随后召开制宪会议。条约并未使瑞典立即接管全部挪威领土。',
    effectSummary: '丹麦退出法丹同盟，与瑞典、英国停战。王权的转让不会按比例切割丹麦本土。', illustration: 'scroll_silkroad_peace',
  })
  Object.assign(kiel.choices[0], {title: '签署和约', subtitle: '退出法丹同盟，与瑞典和英国停战', effectCode: 'peace:sweden:denmark|peace:britain:denmark'})
  const vitoria = europe('vitoria_spain_1813')
  Object.assign(vitoria, {conditions: peninsular, title: '维多利亚会战', headline: '联军击败约瑟夫的军队',
    body: '威灵顿率领的联军在西班牙北部的维多利亚击败约瑟夫与茹尔当，法军向比利牛斯山方向撤退。边境要塞仍待争夺。',
    effectSummary: '联军获胜后可向边境推进，或由法国加强防御。'})
  Object.assign(vitoria.choices[0], {title: '维多利亚取胜', subtitle: '向边境推进'})
  const aftermath = europe('v39_np_peninsula_vitoria')
  Object.assign(aftermath, {...after(vitoria.id), triggerMonth: 7, dateLabel: '1813 年 7 月', conditions: peninsular,
    title: '维多利亚战后 · 边境要塞', headline: '联军围困潘普洛纳与圣塞瓦斯蒂安',
    body: '维多利亚战后，法军主要部队向边境退却，潘普洛纳和圣塞瓦斯蒂安仍由法军据守。威灵顿需要在围城与守住山口之间分派兵力。',
    effectSummary: '继续围困要塞，或暂停推进。'})
  delete aftermath.triggerDay
  Object.assign(aftermath.choices[0], {title: '围困要塞', subtitle: '保持对边境的压力', effectCode: 'buff:britain:边境围城:12:12:1.04:0:90|gold_months:france:-1'})
  Object.assign(aftermath.choices[1], {title: '暂停推进', subtitle: '休整部队', effectCode: 'gold_months:britain:1'})
  const pyrenees = europe('pyrenees_peninsula_1813')
  Object.assign(pyrenees, {...after(aftermath.id), triggerDay: 25, dateLabel: '1813 年 7 月 25 日', conditions: peninsular,
    title: '比利牛斯山战役', headline: '苏尔特试图解围，联军转入山地防御',
    body: '法军从山口发动攻势，试图为边境要塞解围。联军后撤重整，争夺山地通道。此时战事仍集中在边境地区。',
    effectSummary: '联军阻击或法军解围。'})
  Object.assign(pyrenees.choices[0], {title: '阻止法军解围', subtitle: '联军稳住山口'})
  europe('lutzen_bautzen_1813').conditions = east
  const champagne = europe('paris_defense_1814')
  Object.assign(champagne, {conditions: east, title: '六日战役开端 · 尚波贝尔', headline: '拿破仑反击分散的联军',
    body: '法军在尚波贝尔击败奥尔苏菲耶夫的俄军。布吕歇尔所部兵力分散，法军得到继续反击的机会。'})
  Object.assign(champagne.choices[0], {title: '在尚波贝尔反击', subtitle: '打击分散的联军'})
  Object.assign(europe('six_days_campaign_1814'), {...after(champagne.id), conditions: east, triggerDay: 14, dateLabel: '1814 年 2 月 14 日',
    title: '六日战役 · 沃尚反击', headline: '法军在沃尚迎击布吕歇尔',
    body: '尚波贝尔、蒙米赖和蒂耶里堡交锋后，法军在沃尚再次击退布吕歇尔。接下来的决定将影响法国东北部战局。'})
  const ligny = europe('ligny_quatre_bras_1815')
  Object.assign(ligny, {...after('elba_return_1815'), conditions: [war('france', 'prussia'), british]})
  Object.assign(europe('hundred_days_waterloo_1815'), {...after(ligny.id), conditions: [war('france', 'prussia'), british]})
  const trade = europe('continental_system_crack_1812')
  Object.assign(trade, {...after(orebro.id), conditions: [british, mainWar, peace('russia', 'britain')],
    title: '英俄恢复贸易 · 大陆封锁出现裂缝', headline: '英俄和约签订后，海运往来逐渐恢复',
    body: '英俄两国恢复和平后，英国可以通过海路支援仍在抵抗法军的俄国。此时普鲁士辅助军仍编入大军团北翼，英普公开合作尚待局势转变。',
    effectSummary: '英国可向俄国提供支援，也可保留资源用于本土防务。'})
  Object.assign(trade.choices[0], {title: '向俄国提供支援', subtitle: '恢复海运往来', effectCode: 'lend_lease:britain:russia:10:3|buff:britain:海运贸易:6:8:1.0:24:180'})
  const holy = europe('holy_alliance_1815')
  Object.assign(holy, {
    title: '俄、奥、普缔结神圣同盟', headline: '三国君主在巴黎签署同盟文件',
    body: '亚历山大一世倡议由各国君主依据基督教原则彼此援助。奥皇与普王同意签署。英国并非这份文件的签署方，稍后的四国同盟另有条约。',
    conditions: [alive('prussia'), alive('austria'), alive('russia'), peace('russia', 'austria'), peace('russia', 'prussia'), peace('austria', 'prussia')],
  })
}

export function reviseAlliances(all, pack) {
  const additions = []
  const map = new Map(all.map(e => [e.id, e]))
  const get = id => {
    const event = map.get(id)
    if (!event) throw new Error('Missing 638 event ' + id)
    return event
  }
  function add(id, source, triggerYear, triggerMonth, triggerDay, dateLabel, actorSpecId, targetSpecId, content, historical, alternate) {
    const result = {
      id, scenarioIds: [...source.scenarioIds], triggerYear, triggerMonth, minDay: 1, maxYear: triggerYear,
      ...(triggerDay ? {triggerDay} : {}), dateLabel, actorSpecId, targetSpecId,
      illustration: source.illustration, obsoleteIf: [{type: 'nationDead', specId: targetSpecId}],
      ...content,
      choices: [historical, alternate].map(([title, subtitle, effectCode], i) => ({
        title, subtitle, isHistorical: i === 0, effectCode, aiWeight: i === 0 ? 0.75 : 0.25,
      })),
    }
    if (map.has(id)) {
      const prev = get(id)
      if (prev.scenarioIds.join() !== result.scenarioIds.join()) throw new Error('Unexpected 638 event collision ' + id)
      return Object.assign(prev, result)
    }
    additions.push(result)
    map.set(id, result)
    return result
  }
  reviseChu(get, add, pack)
  reviseEurope(get, add)
  return additions
}
