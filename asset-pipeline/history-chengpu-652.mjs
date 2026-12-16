// 42.4.4 — 《左传》以鲁君纪年。日序只用于安排游戏节奏，史书干支不硬套公历日。
// 632 剧本由 HistoricalScenariosExpansionV23 定义，不在 v39 剧本镜像中。
export function reviseChengpu(events, pack) {
  const scenario = 'chunqiu_632bce'
  const byId = new Map(events.map(e => [e.id, e]))
  const extra = []
  const jin = 'jin_632', chu = 'chu_632', song = 'song_632', zheng = 'zheng_632'
  const qi = 'qi_632', qin = 'qin_632', wu = 'wu_632', yue = 'yue_632'
  const at = (specId, keyword) => ({type:'controlsCity', specId, keywords:[keyword], minMatches:1})
  const war = (specId, otherSpecId) => ({type:'atWar', specId, otherSpecId})
  const peace = (specId, otherSpecId) => ({type:'atPeace', specId, otherSpecId})
  const holding = [at(jin, '绛城'), at(song, '商丘')]
  const council = [peace(song, jin), peace(song, chu), war(jin, chu), at(song, '商丘')]
  const retreat = 'cq632_retreat_three_she', battle = 'v652_cq_chengpu', relief = 'v652_cq_song_relief'
  const jiantu = 'cq632_jiantu_alliance', siege = 'v652_cq_xinzheng', envoy = 'v3885_cq_zhuzhiwu_zheng'
  const expedition = 'v652_cq_qin_expedition', secondSiege = 'v652_cq_chu_zheng', settlement = 'v652_cq_zheng_peace'
  const broker = 'v652_cq_song_broker'

  function put(id, year, month, label, actor, target, title, headline, body,
               conditions, first, second, prior, minDay = 1) {
    const original = byId.get(id)
    if (!original && !id.startsWith('v652_cq_')) throw new Error('缺少春秋事件 ' + id)
    if (original && (original.scenarioIds.length !== 1 || original.scenarioIds[0] !== scenario))
      throw new Error('春秋事件编号冲突 ' + id)
    // The existing app presents party colours for an unrelated scroll key.
    const e = {
      id, scenarioIds:[scenario], triggerYear:-year, triggerMonth:month, minDay, maxYear:-year,
      title, headline, dateLabel:'公元前' + year + '年 · ' + label, body,
      effectSummary:first[1], illustration:'scroll_silkroad_peace', actorSpecId:actor,
      ...(target ? {targetSpecId:target} : {}),
      ...(prior ? {requiresEvent:prior, requiresHistoricalChoice:true} : {}),
      conditions,
      choices:[first,second].map(([title, detail, effectCode], i) => ({
        title, subtitle:(i ? '架空 · ' : '史实 · ') + detail,
        isHistorical:i === 0, effectCode, aiWeight:i ? 0.32 : 0.68,
      })),
    }
    const participants = new Set([actor, target, ...conditions.flatMap(c => [c.specId, c.otherSpecId])])
    e.obsoleteIf = [...participants].filter(Boolean).map(specId => ({type:'nationDead', specId}))
    if (original) {
      for (const key of Object.keys(original)) if (!(key in e)) delete original[key]
      Object.assign(original, e)
    } else extra.push(e)
  }

  // 僖公二十七、二十八年。出兵救宋、会战与解围是三次可分开的决定。
  put(retreat, 632, 4, '僖公二十八年四月', jin, chu, '宋急告晋 · 退避三舍',
    '楚愿以恢复曹、卫换取解围，晋侯如何回复？',
    '楚军自上年冬天围宋，晋侯已入曹。先轸主张暗许恢复曹、卫，分化楚方。子玉追来时，狐偃提醒重耳，流亡楚国时曾许诺遇楚师退让三舍。履约后若楚军止步，宋国也有转机。',
    [war(chu, song), peace(jin, chu), peace(jin, song), ...holding],
    ['出兵救宋，退让三舍', '晋与楚交战，齐秦是否会师另议。', 'war:jin_632:chu_632:0|gold_months:jin_632:-0.5'],
    ['不应宋请，保境观望', '晋暂不参战，宋仍受围。', 'gold_months:jin_632:0.5'], null, 2)

  put(battle, 632, 4, '僖公二十八年四月', chu, jin, '城濮之战 · 子玉请战',
    '晋已退让，楚军是收兵还是追击？',
    '楚成王曾命令尹成得臣离开宋地，勿追晋师。成得臣字子玉，坚持请战。按《左传》，四月戊辰晋侯、宋公与齐秦将领会于城濮，己巳两军交战。齐秦此时才直接参战，郑国向楚送兵另计。',
    [war(jin, chu), war(chu, song), peace(qi, chu), peace(qin, chu),
      peace(jin, song), peace(jin, qi), peace(jin, qin), peace(qi, qin), peace(qi, song), peace(qin, song), ...holding],
    ['子玉请战，诸军会于城濮', '齐、秦各自参战，随晋宋对楚作战。', 'war:qi_632:chu_632:0|war:qin_632:chu_632:0'],
    ['遵王命退兵，解宋之围', '楚同晋宋停战，齐秦无需参战。', 'peace:chu_632:song_632|peace:jin_632:chu_632'], retreat, 6)

  put(relief, 632, 4, '僖公二十八年四月战后', chu, song, '宋围未解 · 楚军去留',
    '四国仍与楚交战，楚廷要不要收师？',
    '史载城濮一战楚军两翼败退，子玉收拢中军。楚王随后追责，子玉在连谷身亡。本局宋都仍守，楚廷若继续进兵，各国仍可再战，晋侯也不能据此召集践土之盟。',
    [war(jin, chu), war(song, chu), war(qi, chu), war(qin, chu), ...holding],
    ['收师解围，追究子玉', '楚与四国停战，子玉身故，宋保有商丘。', 'peace:chu_632:song_632|peace:chu_632:jin_632|peace:chu_632:qi_632|peace:chu_632:qin_632'],
    ['留任子玉，继续相持', '战事延续，不召集践土之盟。', 'gold_months:chu_632:-0.5'], battle, 12)

  put(jiantu, 632, 5, '僖公二十八年五月', jin, zheng, '衡雍议和 · 践土会盟',
    '郑伯此前送兵助楚，愿与晋侯修好',
    '郑遣子人九向晋求和。史载晋郑先盟于衡雍，周王遣人策命晋侯为侯伯，王子虎再主持诸侯之盟。宋、郑各守其国，晋侯能否靠守约取得诸侯的信任？',
    [...holding, at(zheng, '新郑'), peace(jin, chu), peace(song, chu), peace(jin, song), peace(jin, zheng)],
    ['与郑修好，受命会盟', '晋郑立约，晋宋互不侵犯一年，各自保有都城。', 'pact:jin_632:zheng_632:1|pact:jin_632:song_632:1|stability:jin_632:4'],
    ['暂缓受命，各自休整', '不缔结新约，晋国休养。', 'gold_months:jin_632:0.5'], relief)

  put(siege, 630, 9, '僖公三十年九月', jin, zheng, '郑事两属 · 秦晋围郑',
    '晋侯以旧日失礼和郑亲楚为由，约秦同出',
    '郑在晋楚间求存。晋文公出亡时曾在郑受冷遇，后来郑又曾助楚。史载九月甲午，晋军驻函陵，秦军驻汜南。秦晋能否继续同心，取决于秦国如何衡量郑国的去留。',
    [peace(qin, jin), peace(jin, zheng), peace(qin, zheng), at(zheng, '新郑')],
    ['约秦两路围郑', '晋、秦分别对郑开战。', 'war:jin_632:zheng_632:0|war:qin_632:zheng_632:0'],
    ['请郑遣使，暂缓进军', '不发动合围，晋郑续约。', 'pact:jin_632:zheng_632:1'], jiantu)

  put(envoy, 630, 9, '僖公三十年九月', zheng, qin, '烛之武夜出 · 说退秦师',
    '新郑尚在，秦晋两军仍在攻郑',
    '佚之狐荐烛之武出使。烛之武趁夜出城，向秦穆公指出，郑国若亡，隔着晋国的秦国难以得地，留下郑国却能接待秦使。史载秦伯与郑结盟，留杞子等戍郑，晋侯也退兵。',
    [war(qin, zheng), war(jin, zheng), peace(jin, qin), at(zheng, '新郑')],
    ['请烛之武说秦，留戍退兵', '秦郑立约，秦晋均与郑停战。', 'peace:qin_632:zheng_632|peace:jin_632:zheng_632|pact:qin_632:zheng_632:1'],
    ['拒绝出使，继续守城', '两场战事延续，秦军不留戍。', 'buff:zheng_632:守新郑:0:8:1.0:0:50'], siege)

  put('v3885_cq_qingyuan_five_armies', 629, 7, '僖公三十一年秋', jin, null, '清原之蒐 · 作五军',
    '边地受扰，晋国商议调整军制',
    '《左传》记晋人秋季在清原检阅军队，作五军以御狄，赵衰为卿。重整军制要筹集物资，农时也须顾及。',
    [at(jin, '绛城')],
    ['清原大阅，编为五军', '调拨军费，短期加强晋军防备。', 'gold_months:jin_632:-1|buff:jin_632:清原五军:3:8:1.0:0:120'],
    ['暂缓改制，休养田亩', '省下整军费用，改善内政。', 'stability:jin_632:3'])

  put(expedition, 628, 12, '僖公三十二年冬', qin, zheng, '杞子告秦 · 蹇叔谏行',
    '郑北门有内应，秦师是否远行？',
    '留在郑国的杞子报告秦廷，自己已掌管北门。秦穆公询问蹇叔，蹇叔认为远行难以保密，郑人必会得到消息。秦师即使出发，也未必会和郑军交锋。',
    [peace(qin, zheng), peace(jin, qin), at(zheng, '新郑')],
    ['遣孟明等东行', '支出行军费用，不直接对郑宣战。', 'gold_months:qin_632:-1'],
    ['听从蹇叔，召回留戍者', '取消东行，崤之战失去前因。', 'stability:qin_632:3'], envoy)

  put('cq632_qin_xiao_ambush', 627, 4, '僖公三十三年四月', jin, qin, '崤之战 · 晋议截秦',
    '秦军东行未取郑，灭滑后将返秦',
    '郑商人弦高途中遇秦师，遣人告郑。秦见郑有备，灭滑而归。先轸主张趁秦军归途出兵，栾枝则提醒晋国曾受秦恩。史载晋襄公服丧期间出兵，于四月辛巳破秦师于崤。',
    [peace(jin, qin), peace(zheng, qin), at(zheng, '新郑'), at(jin, '绛城')],
    ['从先轸议，晋师出击', '晋对秦开战，不预设俘虏和胜负。', 'war:jin_632:qin_632:0'],
    ['念及秦恩，放行归师', '维持和平，秦晋立约。', 'pact:jin_632:qin_632:1'], expedition)

  put('v3885_cq_qin_western_hegemony', 623, 1, '秦穆公三十七年', qin, null, '秦用由余 · 经略西戎',
    '秦廷可以把精力转向西方',
    '据《史记·秦本纪》，由余原是戎王的使者，后来入秦。穆公三十七年采纳其谋向西拓展。本局西戎诸部未单独列国，西进只影响秦国内政和军费。',
    [at(qin, '雍城')],
    ['采由余之谋，整备西陲', '支出军费，加强边地守备。', 'gold_months:qin_632:-0.5|buff:qin_632:西陲守备:2:6:1.0:0:120'],
    ['息兵省费', '积蓄府库，不干预秦晋关系。', 'gold_months:qin_632:1'])

  put('cq632_chu_zhuang_reforms', 611, 8, '文公十六年秋', chu, null, '楚饥 · 发廪与伐庸之议',
    '江汉歉收，庸人联众叛楚',
    '楚地饥荒，西南和东南接连告警。朝中有人提议迁往阪高，也有人建议调粮救急、出师伐庸。史载楚军自庐地起开仓分粮，后有秦、巴会师，庸国遂亡。',
    [at(chu, '郢都')],
    ['开仓分粮，出师应变', '楚国支出粮饷，安定民心。', 'gold_months:chu_632:-1|stability:chu_632:5'],
    ['收兵救饥，暂缓西行', '保留筹款余地，加强本土防备。', 'buff:chu_632:江汉守备:0:6:1.0:0:80'])

  // 宣公十二年。郑先与楚议和，晋师至河后才有继续渡河之争。
  put(secondSiege, 597, 1, '宣公十二年春', chu, zheng, '楚师围郑 · 郑再告急',
    '郑在晋楚之间，楚庄王要不要逼郑改约？',
    '郑国夹在两强之间。史载楚师围城多日，郑人先哭于太庙，继而登城固守。若楚国出兵，能否在晋师到来前议和，将影响三方的处境。',
    [peace(chu, zheng), peace(jin, chu), peace(jin, zheng), at(zheng, '新郑')],
    ['围郑，迫郑改约', '楚对郑开战，晋尚未卷入。', 'war:chu_632:zheng_632:0'],
    ['改派使者谈判', '楚郑立约，不再围郑。', 'pact:chu_632:zheng_632:1'])

  put(settlement, 597, 3, '宣公十二年三月', chu, zheng, '郑伯请和 · 存郑之议',
    '新郑仍属郑国，楚廷要不要接受请和？',
    '《左传》记郑伯向楚庄王请罪，希望保全社稷。楚臣有人主张不赦，楚王却愿意退军，遣潘尪入郑订盟。郑国若得存，晋国救援的理由也会改变。',
    [war(chu, zheng), peace(jin, zheng), peace(jin, chu), at(zheng, '新郑')],
    ['退军许平，与郑订盟', '楚郑停战并立约，郑国继续自立。', 'peace:chu_632:zheng_632|pact:chu_632:zheng_632:1'],
    ['拒绝请和，继续围郑', '楚郑交战延续，不照原路引出邲之战。', 'gold_months:chu_632:-0.5'], secondSiege)

  put('v3885_cq_battle_of_bi', 597, 6, '宣公十二年六月', jin, chu, '邲之战 · 晋师渡河之争',
    '楚郑已经议和，晋军进退意见不一',
    '史载荀林父领军救郑，抵河后得知郑已与楚订盟，打算撤回。先縠坚持渡河，晋军进退失序，六月乙卯败于邲。本局是否继续渡河，由晋方决定。',
    [peace(jin, chu), peace(jin, zheng), peace(chu, zheng), at(zheng, '新郑')],
    ['继续渡河，与楚交战', '晋楚开战，郑国不会被强制拉进战局。', 'war:jin_632:chu_632:0'],
    ['从荀林父之议，撤军', '晋军退回，两国维持和平。', 'gold_months:jin_632:0.5'], settlement)

  put(broker, 580, 10, '成公十一年冬', song, chu, '宋臣华元 · 往来晋楚',
    '晋楚交战，宋国仍能与两方通使',
    '华元与楚令尹子重、晋卿栾书都有交情。听说晋楚和议有了转机，他打算先去楚国，再往晋国。两方若仍有意，来年可在宋都议盟。',
    council,
    ['遣华元先楚后晋', '宋国出资斡旋，双方尚未停战。', 'gold_months:song_632:-0.5'],
    ['暂不斡旋，先守商丘', '宋不主持和谈，晋楚自行决定战和。', 'buff:song_632:商丘守备:0:5:1.0:0:60'])

  put('v3885_cq_song_mibing_conference', 579, 5, '成公十二年五月', song, jin, '宋西门之盟 · 晋楚弭兵',
    '华元促成和谈，晋楚代表商议盟书',
    '华元去年冬天已往来两国。史载晋士燮、楚公子罢与许偃在宋都西门外订盟，约定彼此不动兵、互通使节、遭灾相助。这次交涉与后来向戌主持的弭兵之会相隔多年。',
    council,
    ['在西门外缔约', '晋楚停战并立约，宋国不并入任何一方。', 'peace:jin_632:chu_632|pact:jin_632:chu_632:2|stability:song_632:3'],
    ['暂缓签约', '维持现有战况，宋国不代为停战。', 'gold_months:song_632:0.5'], broker)

  put('cq632_wu_yue_rivalry', 496, 5, '定公十四年五月', wu, yue, '檇李之役 · 吴越交锋',
    '吴、越仍各自立国，吴廷要不要南下？',
    '距城濮已经一百三十六年。《左传》记吴伐越，越人迎战于檇李，吴军败退，吴王阖庐伤重而死。这是史书所载的结果，本局只决定是否出兵。',
    [peace(wu, yue), at(yue, '会稽')],
    ['吴师南下伐越', '吴越开战，胜负与君主去留由本局决定。', 'war:wu_632:yue_632:0'],
    ['与越修好', '缔约息兵，不转攻其他诸侯。', 'pact:wu_632:yue_632:2'])
  return extra
}
