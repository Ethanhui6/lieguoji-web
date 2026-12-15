// 只维护已核对的参战双方。其余时期不改默认同盟、附庸和自定义局的召集方式。
export function reviseCoalitions(events, pack) {
  const index = new Map(events.map(e => [e.id, e]))
  function event(id) {
    const e = index.get(id)
    if (!e) throw new Error('缺少事件 ' + id)
    return e
  }
  function scene(id, description, preface, groups, pairs) {
    const s = pack.scenarios.find(x => x.id === id)
    const brief = pack.briefings.find(x => x.scenarioId === id)
    const ids = new Set(s.nations.map(n => n.id))
    const seen = new Set()
    s.description = description
    brief.preface = preface
    s.openingAlliances = groups.map(([name, ...memberIds]) => {
      if (memberIds.some(x => !ids.has(x))) throw new Error('同盟成员不在剧本内 ' + id)
      return {name, memberIds}
    })
    s.openingWars = pairs.map(([attackerId, defenderId, casusBelli]) => {
      const k = [attackerId, defenderId].sort().join('/')
      if (seen.has(k) || !ids.has(attackerId) || !ids.has(defenderId) || attackerId === defenderId ||
          s.openingAlliances.some(a => [attackerId, defenderId].every(x => a.memberIds.includes(x)))) {
        throw new Error('开局交战冲突 ' + id + ' ' + k)
      }
      seen.add(k)
      return {attackerId, defenderId, casusBelli}
    })
    return brief
  }
  function revise(id, fields, choice = {}) {
    const e = event(id)
    Object.assign(e, fields)
    Object.assign(e.choices.find(c => c.isHistorical), choice)
  }
  function gate(ids, opponent) {
    for (const id of ids) event(id).requireAtWar = ['japan', opponent]
  }

  scene('thirty_years_1618',
    '1618年5月23日，布拉格的波希米亚新教贵族将两名王室总督及一名书记掷出窗外。叛乱从波希米亚开始。西班牙与荷兰仍在停战，向东则是尚未结束的波俄战争。',
    '布拉格的冲突刚刚爆发。巴伐利亚会不会出兵，西班牙与荷兰会不会重启战事，都要看接下来的抉择。',
    [['哈布斯堡两支王室', 'habsburg', 'spain']],
    [['habsburg', 'bohemia', '布拉格掷窗事件与波希米亚起义'], ['poland_1618', 'russia_1618', '波俄战争尚未结束']])
  revise('v39_ty_01_white_mountain', {
    triggerDay: 8, dateLabel: '1620年11月8日', requireAtWar: ['habsburg', 'bohemia'],
    headline: '皇帝与天主教同盟军抵达布拉格城外',
    body: '巴伐利亚公爵马克西米利安支持斐迪南二世。蒂利与布夸指挥的联军在布拉格西侧的白山与波希米亚军相遇，腓特烈五世的王位岌岌可危。',
    effectSummary: '巴伐利亚与皇帝合兵，或波希米亚守住布拉格。'
  }, {effectCode: 'war:bavaria:bohemia:0|buff:habsburg:白山大捷:22:12:1.10:0:210'})
  revise('v39_ty_02_dutch_truce_end', {
    triggerDay: 9, dateLabel: '1621年4月9日',
    title: '十二年停战期满 · 低地再起争端', headline: '西班牙与荷兰联省的停战安排行将到期',
    body: '1609年起的停战暂时中断了低地战事。双方仍在争执海外贸易和主权问题。如今是延长休战，还是恢复战争？',
    requireAtPeace: ['spain', 'netherlands']
  }, {title: '恢复对荷兰联省的战争'})

  // 波萨是地图中的单一势力。只将萨克森战事施加为当地财政负担，避免让中立的联邦全境成为战区。
  scene('seven_years_1756',
    '1756年8月29日，普鲁士入侵萨克森。奥古斯特三世兼任萨克森选侯和波兰国王，波兰立陶宛联邦本身保持中立。英国与法国已经交战，对普战争随后逐步扩大。',
    '英法海上战争已起。地图合并了萨克森与波兰，入侵萨克森用地方财政损失表现，波兰全境不会因此开战。',
    [['威斯敏斯特协定', 'prussia', 'britain'], ['法奥防御同盟', 'austria', 'france']],
    [['britain', 'france', '英法海外与欧洲海上战争']])
  revise('v39_sy_01_pirna_saxony', {
    title: '普军进入萨克森', headline: '腓特烈二世向德累斯顿进军',
    triggerMonth: 8, triggerDay: 29, dateLabel: '1756年8月29日',
    body: '英法已在海外和地中海交战。普军越过萨克森边界，选侯的军队准备向皮尔纳集中。奥军是否赶来解围，将决定普奥会在何处交战。',
    effectSummary: '萨克森遭受财政损失。继续进军会把战火引向波希米亚，波兰立陶宛联邦仍保持中立。'
  }, {title: '继续向德累斯顿进军', subtitle: '史实 · 在萨克森征集军需', effectCode: 'gold_months:poland_saxony:-1|buff:prussia:先发制人:22:10:1.14:0:210|gold_months:prussia:2.5'})
  revise('v39_sy_02_rossbach', {requireAtWar: ['prussia', 'france'], requiresHistoricalChoice: true},
    {effectCode: 'buff:prussia:罗斯巴赫神威:28:12:1.16:0:210'})
  event('v39_sy_03_leuthen').requireAtWar = ['prussia', 'austria']
  event('v39_sy_06_kunersdorf').requireAtWar = ['prussia', 'russia']
  revise('v39_sy_08_bourbon_pact', {
    title: '波旁家族盟约 · 西班牙与法国结盟',
    headline: '巴黎与马德里缔结第三次家族盟约',
    body: '法国在海外战场受挫。西班牙国王卡洛斯三世决定与法国共同防御，双方约定英国若不愿议和，西班牙将参战。葡萄牙此时仍在战争之外。',
    effectSummary: '法西结盟。英西交战与葡萄牙战事要等到次年。', requireAtWar: ['france', 'britain']
  }, {title: '签订波旁家族盟约', effectCode: 'ally:france:spain_1756|buff:spain_1756:波旁联合舰队:16:12:1.06:24:210'})
  revise('v39_sy_09_miracle_brandenburg', {
    triggerMonth: 5, triggerDay: 5, dateLabel: '1762年5月5日', requireAtWar: ['russia', 'prussia'],
    headline: '俄普在圣彼得堡议和，普鲁士有望摆脱东线困境',
    body: '伊丽莎白女皇年初去世，继任的彼得三世倾向与普鲁士和解。俄普双方在圣彼得堡谈判，瑞典另与普鲁士议和。',
    effectSummary: '俄普签约后结束战争。瑞典要到5月22日才会按汉堡和约停战。'
  }, {effectCode: 'peace:russia:prussia|pact:russia:prussia:8|buff:prussia:勃兰登堡奇迹:26:18:1.14:0:240'})
  revise('v39_sy_10_portugal_pombal', {
    requiresHistoricalChoice: true, requireAtWar: ['spain_1756', 'britain'],
    title: '葡萄牙战事 · 英葡协防', headline: '西班牙向葡萄牙施压，里斯本向英国求援',
    body: '波旁两国要求葡萄牙关闭港口，断绝与英国的往来。葡萄牙政府面临选择，既可请求英国协助抵抗，也可接受对方的条件。',
    effectSummary: '选择抵抗时西葡开战，英葡保持合作，英国继续与普鲁士结盟。'
  }, {effectCode: 'war:spain_1756:portugal_1756:0|buff:portugal_1756:伊比利亚铁壁:14:26:1.06:16:220'})
  revise('v39_sy_19_paris_treaty_1763', {triggerDay: 10, dateLabel: '1763年2月10日'},
    {effectCode: 'peace:britain:france|peace:britain:spain_1756|peace:spain_1756:portugal_1756|peace:prussia:france|gold_months:britain:5|buff:britain:日不落海权:16:16:1.06:34:280'})
  revise('v39_sy_18_hubertusburg', {triggerDay: 15, dateLabel: '1763年2月15日'},
    {effectCode: 'peace:prussia:austria|gold_months:prussia:4.5|buff:prussia:欧陆五大列强:18:18:1.10:0:260'})

  const eastern = scene('barbarossa_1941',
    '1941年6月22日，德国进攻苏联，罗马尼亚参战，意大利和克罗地亚独立国宣布对苏作战。斯洛伐克、芬兰与匈牙利的参战时间各不相同。英国已经与德国、意大利交战，英苏仍在磋商合作。',
    '苏德战争爆发，英苏开始接触。芬兰与德国有军事合作，保加利亚虽属轴心集团，仍与苏联维持外交关系。',
    [['轴心集团', 'germany', 'italy', 'romania', 'hungary', 'slovakia', 'bulgaria', 'croatia']],
    [['germany', 'ussr', '巴巴罗萨行动'], ['romania', 'ussr', '罗马尼亚参加对苏战争'],
     ['italy', 'ussr', '意大利对苏宣战'], ['croatia', 'ussr', '克罗地亚独立国对苏宣战'],
     ['germany', 'uk', '英国与德国持续交战'], ['italy', 'uk', '地中海与北非战事']])
  eastern.recommended.find(n => n.id === 'germany').tip = '开战优势持续140日，入冬前要兼顾东线距离与补给。'
  revise('v39_bb_01_operation_barbarossa', {
    effectSummary: '德苏已在交战。选择史实进程后，斯洛伐克、芬兰和匈牙利会在接下来几天分别参战。',
    requireAtWar: ['germany', 'ussr']
  }, {effectCode: 'buff:germany:巴巴罗萨奇袭:32:10:1.22:0:140|tension:25'})
  event('v39_bb_01_operation_barbarossa').choices.find(c => !c.isHistorical).effectCode = 'buff:germany:稳步穿插:18:16:1.10:0:180'
  revise('v39_bb_07_atlantic_charter_lendlease', {
    requireAtWar: ['germany', 'ussr'], title: '北极航线与援苏物资',
    headline: '英苏已于7月签署共同对德作战协定，物资运输成为新难题',
    body: '最早一批船队已经抵达苏联北部。英美代表准备前往莫斯科商议下一阶段的军需供应，英国仍须平衡北极航线与地中海战场的需要。',
    effectSummary: '选择援助苏联可增加苏方工业与财政资源，英军获得护航加成。'
  },
    {effectCode: 'ic:ussr:3|gold_months:ussr:3|buff:uk:北极护航:6:12:1.04:22:220'})

  scene('pacific_1941',
    '1941年12月7日，日军与中国正面战场及敌后部队持续交战。夏威夷的珍珠港即将遭到袭击，国际日期变更线另一侧的马来亚和菲律宾已是12月8日。日美是否开战取决于本局选择。',
    '中国的抗战仍在继续。珍珠港的决定将改变太平洋局势，英属各地、荷属东印度和澳大利亚的参战逐一结算。',
    [['中国抗日民族统一战线', 'roc', 'cpc_1941'], ['英联邦与英属战区', 'malaya_uk', 'india_uk', 'burma_uk', 'australia_ng'],
     ['日本与伪满洲国', 'japan', 'manchukuo_1941']],
    [['japan', 'roc', '中国抗日战争正面战场'], ['japan', 'cpc_1941', '华北敌后抗战']])
  for (const [id, us, effectCode] of [
    ['pearl_harbor_1941', 'usa_pacific', 'buff:japan:虎！虎！虎！海空奇袭:26:0:1.22:32:140|war:japan:usa_pacific:0|war_support:usa_pacific:25|tension:30'],
    ['v39_pf_01_pearl_harbor', 'usa', 'war:japan:usa:0|buff:japan:第一航空舰队:24:10:1.16:36:160|tension:30']
  ]) {
    revise(id, {
      headline: '夏威夷当地时间12月7日，珍珠港面临袭击',
      body: '日美谈判陷入僵局。南云忠一指挥的舰队已抵达夏威夷以北海域。太平洋两岸相差一个日历日，马来亚与菲律宾当地已是12月8日。',
      effectSummary: '史实选择使日美进入战争状态，12月8日再按各战区分别处理后续交战。',
      requireAtPeace: ['japan', us]
    }, {subtitle: '史实 · 日美开战，次日处理其他战区', effectCode})
  }
  event('pearl_harbor_1941').choices.find(c => !c.isHistorical).effectCode =
    'buff:japan:关东军北进突击:26:0:1.22:10:150|war:japan:ussr_fe:0|war:japan:mongolia:0|tension:22'
  revise('hong_kong_1941', {
    title: '香港保卫战 · 港岛登陆', headline: '日军渡过维多利亚港，守军退入港岛防线',
    body: '九龙失守后，香港守军在港岛坚持抵抗。12月18日晚，日军由九龙渡海，港岛的守军面临被分割的危险。',
    effectSummary: '战事影响英属远东防线。日泰同盟需等到12月21日。'
  }, {title: '从九龙渡海进攻港岛', subtitle: '史实 · 香港守军退守港岛', effectCode: 'buff:japan:香港攻势:20:0:1.20:18:90|tension:8'})
  revise('august_storm_1945', {
    triggerDay: 9, dateLabel: '1945 年 8 月 9 日',
    body: '8月8日，苏联通知日本，次日起双方进入战争状态。苏军将在东北亚多处展开行动，蒙古另行宣布参战。',
    effectSummary: '苏联对日宣战，东北亚当地8月9日开始作战，蒙古于8月10日参战。'
  }, {effectCode: 'buff:ussr_fe:八月风暴钢铁洪流:40:16:1.35:0:150|buff:mongolia:苏蒙越兴安岭:28:14:1.28:0:150|war:ussr_fe:japan:0|war:ussr_fe:manchukuo:0|tension:15'})
  // 军援、驼峰航线和中英联合远征不能将中国、美国或缅甸从原同盟中单独抽走。
  for (const id of ['v39_pf_05_changsha_third_victory', 'v39_pf_06_burma_expeditionary',
                    'v39_pf_08_coral_sea_port_moresby', 'v39_w2a_hump_airlift_1942']) {
    const c = event(id).choices.find(c => c.isHistorical)
    c.effectCode = c.effectCode.split('|').filter(x => !x.startsWith('ally:')).join('|')
  }
  gate(['hong_kong_1941', 'malaya_force_z_1941', 'v181_pacific_southward_blitz_1941', 'singapore_fall_1942'], 'uk_malaya')
  gate(['bataan_corregidor_1942', 'v39_w2a_bataan_corregidor'], 'philippines')
  gate(['java_sea_dutch_ei_1942', 'dutch_ei_oil_1942'], 'dutch_ei')
  gate(['imphal_kohima_1944', 'chinese_expedition_burma_1943', 'burma_myitkyina_1944'], 'uk_burma')
  gate(['saipan_marianas_1944', 'tokyo_firebombing_blockade_1945', 'midway_japan_alt_1942', 'ironbottom_sound_1942',
        'kamikaze_leyte_1944', 'okinawa_kikusui_1945', 'v181_midway_island_hopping_1942', 'v181_leyte_oil_blockade_1944',
        'tarawa_leapfrog_1943', 'marianas_turkey_shoot_1944', 'v39_w2a_hump_airlift_1942'], 'usa_pacific')
  gate(['v39_pf_02_force_z_sunk', 'v39_pf_03_singapore_fall'], 'malaya_uk')
  gate(['v39_pf_04_java_sea_oil'], 'dutch_ei')
  gate(['v39_pf_06_burma_expeditionary', 'v39_pf_16_imphal_kohima'], 'burma_uk')
  gate(['v39_pf_07_doolittle_raid', 'v39_pf_08_coral_sea_port_moresby', 'v39_pf_09_midway_miracle',
        'v39_pf_10_guadalcanal_hell', 'v39_pf_11_arsenal_of_democracy_pacific', 'v39_pf_12_yamamoto_intercept',
        'v39_pf_14_island_hopping_gilberts', 'v39_pf_17_philippine_sea_saipan', 'v39_pf_18_leyte_gulf',
        'v39_pf_19_okinawa_iwojima'], 'usa')
  event('v39_pf_07_doolittle_raid').requiresHistoricalChoice = true

  const western = scene('europe_1944',
    '1944年6月6日，英美等国部队在诺曼底登陆。意大利王国已对德国宣战，北部仍受德国与意大利社会共和国控制。芬兰正与苏联和英国交战，美国没有对芬兰宣战。保加利亚与英美交战，此时仍与苏联维持外交关系。波斯尼亚据点代表分散的游击力量，萨拉热窝当时尚未解放。',
    '西线登陆开始，东线的巴格拉季昂行动尚在准备。罗马尼亚、保加利亚和芬兰退出战争的时间与条件各不相同。',
    [['反法西斯欧洲联军', 'usa', 'uk', 'ussr', 'free_france', 'italy_south', 'yugoslav_part'],
     ['轴心集团', 'germany', 'rsi_italy', 'hungary_1944', 'romania_1944', 'bulgaria_1944']],
    [['usa', 'germany', '诺曼底登陆'], ['uk', 'germany', '西欧与意大利战线'],
     ['ussr', 'germany', '苏德战争'], ['free_france', 'germany', '解放法国'],
     ['yugoslav_part', 'germany', '南斯拉夫抵抗运动'], ['italy_south', 'germany', '意大利王国对德作战'],
     ['italy_south', 'rsi_italy', '意大利内战'], ['usa', 'rsi_italy', '意大利战场'], ['uk', 'rsi_italy', '意大利战场'],
     ['finland_1944', 'ussr', '继续战争'], ['uk', 'finland_1944', '英国对芬兰的宣战仍有效'],
     ['romania_1944', 'ussr', '东线战事'], ['hungary_1944', 'ussr', '东线战事'],
     ...['uk', 'usa'].flatMap(a => ['romania_1944', 'hungary_1944', 'bulgaria_1944'].map(b => [a, b, '与轴心成员的战争状态']))])
  // Sarajevo was still occupied. This denotes a distributed partisan base,
  // not sovereignty over the city or a fixed national capital.
  pack.scenarios.find(x => x.id === 'europe_1944').nations.find(n => n.id === 'yugoslav_part').capitalName = '波斯尼亚据点'
  western.recommended.find(n => n.id === 'germany').tip = '西线登陆与东线攻势先后到来，留意巴尔干各国的立场变化。'
  for (const [id, who, loss] of [
    ['v39_bb_19_romania_finland_exit', 'romania', '-3.5'], ['v39_e44_07_romania_bulgaria_flip', 'romania_1944', '-4']
  ]) {
    revise(id, {
      title: '八二三政变 · 布加勒斯特的抉择', headline: '米哈伊一世下令逮捕安东内斯库',
      body: '苏军突破雅西和基希讷乌一带的防线。罗马尼亚国王米哈伊一世召见安东内斯库，准备更换政府并宣布停止对盟军的作战。德国驻军仍在境内，邻国尚未转向。',
      effectSummary: '罗马尼亚宣布停战后，次日与德国发生战斗。保加利亚和芬兰的战事另行处理。',
      requireAtWar: [who, 'ussr']
    }, {title: '撤换安东内斯库，宣布停止对盟军作战', subtitle: '史实 · 罗马尼亚寻求停战',
        effectCode: 'peace:' + who + ':ussr|peace:' + who + ':uk|' + (who === 'romania_1944' ? 'peace:romania_1944:usa|' : '') + 'gold_months:germany:' + loss})
  }
  revise('v39_e44_08_finland_moscow_armistice', {
    triggerDay: 4, dateLabel: '1944年9月4日', title: '芬兰宣布停火 · 莫斯科谈判',
    headline: '赫尔辛基接受停战先决条件，芬军将首先停止射击',
    body: '芬兰准备停止对苏作战并要求德军撤离。苏方的停火令仍待执行，正式协定还须在莫斯科谈判。',
    effectSummary: '若选择停火，苏芬交火于次日停止，9月19日按停战协定结束与英国的战争状态。',
    requireAtWar: ['finland_1944', 'ussr']
  }, {title: '接受停火条件，派代表赴莫斯科', subtitle: '史实 · 芬兰先行停火', effectCode: 'gold_months:finland_1944:2.5'})
  revise('thailand_free_thai_1944', {
    body: '1944年7月，披汶政府在议会受挫后辞职。自由泰运动继续与盟军秘密联络，日军仍然驻在泰国，公开宣布此前的宣战无效还要等到战争末期。',
    effectSummary: '地下联络改善国内局势，或选择提前公开反日。'
  }, {title: '与盟军保持秘密联系', subtitle: '史实 · 不在1944年提前宣布中立', effectCode: 'stability:thailand:10'})
}
