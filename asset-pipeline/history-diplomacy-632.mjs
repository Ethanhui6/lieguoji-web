// Keep archival IDs stable. Bilateral entries here must not expand a treaty
// into a declaration by every signatory. Sources in docs/HISTORY_DIPLOMACY_632.md.
export function reviseDiplomacy(events, pack) {
  const indexed = new Map(events.map(e => [e.id, e]))
  const scenario = id => {
    const s = pack.scenarios.find(row => row.id === id)
    if (!s) throw new Error('缺少剧本 ' + id)
    return s
  }
  const update = (id, changes = {}, choice = {}) => {
    const e = indexed.get(id)
    if (!e) throw new Error('缺少外交事件 ' + id)
    Object.assign(e, changes)
    Object.assign(e.choices.find(c => c.isHistorical), choice)
    return e
  }
  const after = requiresEvent => ({requiresEvent, requiresHistoricalChoice: true})
  const bilateral = event => {
    for (const c of event.choices) {
      c.effectCode = c.effectCode.split('|').map(op =>
        op.replace(/^(war:[^:]+:[^:]+):1$/, '$1:0')).join('|')
    }
  }
  const remove = (e, unwanted) => {
    const c = e.choices.find(c => c.isHistorical)
    c.effectCode = c.effectCode.split('|').filter(op => !unwanted.includes(op)).join('|')
  }

  // 1914 年德法、奥俄的宣战日与比利时、英国参战分开。避免把罗马尼亚提前拉进六月战局。
  const schlieffen = update('schlieffen_1914', {
    title: '比利时中立危机 · 英国的最后通牒',
    headline: '德军已向法国宣战，西线战事是否扩大到比利时？',
    body: '8月2日，德国要求军队从比利时过境。比利时政府拒绝通行。德国3日向法国宣战，4日进入比利时。英国要求德国尊重比利时中立，通牒期满后向德国宣战。',
    effectSummary: '若越过比利时边界，德国将与比利时和英国交战。若转向东线，比利时仍可保持中立。',
    triggerDay: 4, requireAtWar: ['germany', 'france'], targetSpecId: 'belgium',
    obsoleteIf: [{type: 'nationDead', specId: 'belgium'}],
  }, {
    title: '进入比利时（史实）', subtitle: '比利时抵抗，英国向德国宣战',
    effectCode: 'buff:germany:施里芬突击:26:0:1.25:0:100|war:germany:belgium:0|war:britain:germany:0|tension:28',
  })
  bilateral(schlieffen)
  update('liege_belgium_1914', {
    ...after('schlieffen_1914'), triggerDay: 5, requireAtWar: ['germany', 'belgium'],
    effectSummary: '比利时可继续抵抗、争取英国支援，也可以和德国单独停战。',
  })
  update('marne_1914', {...after('schlieffen_1914'), requireAtWar: ['germany', 'france']})
  update('tannenberg_1914', {requireAtWar: ['germany', 'russia']})
  update('ottoman_entry_1914', {
    triggerDay: 29, title: '黑海事件 · 奥斯曼的抉择',
    headline: '黑海危机可能把奥斯曼帝国卷入战争',
    body: '10月29日，奥斯曼舰队袭击俄国黑海港口。俄国于11月2日宣战，英国和法国在11月5日跟进。事件和各国正式宣战相隔数日。',
    effectSummary: '选择介入将引发俄国和英法的外交回应。维持中立可避免这轮宣战。',
  }, {
    effectCode: 'ally:germany:ottoman|buff:ottoman:达达尼尔炮台:8:28:1.0:18:150|tension:12',
  })
  for (const id of ['gallipoli_1915', 'v39_w1_gallipoli_1915']) {
    update(id, {...after('ottoman_entry_1914'), requireAtWar: ['britain', 'ottoman']})
  }
  for (const id of ['italy_london_1915', 'bulgaria_joins_cp_1915', 'romania_entry_1916', 'greece_entente_1917']) {
    bilateral(update(id))
  }
  update('brusilov_1916', {
    requireAtWar: ['russia', 'austria_hungary'],
    body: '1916年6月，俄军西南方面军发起进攻，奥匈军队损失严重。罗马尼亚仍在与协约国谈判，到8月才决定参战。',
    effectSummary: '俄国获得阶段性的进攻加成，罗马尼亚的参战由8月的外交抉择决定。',
  }, {subtitle: '俄军西南方面军发动攻势', effectCode: 'buff:russia:勃鲁西洛夫渗透:32:12:1.20:0:150'})
  update('romania_entry_1916', {triggerDay: 27})
  update('armistice_1918', {
    triggerDay: 11, requireAtWar: ['germany', 'france'],
    body: '1918年11月11日，德国与协约国代表在贡比涅森林签署停战协定。当天上午十一时，西线停火。正式和约仍待谈判。',
    effectSummary: '执行停战将结束德国与法国、英国及比利时的交战，英法获得重建资金。',
  }, {effectCode: 'peace:germany:france|peace:germany:britain|peace:germany:belgium|morale:britain:25|morale:france:25|gold:britain:400|gold:france:400'})

  // 1936 与 1939 共用这一选择。9 月 3 日的回应以已选分支及尚在交战为前提。
  update('anschluss_1938', {
    title: '德国吞并奥地利',
    headline: '德军越过奥地利边境',
    body: '3 月 11 日，奥地利总理舒施尼格在德国施压下辞职。12 日德军进入奥地利。历史上，奥地利新政府在 13 日签署并入德国的法律。',
    effectSummary: '游戏从德军入境之日处理这次吞并。接受并入会将奥地利各州转交德国，抵抗则会使双方进入战争。',
    triggerDay: 12,
  }, { title: '并入德国（史实）', subtitle: '奥地利失去独立，德国接管各州' })
  const poland = update('fall_weiss_1939', {
    triggerDay: 1, headline: '波兰遭到入侵，英法要求德国撤军',
    body: '1939年9月1日，德国入侵波兰。英法要求德国撤军，至9月3日才先后向德国宣战。意大利此时保持非交战状态。',
    effectSummary: '若德波战事持续到9月3日，史实路线下英法将向德国宣战。改走谈判路线会取消这次响应。',
  }, {
    subtitle: '德波交战，英法等待德国回应撤军要求',
    effectCode: 'buff:germany:闪电战·白色方案:32:0:1.18:0:120|fortify_line:france:germany:斯特拉斯堡/梅斯/南锡/科尔马/贝尔福:9|fortify_line:germany:france:萨尔布吕肯/弗赖堡/卡尔斯鲁厄/科隆/特里尔:6|neutral:switzerland:1|war:germany:poland:0|law:germany:econ_war|tension:25',
  })
  Object.assign(poland.choices.find(c => !c.isHistorical), {
    title: '接受调停，暂停战事（架空）', subtitle: '停止对波兰的进攻，重开谈判',
    effectCode: 'peace:germany:poland|tension:-8',
  })
  update('poland_partition_1939', after('fall_weiss_1939'))
  update('phony_war_atlantic_1939', {requireAtWar: ['uk', 'germany']})

  // 两种朝鲜战争开局。六月的半岛冲突、美国介入和十月志愿军入朝是三个独立节点。
  update('v3879_cw_peninsula_flashpoint_1950', {
    triggerDay: 25, dateLabel: '1950年6月25日',
    body: '6月25日，朝鲜人民军越过三八线，朝鲜战争爆发。联合国安理会当天通过第82号决议，要求停火并撤回三八线以北。',
  })
  update('korean_war_1950', {
    ...after('v3879_cw_peninsula_flashpoint_1950'),
    triggerDay: 27, dateLabel: '1950年6月27日', title: '朝鲜战争 · 美国宣布支援韩国',
    actorSpecId: 'usa', targetSpecId: 'korea_north', requireAtWar: ['korea_north', 'korea_south'],
    headline: '联合国安理会建议会员国援助韩国',
    body: '两天前，朝鲜人民军越过三八线。6月27日，杜鲁门宣布美军支援韩国。安理会同日通过第83号决议，建议会员国提供援助。',
    effectSummary: '美国可直接介入半岛战争，也可限于外交斡旋。苏联、中国、日本和北约其他成员不会随之自动参战。',
    obsoleteIf: [{type: 'nationDead', specId: 'korea_north'}, {type: 'nationDead', specId: 'korea_south'}],
  }, {title: '美国直接介入（史实）', subtitle: '支援韩国，参与半岛战事', effectCode: 'war:usa:korea_north:0|tension:10'})
  Object.assign(indexed.get('korean_war_1950').choices.find(c => !c.isHistorical), {
    title: '推动停火谈判（架空）', subtitle: '美国暂不介入交战', effectCode: 'tension:-4',
  })
  const yalu = update('inchon_yalu_1950', {
    ...after('korean_war_1950'), triggerDay: 19, requireAtWar: ['usa', 'korea_north'],
    title: '志愿军跨过鸭绿江', headline: '半岛战事向北推进，中国决定是否出兵',
    body: '10月19日，中国人民志愿军开始入朝。志愿军与韩军10月25日首次交战，11月初在云山与美军交战。入朝和直接交火并非同一天。',
    effectSummary: '选择入朝后，若半岛战事仍在持续，志愿军将分阶段投入交战。边境戒备分支不会强制参战。',
  }, {title: '志愿军入朝（史实）'})
  remove(yalu, ['war:prc:usa:1', 'war:prc:usa:0'])
  update('changjin_lake_1950', {...after('inchon_yalu_1950'), requireAtWar: ['prc', 'usa'], triggerDay: 27,
    dateLabel: '1950年11月27日'})
  const treaty = update('japan_boom_1951', {
    body: '1951年9月8日，旧金山和约与日美安保条约签署。两项条约在1952年4月28日生效。日本的安保安排独立于北大西洋公约组织。',
    effectSummary: '日本获得工业和财政收益。选择签约后，史实路线下于次年4月建立双边防务关系。',
  })
  remove(treaty, ['ally:usa:japan'])

  const korea = scenario('korean_1950')
  korea.openingAlliances = [{name: '联合国军与韩国', memberIds: ['usa_un', 'rok']}]
  korea.openingWars = [
    {attackerId: 'dprk', defenderId: 'rok', casusBelli: '朝鲜战争 · 半岛战事'},
    {attackerId: 'usa_un', defenderId: 'dprk', casusBelli: '联合国军已介入半岛战事'},
    {attackerId: 'vietminh_1950', defenderId: 'french_ic_1950', casusBelli: '印度支那战争 · 越北战事持续'},
  ]
  korea.description = '1950年10月19日，朝鲜战争已持续近四个月，联合国军和韩军越过三八线，战事向北推进。中国人民志愿军开始入朝。苏联提供援助，日本承担后勤，两者均未以参战国身份加入半岛地面战争。'
  const entry = update('v39_kr_05_pva_cross_yalu', {
    triggerDay: 19, requireAtWar: ['dprk', 'rok'],
    title: '入朝抉择 · 鸭绿江两岸', headline: '联合国军北进，志愿军集结于鸭绿江边',
    body: '1950年10月19日，中国人民志愿军开始入朝。10月25日与韩军首次交战，11月初在云山与美军交战。是否介入，将改变后续战局。',
    effectSummary: '入朝后依战局分阶段交战。留守边境则提供援助，不会自动卷入战斗。',
  }, {title: '志愿军入朝（史实）', subtitle: '支援朝鲜，按战局决定后续交战'})
  delete entry.requiresEvent
  delete entry.requiresHistoricalChoice
  remove(entry, ['ally:prc:dprk', 'war:prc:usa_un:0', 'war:prc:rok:0'])
  for (const id of ['v39_kr_06_unsan_chongchon', 'v39_kr_07_chosin_reservoir']) {
    update(id, {...after(entry.id), requireAtWar: ['prc', 'usa_un']})
  }
  const orders = update('v39_kr_09_japan_procurement_boom', {requireAtWar: ['dprk', 'usa_un']})
  delete orders.requiresEvent
  delete orders.requiresHistoricalChoice
  remove(orders, ['ally:japan_sc:usa_un'])
  const border = update('v39_kr_13_vietminh_border_campaign', {
    requireAtWar: ['vietminh_1950', 'french_ic_1950'],
    effectSummary: '既有的印度支那战事进入新阶段。越盟可争取更多补给，法军也可收缩防线。',
  })
  remove(border, ['war:vietminh_1950:french_ic_1950:0'])
  remove(update('v39_kr_17_prc_first_five_year'), ['ally:prc:ussr'])
  const armistice = update('v39_kr_19_panmunjom_armistice', {
    triggerDay: 27, requireAtWar: ['dprk', 'rok'],
    body: '1953年7月27日，朝鲜人民军、中国人民志愿军和联合国军方面在板门店签署停战协定。协定划定军事分界线与非军事区，韩国没有单独签字。停战并不等于缔结和平条约。',
  }, {title: '执行停战协定（史实）', subtitle: '沿军事分界线停火，设立非军事区'})
  delete armistice.requiresEvent
  delete armistice.requiresHistoricalChoice

  // 跨国经济合作不构成共同参战义务。欧盟是剧本中的合并势力，避免把它当成单独的北约成员。
  const modern = scenario('modern_2025')
  modern.openingAlliances = [{name: '北大西洋公约组织', memberIds: ['usa', 'uk', 'canada', 'poland', 'turkey']}]
  modern.openingWars = [{attackerId: 'russia', defenderId: 'ukraine', casusBelli: '俄乌战争持续'}]
  remove(update('v39_m25_03_eu_strategic_autonomy'), ['ally:eu:poland'])
  remove(update('v39_m25_07_aukus_indo_pacific'), ['ally:usa:australia'])
}
