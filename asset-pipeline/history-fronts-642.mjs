// 42.3.7. Keep save IDs stable and keep each opening's own Shanghai prerequisite.
// See docs/HISTORY_FRONTS_642.md for dates, sources and the limits of the model.
export function reviseFronts(all, pack) {
  const byId = new Map(all.map(e => [e.id, e]))
  const get = id => {
    const event = byId.get(id)
    if (!event) throw new Error('缺少战区事件 ' + id)
    return event
  }
  const both = id => {
    const e = get(id)
    if (!e.scenarioIds.includes('china_1937')) e.scenarioIds.push('china_1937')
    return e
  }
  const war = otherSpecId => ({type: 'atWar', specId: 'japan', otherSpecId})
  const at = (specId, ...keywords) => ({type:'controlsCity', specId, keywords, minMatches:1})
  const near = (...keywords) => ({type:'armyNearCity', specId:'japan', keywords, maxHops:2})
  const any = (...children) => ({type:'anyOf', children})
  const after = requiresEvent => ({requiresEvent, requiresHistoricalChoice:true})
  const response = (e, i, title, subtitle, effectCode) => {
    Object.assign(e.choices[i], {title, subtitle, effectCode})
    if (i === 0) e.effectSummary = subtitle
  }

  // The 1931 opening has both the Xi'an decision and the option of earlier
  // cooperation. The July order may coordinate supplies, never settle a civil war.
  const july = get('marco_polo_1937')
  july.body = '史实中，七月七日夜卢沟桥附近发生冲突，第二十九军在宛平一带抵抗日军进攻。若本局拒签塘沽协定且战事仍在，华北沿用既有部队，不重复生成开战兵力。'
  response(july, 0, '动员抗战',
    '南京方面参加对日战事。国共已达成协商且没有交战时才开放通行和补给，改编另议。',
    ['war:japan:roc:0', 'lock_war:japan:roc:1945',
      'deploy_army:roc:北平/天津/南京:22000:Infantry:第二十九军北平守军',
      'mobilize_front:roc:北平/天津/郑州:3:70',
      'assault_city:japan:roc:北平/天津:30000:Infantry:日军华北驻屯部队',
      'law:roc:econ_war', 'law:roc:draft_extensive', 'buff:roc:全面抗战动员:14:22:1.05:0:200',
      'tension:25', 'united_front:uf_china_1931:本局抗日协作:roc:japan:roc,cpc:coordinate'].join('|'))
  response(july, 1, '局部交涉', '局势仍然紧张，不自动割地或停战，不按原定方案启动改编。', 'tension:10')
  get('v3904_c37_lugouqiao').choices[1].subtitle = '保留开局协作，加强江淮防务。淞沪与改编不按原方案展开。'

  const shanghai = get('songhu_1937')
  for (const c of shanghai.choices) {
    // The event already requires an active war. Do not call the whole alliance.
    c.effectCode = c.effectCode.split('|')
      .filter(x => !/^(war:japan:roc:|ally:|ic:|mobilize_front:(sichuan|guangxi):|morale:(sichuan|guangxi):)/.test(x)).join('|')
  }
  response(shanghai, 0, '增援上海', '调集守军支援上海，日军从海上增援，双方进入持续作战。', shanghai.choices[0].effectCode)
  response(shanghai, 1, '分段防守', '加强京沪之间的防御，日军仍会从海上增援。', shanghai.choices[1].effectCode)
  const east = get('v3904_c37_songhu')
  Object.assign(east, after('v3904_c37_lugouqiao'), {
    title:'八一三淞沪会战', headline:'上海战事扩大，双方陆续增援',
    body:'八月十三日，上海战事扩大。此后双方持续增兵，战斗逐渐扩展到上海周边。日军在杭州湾北岸的登陆属于十一月的战事。',
  })
  for (const e of [shanghai, east]) {
    e.conditions = [war('roc'), at('roc','上海','吴淞','宝山')]
    if (e === shanghai) e.conditions.unshift({type:'eventFired',eventId:'marco_polo_1937'})
  }
  response(east, 0, '增兵上海', '日军从海上增援，守军调集部队，加强防御。', east.choices[0].effectCode)
  response(east, 1, '封锁长江口', '舰队前往上海，陆上作战重心留在华北。', east.choices[1].effectCode)
  const warehouse = get('v39_c37_sihang_warehouse')
  Object.assign(warehouse, {
    title:'四行仓库保卫战', headline:'谢晋元等奉命掩护守军撤退',
    body:'十月二十六日，谢晋元奉命率四百余名官兵留守闸北。守军在苏州河北岸的四行仓库坚持四昼夜，对外号称“八百壮士”。',
    conditions:[war('roc'), at('roc','上海','闸北','吴淞'), near('上海','吴淞','苏州')]
  })
  response(warehouse, 0, '留守掩护', '鼓舞守军士气，暂时加强防守。', 'morale:roc:12|buff:roc:四行仓库守备:0:18:1:0:60')
  response(warehouse, 1, '随主力撤出', '收拢守军，暂时加强机动。', 'buff:roc:京沪预备:0:10:1.06:0:60')
  const bay = get('v3904_c37_jinshanwei')
  Object.assign(bay, {
    title:'杭州湾金山卫登陆', headline:'杭州湾北岸出现新的战线',
    body:'十一月五日，日军在金山卫一带登陆，威胁淞沪守军侧后。国民政府是否宣布移驻重庆，取决于此后的战局与决定。',
  })
  response(bay, 0, '从杭州湾登陆', '上海战事向南扩展，此时不发放内迁收益。',
    'naval_stage:japan:杭州:12:杭州湾舰队|amphibious_assault:japan:roc:杭州:24000:Infantry:日军第十军登陆部队')

  const earlierBay = get('chongqing_factory_move_1937')
  response(earlierBay, 1, '调集预备队', '支付军费，增援杭州湾一带的守军。',
    earlierBay.choices[1].effectCode.split('|').filter(x => !x.startsWith('ic:')).join('|'))
  for (const e of [earlierBay, bay]) {
    e.conditions = [war('roc'), at('roc','杭州','嘉兴','金山卫','上海')]
    if (e === earlierBay) e.conditions.unshift({type:'eventFired', eventId:shanghai.id})
  }

  const added = []
  const moveId = 'v642_c37_chongqing_1937'
  if (!byId.has(moveId)) {
    const entry = structuredClone(get('nanjing_chongqing_relocation_1937'))
    Object.assign(entry, {id: moveId, scenarioIds:['china_1937'], minDay:136, ...after(east.id),
      obsoleteIf:[{type:'nationDead',specId:'japan'}]})
    delete entry.forbidsEvent
    byId.set(moveId,entry)
    added.push(entry)
  }
  for (const id of ['nanjing_chongqing_relocation_1937','v181_nanjing_chongqing_1937',moveId]) {
    const move = get(id)
    move.conditions = [war('roc'),
      any(near('南京','上海','苏州','杭州'), at('japan','上海','苏州','杭州')),
      any(at('roc','重庆'), {type:'allOf',children:[
        at('sichuan','重庆'), {type:'atPeace',specId:'roc',otherSpecId:'sichuan'}
      ]})]
    move.body = '十一月二十日，国民政府发表移驻重庆办公宣言。部分机关先在武汉办公，内迁分阶段进行。此处处理驻地和工业转移，不将川康的土地直接并入南京方面。'
    response(move, 0, '组织内迁', '获得战时驻地支持，支付迁移费用，后方工业得到补充。',
      'spirit:roc:spirit_chongqing_war_capital:0|gold_months:roc:-2|ic:roc:12')
    response(move, 1, '暂缓迁移', '加强原有防务，不领取内迁收益。', 'fortify:roc:3')
  }

  const reform = 'china_red_army_reorganization_1937'
  for (const id of ['hundred_regiments_1940','v181_hundred_regiments_1940','v3904_c37_hundred_regiments']) {
    const e = get(id)
    Object.assign(e, after(reform), {conditions:[war('cpc'),
      any(at('japan','北平','天津','大同','张家口'),near('大同','太原','平型关','忻口'))]})
  }
  const north = get('jinchaji_guerrilla_1938')
  Object.assign(north, after(reform), {
    maxYear:1938, conditions:[war('cpc'),any(at('japan','北平','大同','太原'),near('太原','石家庄','保定'))],
    title:'晋察冀根据地建设', headline:'华北各部商议敌后工作',
    body:'八路军进入华北后，晋察冀军区在五台山一带建立。进入一九三八年，根据地继续组织地方武装和抗日政权。'
  })
  // A refusal to reorganize the northern army is not a decision about the
  // southern guerrillas. Recheck their own political and military situation.
  const south = get('new_fourth_army_1939')
  south.conditions = [war('cpc'), {type:'atPeace',specId:'roc',otherSpecId:'cpc'},
    any(at('japan','南京','上海'),near('镇江','南京'))]

  // Share geographically equivalent events. The 1931 elapsed-day limits
  // would otherwise suppress month-only events until after their last year.
  const nanking = both('nanjing_defense_1937')
  nanking.minDay = 147
  response(nanking, 0, '组织守城', '提高抗战意愿与守军士气，暂时加强防守。',
    'war_support:roc:18|morale:roc:16|law:roc:econ_war|buff:roc:南京防务:0:24:1:0:90')
  response(nanking, 1, '分批撤出', '收拢现有部队，暂时增强机动。', 'buff:roc:皖赣整备:0:12:1.08:0:90')
  const xuzhou = both('xuzhou_yellow_river_1938')
  Object.assign(xuzhou, {
    minDay:316, maxYear:1938, title:'徐州会战 · 主力转移', headline:'徐州一带面临合围，守军商议去留',
    body:'五月中旬，日军从南北两面逼近徐州，中国军队主力陆续撤出。五月十九日，日军占领徐州。本局是否失守仍取决于战况。',
    conditions:[war('roc'),any(at('japan','徐州','滕县','蚌埠'),near('徐州','台儿庄','滕县'))]
  })
  response(xuzhou, 0, '转移主力', '保存兵力，短期增强机动和防守。', xuzhou.choices[0].effectCode)
  response(xuzhou, 1, '在淮北反击', '增强短期攻势并支付军费。', xuzhou.choices[1].effectCode)
  const aid = get('wuhan_soviet_aid_1938')
  Object.assign(aid, {
    maxYear:1938, title:'武汉防务与苏联援华', headline:'武汉战事扩大，后方筹措援助',
    body:'中国在此前已获得苏联援助。武汉会战期间，中苏航空人员参与防空。战事能否持续，仍要看本局的武汉控制权与对外关系。',
    conditions:[war('roc'),{type:'atPeace',specId:'roc',otherSpecId:'ussr_fe'},
      at('roc','武汉','汉口','武昌'),any(near('武汉','九江','安庆'),at('japan','九江','安庆','合肥'))]
  })
  response(aid,0,'争取援助','补充经费和工业，暂时增强防御。',aid.choices[0].effectCode)
  const canton = get('v3904_c37_guangzhou_landing')
  Object.assign(canton, {
    title:'大亚湾登陆', headline:'广州面临来自东面的威胁',
    body:'十月十二日，侵华日军在大亚湾一带登陆，向广州方向推进。史实中广州在十月二十一日失守，武汉三镇则在十月下旬相继失守。'
  })
  response(canton, 0, '向广州增兵', '日军开辟华南战场，武汉局势另行判断。',
    'naval_stage:japan:广州:14:日军华南舰队|amphibious_assault:japan:roc:广州:28000:Infantry:日军第二十一军')
  response(canton, 1, '暂缓登陆', '保留现有兵力，转向休整。', 'stability:japan:3')
  const pass = get('v39_c37_kunlun_pass_1939')
  Object.assign(pass, {
    title:'桂南会战 · 昆仑关', headline:'桂南各部商议反攻',
    body:'日军占领南宁后，白崇禧部署反攻。十二月十八日，杜聿明指挥第五军进攻昆仑关。守军能否夺回关隘，取决于本局战况。',
    triggerDay:18, dateLabel:'1939 年 12 月 18 日',
    conditions:[war('roc'),{type:'nationAlive',specId:'guangxi'}, {type:'atPeace',specId:'roc',otherSpecId:'guangxi'},
      any(near('南宁','昆仑关'), at('japan','南宁','钦州'))]
  })
  response(pass, 0, '协同桂军反攻', '暂时增强参战各部的攻势。', 'buff:roc:桂南反攻:20:12:1.05:0:90|buff:guangxi:桂南支援:12:16:1.06:0:90')
  response(pass, 1, '转入守势', '桂军加强防务。', 'buff:guangxi:桂南守备:0:20:1:0:90')
  const wuhan = both('v181_wuhan_stalemate_1938')
  Object.assign(wuhan,{minDay:475,headline:'日军已控制武汉地区的重要城市',
    body:'史实中，武汉三镇于十月下旬相继失守，战事逐渐转入相持阶段。本局仅在日方实际控制武汉、汉口或武昌时处理战线延长的影响。'})
  response(wuhan,0,'转向长期相持','日方承受补给压力，南京方面士气提高。',
    'remove_spirit:japan:spirit_kwantung_rail_blitz|spirit:japan:spirit_overextended_china_quagmire:0|morale:roc:20|war_support:japan:-18')
  response(wuhan,1,'继续向西进攻','加重日方的财政和补给负担，守军增修防务。',
    'spirit:japan:spirit_overextended_china_quagmire:0|gold_months:japan:-3|war_support:japan:-16|fortify:roc:5')
  const zaoyi = both('zaoyi_zhang_zizhong_1940')
  Object.assign(zaoyi, {
    title:'枣宜会战 · 鄂北防务', headline:'第五战区在襄枣一带作战',
    body:'张自忠在史实中率部渡过襄河，于五月十六日在宜城南瓜店附近殉国。这里记录史实经过，局中将领的生死仍随战况变化。',
    conditions:[war('roc'),any(near('襄阳','宜城','随州','枣阳'),at('japan','襄阳','宜城','随州','枣阳'))]
  })
  response(zaoyi,0,'坚守鄂北','加固防线，提高士气和抗战意愿。',
    'fortify:roc:5|morale:roc:26|war_support:roc:18|buff:roc:鄂北防务:16:30:1.05:0:180')
  response(zaoyi,1,'调集援军','加强襄阳方向的支援，暂时提高机动能力。',
    'buff:roc:鄂北增援:12:14:1.16:0:100|mobilize_front:roc:襄阳/宜城:2:60')
  both('xuefeng_1945').minDay = 2825
  return added
}
