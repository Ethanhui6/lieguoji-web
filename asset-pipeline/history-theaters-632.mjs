// 42.2.7 / 42.3.0. Keep stable IDs for archives and saves. The suffix of a
// legacy ID is not a date. See docs/HISTORY_THEATERS_632.md for the sources.
const alive = specId => ({ type: 'nationAlive', specId })
const war = (specId, otherSpecId) => ({ type: 'atWar', specId, otherSpecId })
const peace = (specId, otherSpecId) => ({ type: 'atPeace', specId, otherSpecId })
const holding = (specId, ...keywords) => ({ type: 'controlsCity', specId, keywords, minMatches: 1 })
const near = (specId, ...keywords) => ({ type: 'armyNearCity', specId, keywords, maxHops: 2 })
const any = (...children) => ({ type: 'anyOf', children })
const after = requiresEvent => ({ requiresEvent, requiresHistoricalChoice: true })

function find(byId, id) {
  const event = byId.get(id)
  if (!event) throw new Error(`缺少待校订的历史事件 ${id}`)
  return event
}

function date(event, year, month, day, label) {
  event.triggerYear = year
  event.triggerMonth = month
  if (day) event.triggerDay = day
  else delete event.triggerDay
  event.dateLabel = label
}

// Preserve the choice weights, illustrations and asset IDs, and keep each
// result paired with its own description instead of copying a second award.
function story(event, title, headline, body, historical, alternative) {
  Object.assign(event, { title, headline, body, effectSummary: historical[1] })
  for (const [index, [name, subtitle, effectCode]] of [historical, alternative].entries()) {
    Object.assign(event.choices[index], { title: name, subtitle, effectCode, isHistorical: index === 0 })
  }
}

function japan(byId) {
  // Japan starts on Eiroku 3/5/19 in the scenario. Use the same historical
  // month/day convention throughout. A year-only source has no invented day.
  function jp(id, year, month, day, era, extra, ...entry) {
    const e = find(byId, id)
    const label = `${era}（${year} 年，旧历）${month ? month + ' 月' : ''}${day ? ' ' + day + ' 日' : ''}`
    date(e, year, month || 1, day, label)
    Object.assign(e, { minDay: 1, maxYear: year, conditions: [], ...extra })
    // Some old entries used a different opponent. A fallen Saito, for
    // example, should make running Gifu easier, never cancel it.
    e.obsoleteIf = e.targetSpecId ? [{ type: 'nationDead', specId: e.targetSpecId }] : []
    story(e, ...entry)
  }

  jp('okehazama_1560', 1560, 5, 19, '永禄三年', { conditions: [war('imagawa', 'oda')] },
    '桶狭间之战', '今川军进入尾张，织田信长从清洲出阵',
    '今川义元把本阵设在桶狭间一带。史载织田军击破本阵，义元战死，松平元康随后返回冈崎。双方兵数与进军目的仍有不同说法。',
    ['出击今川本阵', '今川义元战死，织田一方士气上升，今川一方士气下降。', 'buff:oda:桶狭间出阵:38:14:1.28:0:180|morale:oda:30|morale:imagawa:-25'],
    ['留守清洲', '织田加强守备，今川义元不会因此役退场。', 'buff:oda:清洲守备:10:34:1:0:150'])

  jp('odawara_hojo_1564', 1561, 3, null, '永禄四年', { targetSpecId: 'uesugi' },
    '小田原笼城', '长尾景虎南下关东，北条氏政据城应战',
    '北条氏康已把家督交给氏政。长尾景虎率关东诸军围攻小田原，未能攻克。丰臣秀吉围城时的外郭防线此时尚未建成。',
    ['依城坚守', '长尾、北条两家交战，北条暂时加强城防。', 'war:uesugi:hojo:0|buff:hojo:小田原守备:0:24:1:0:90'],
    ['派使者议和', '北条让出部分财赋，双方停战。', 'gold_months:hojo:-1|peace:uesugi:hojo'])

  jp('kawanakajima_1561', 1561, 9, 10, '永禄四年', { conditions: [war('takeda', 'uesugi')] },
    '第四次川中岛之战', '武田与上杉两军在北信浓八幡原交战',
    '千曲川与犀川之间的川中岛连接甲斐与越后的势力范围。两军在八幡原激战。信玄、谦信两人单骑交锋是后世传说。',
    ['继续争夺北信浓', '双方短期加强动员，战事持续。', 'buff:takeda:甲斐动员:18:12:1.1:0:90|buff:uesugi:越后动员:18:12:1.1:0:90'],
    ['暂息干戈', '武田与上杉停战，转入休整。', 'peace:takeda:uesugi|pact:takeda:uesugi:4'])

  jp('kiyosu_alliance_1562', 1562, 1, null, '永禄五年', { ...after('okehazama_1560') },
    '清洲同盟', '织田信长与松平元康商议尾张和三河的关系',
    '桶狭间之后，冈崎的松平元康逐渐脱离今川。织田与松平和解，按通说于永禄五年结盟。双方结盟的具体时间仍有异说。',
    ['与松平结盟', '织田与松平停战并结盟。', 'peace:oda:matsudaira|ally:oda:matsudaira'],
    ['维持边境戒备', '双方各守边境，不建立同盟。', 'fortify:oda:2|fortify:matsudaira:2'])

  jp('v181_sengoku_nagashino_guns_1562', 1563, null, null, '永禄六年', { targetSpecId: null },
    '迁往小牧山', '尾张的政治中心向美浓方向移动',
    '信长在小牧山筑城，把居所从清洲移至此地，并在山南整建城下町。直到永禄十年，他才把据点迁往岐阜。',
    ['整建小牧山城下町', '织田支出一个月收入，改善守备和地方经济。', 'gold_months:oda:-1|fortify:oda:2|tech:oda:economy:20'],
    ['留在清洲', '节省开支，稳定领内秩序。', 'stability:oda:6'])

  jp('itsukushima_mori_1563', 1563, 10, null, '永禄六年', { targetSpecId: 'amago', conditions: [war('mori', 'amago')] },
    '出云白鹿城之争', '毛利与尼子争夺月山富田城外围据点',
    '白鹿城由尼子一方的松田氏据守。毛利军在永禄六年十月攻下此城，尼子在出云的防卫受到威胁。',
    ['继续进逼出云', '毛利支出军费，暂时增强进攻。', 'gold_months:mori:-1|buff:mori:出云攻势:18:0:1.1:0:120'],
    ['巩固安艺', '暂缓攻势，改为加强防御。', 'fortify:mori:3'])

  jp('shimazu_kyushu_1565', 1566, null, null, '永禄九年', { targetSpecId: null },
    '岛津家督交替', '岛津贵久将家督让给长子义久',
    '义久接过家督，和弟弟义弘、岁久、家久共同经营领地。日向局势尚未明朗，大友军南下高城是十余年后的事。',
    ['交由义久主持家政', '家督交接，岛津领内安定提高。', 'stability:shimazu:8'],
    ['暂缓交接', '维持原有家政安排，优先补充国库。', 'gold_months:shimazu:1'])

  jp('mino_conquest_1567', 1567, 8, null, '永禄十年', { conditions: [holding('saito', '稻叶山', '岐阜')] },
    '稻叶山城攻防', '织田与斋藤争夺美浓',
    '斋藤义龙去世后，斋藤龙兴继位。信长加紧进攻，史载这年织田军占领稻叶山城。城池实际归属由本局战果决定。',
    ['向稻叶山推进', '织田与斋藤交战，织田短期增强攻势。', 'war:oda:saito:0|buff:oda:美浓攻势:20:8:1.1:0:120'],
    ['与斋藤议和', '双方停战，保留美浓现有归属。', 'peace:oda:saito|pact:oda:saito:4'])

  jp('gifu_tenka_fubu_1567', 1567, 10, null, '永禄十年', { targetSpecId: null, conditions: [holding('oda', '稻叶山', '岐阜')] },
    '岐阜城下之政', '织田家掌握稻叶山后，如何经营新据点',
    '织田信长把井之口改称岐阜，开始使用「天下布武」印。城下的商人来往和市集管理，成为经营美浓的重要事务。',
    ['整顿商贸', '织田经济发展，国库获得两个月收入。', 'tech:oda:economy:25|gold_months:oda:2'],
    ['先安置旧臣', '织田领内安定提高。', 'stability:oda:12'])

  jp('kyoto_joraku_1568', 1568, 9, null, '永禄十一年', { conditions: [peace('oda', 'ashikaga')] },
    '奉足利义昭入京', '织田信长护送足利义昭进京都',
    '足利义昭寻求武家支持。信长从岐阜出发，经近江进入京都，义昭随后出任室町幕府第十五代将军。',
    ['支持足利义昭', '织田与足利结盟，织田声望上升。', 'ally:oda:ashikaga|morale:oda:14'],
    ['拒绝护送', '织田集中财力经营领地，不缔结同盟。', 'gold_months:oda:1'])

  jp('v39_sgk_anegawa_1570', 1570, 4, null, '元龟元年', { conditions: [alive('azai')] },
    '金崎撤退', '织田出兵越前，浅井长政转向朝仓一方',
    '织田军攻入敦贺后，浅井转向朝仓一方，通往京都的归路受到威胁。信长决定撤离金崎，几个月后双方才在近江再战。',
    ['从金崎撤军', '织田与朝仓、浅井开战，撤退消耗军费。', 'war:oda:asakura:0|war:oda:azai:0|gold_months:oda:-1'],
    ['与浅井议和', '暂时缓和近江局势。', 'peace:oda:azai|pact:oda:azai:4'])

  jp('anegawa_1570', 1570, 6, 28, '元龟元年', { ...after('v39_sgk_anegawa_1570'),
    conditions: [alive('matsudaira'), peace('oda', 'matsudaira'), war('oda', 'azai'), war('oda', 'asakura')] },
    '姊川合战', '织田、德川与浅井、朝仓在北近江对阵',
    '金崎撤兵后，信长再度出兵近江。德川家康赶来支援，双方在小谷城以南的姊川沿岸交战。',
    ['与家康合兵', '织田与德川联合作战，两家暂时提升士气。', 'ally:oda:matsudaira|morale:oda:12|morale:matsudaira:12'],
    ['退守近江要道', '织田转而加强城防。', 'fortify:oda:3'])

  jp('anti_oda_coalition_1570', 1570, 9, null, '元龟元年', { actorSpecId: 'azai', targetSpecId: 'oda',
    conditions: [war('oda', 'azai'), war('oda', 'asakura'), peace('azai', 'asakura')] },
    '志贺之阵', '浅井、朝仓再度进军近江，京都门户告急',
    '织田在摄津作战时，浅井、朝仓从近江方向进逼。比睿山一带成为双方对峙之地，织田面临多线作战的压力。',
    ['两家合兵进逼', '浅井和朝仓加强协作，织田安定下降。', 'ally:azai:asakura|stability:oda:-6'],
    ['争取停战', '浅井和朝仓分别与织田停战。', 'peace:azai:oda|peace:asakura:oda'])

  jp('mt_hiei_1571', 1571, 9, null, '元龟二年', { targetSpecId: null, ...after('anti_oda_coalition_1570'),
    conditions: [any(war('oda', 'asakura'), war('oda', 'azai'))] },
    '比睿山延历寺', '织田与山门的冲突加深',
    '浅井、朝仓曾依托比睿山抵抗。史载织田军在次年焚毁延历寺建筑，僧俗多人遇难。具体伤亡数字仍有争议。',
    ['下令攻山', '织田承担军费，领内安定下降。', 'stability:oda:-10|gold_months:oda:-1'],
    ['寻求山门调停', '付出谈判费用，局势缓和。', 'gold_months:oda:-2|stability:oda:6'])

  jp('shingen_west_march_1572', 1572, 10, null, '元龟三年', {},
    '武田西进远江', '武田信玄进军，德川的二俣城受到威胁',
    '武田军从甲斐、信浓向远江推进。二俣城位于天龙川沿线，城防关系着滨松与内陆之间的交通。',
    ['向远江进军', '武田与德川交战，武田支出军费。', 'war:takeda:matsudaira:0|gold_months:takeda:-1'],
    ['留守甲斐', '武田加强守备。', 'fortify:takeda:3'])

  jp('mikata_ga_hara_1572', 1572, 12, 22, '元龟三年', { ...after('shingen_west_march_1572'), conditions: [war('takeda', 'matsudaira')] },
    '三方原合战', '德川家康是否从滨松出城迎击',
    '二俣城失守后，武田军继续进逼滨松。史载家康出城迎击，在三方原战败，退回滨松城。',
    ['出城迎击', '德川士气下降，武田士气上升。', 'morale:matsudaira:-14|morale:takeda:14'],
    ['坚守滨松', '德川暂时加强城防。', 'fortify:matsudaira:4'])

  jp('nagashino_1575', 1575, 5, 21, '天正三年', { targetSpecId: 'takeda',
    conditions: [alive('matsudaira'), war('takeda', 'matsudaira'), peace('oda', 'matsudaira')] },
    '长筱之战', '织田与德川在设乐原迎击武田胜赖',
    '武田胜赖围攻长筱城，织田信长与德川家康前来救援。联军在设乐原利用栅栏和火器作战。关于轮番射击的具体方式，史料说法并不一致。',
    ['出兵援助德川', '织田加入对武田的战事，联军暂时加强防御。', 'war:oda:takeda:0|buff:oda:设乐原防线:0:18:1:0:90|buff:matsudaira:设乐原防线:0:18:1:0:90'],
    ['暂缓援军', '织田保留军费，德川独自守城。', 'gold_months:oda:1|fortify:matsudaira:2'])

  jp('mori_kizugawaguchi_1576', 1576, 7, null, '天正四年', {},
    '第一次木津川口海战', '毛利派船接济大坂本愿寺',
    '毛利辉元派出水军，村上水军也参与运输。第一次交战中，毛利一方突破织田封锁，把粮食送进本愿寺。',
    ['经海路运粮', '毛利与织田交战，毛利支出军费，水军士气上升。', 'war:mori:oda:0|gold_months:mori:-1|morale:mori:12'],
    ['避免海上冲突', '毛利维持现有局面，专注领内事务。', 'stability:mori:4'])

  jp('tedorigawa_uesugi_1577', 1577, 9, null, '天正五年', {},
    '手取川之争', '七尾城局势转变，织田军从加贺撤退',
    '上杉谦信攻下能登七尾城后，驰援的织田军转而撤退。手取川适逢涨水，史料对交战规模有不同记载。',
    ['追击退军', '上杉与织田交战，上杉士气上升。', 'war:uesugi:oda:0|morale:uesugi:12'],
    ['留守能登', '上杉巩固北陆守备。', 'fortify:uesugi:3'])

  jp('v39_sgk_kizugawaguchi_ironclad', 1578, 9, 28, '天正六年', { ...after('mori_kizugawaguchi_1576'), conditions: [war('oda', 'mori')] },
    '堺港检阅大船', '九鬼嘉隆造船后，织田信长赴堺检阅',
    '为封锁通往大坂的海路，织田家命九鬼嘉隆打造大型船只。史料记录了堺港的检阅，对船体覆铁程度仍有争议。',
    ['拨款出航', '织田支出两个月收入，准备封锁海路。', 'gold_months:oda:-2'],
    ['停止海上投入', '改为增修沿岸城防。', 'fortify:oda:2'])

  jp('kizugawaguchi_ironclad_1578', 1578, 11, 6, '天正六年', { ...after('v39_sgk_kizugawaguchi_ironclad'), conditions: [war('oda', 'mori')] },
    '第二次木津川口海战', '织田船队拦截来自西国的运输船',
    '堺港检阅后，九鬼嘉隆率船队在木津川口迎击毛利一方的船只。本愿寺经海路获得接济变得更困难。',
    ['截断运输', '织田水军暂时占优，毛利士气下降。', 'buff:oda:木津川口封锁:0:0:1:24:150|morale:mori:-12'],
    ['收回船队', '放弃封锁，织田暂时休整。', 'stability:oda:5'])

  jp('v39_sgk_kyushu_mimigawa', 1578, 10, null, '天正六年', { actorSpecId: 'otomo', targetSpecId: 'shimazu' },
    '日向高城之围', '大友军从丰后南下，进逼岛津前线',
    '大友氏控制日向北部后继续向南推进。高城是岛津一方的前线据点，守军等待援兵。',
    ['包围高城', '大友与岛津开战，大友承担围城开支。', 'war:otomo:shimazu:0|gold_months:otomo:-1'],
    ['暂驻日向北部', '大友休整部众，避免战线继续扩大。', 'stability:otomo:5'])

  jp('mimigawa_shimazu_1578', 1578, 11, 12, '天正六年', { ...after('v39_sgk_kyushu_mimigawa'), conditions: [war('otomo', 'shimazu')] },
    '耳川合战', '岛津援军抵达高城一带',
    '岛津军前来解围，大友军在高城附近战败，向北撤退时又在耳川蒙受损失。此役改变了两家在日向的力量对比。',
    ['救援高城', '岛津士气上升，大友士气下降。', 'morale:shimazu:16|morale:otomo:-16'],
    ['另设防线', '岛津转而加固守备。', 'fortify:shimazu:3'])

  jp('honnoji_1582', 1582, 6, 2, '天正十年', {},
    '本能寺之变', '明智光秀在京都举兵，织田家面临继承危机',
    '织田信长在京都本能寺下榻。史载明智光秀举兵，信长与嫡子信忠同日身亡。织田旧臣随后在清洲议定继承安排。',
    ['按史实处理继承危机', '织田信长退场，织田家安定和士气下降。', 'stability:oda:-14|morale:oda:-16'],
    ['事先获悉叛谋', '信长免于此次变故，织田耗费军资安定家中。', 'gold_months:oda:-3|stability:oda:8'])

  jp('chugoku_ogaeshi_yamazaki_1582', 1582, 6, 13, '天正十年', { ...after('honnoji_1582') },
    '山崎合战', '羽柴秀吉从备中回师京都',
    '得知本能寺之变后，羽柴秀吉与毛利方面议和，迅速从备中高松回师。六月十三日，他在山崎击败明智光秀。',
    ['议和回师', '织田旧部与毛利停战，回师部众士气上升。', 'peace:oda:mori|morale:oda:14'],
    ['留在西线', '维持西线态势，不再按原来的继承次序推演。', 'fortify:oda:2'])

  jp('shizugatake_1583', 1583, 4, null, '天正十一年', { ...after('chugoku_ogaeshi_yamazaki_1582') },
    '贱岳之战', '羽柴秀吉与柴田胜家争夺织田旧部的主导权',
    '清洲会议后，双方矛盾加深。羽柴与柴田两军在琵琶湖北岸交战，秀吉取胜。这里仍以织田旧部代表秀吉一方。',
    ['由秀吉统合旧部', '织田旧部安定上升，获得整备经费。', 'gold_months:oda:1|stability:oda:8'],
    ['诸将协商共治', '旧部士气上升，诸将继续分掌事务。', 'morale:oda:10'])

  jp('date_one_eyed_dragon_1570', 1584, 10, null, '天正十二年', {},
    '伊达政宗继承家督', '伊达辉宗隐退，政宗接手家政',
    '政宗于永禄十年出生在米泽。天正十二年，父亲辉宗让出家督。政宗此后在南奥羽扩展势力，尚未入主会津。',
    ['由政宗继任', '伊达家完成交接，安定提高。', 'stability:date:8'],
    ['延后交接', '保留原有家政安排，暂时增加储备。', 'gold_months:date:1'])

  jp('v39_sgk_date_surikami', 1589, 6, null, '天正十七年', { ...after('date_one_eyed_dragon_1570'), targetSpecId: null },
    '摺上原合战', '伊达与芦名在会津交锋',
    '伊达政宗在猪苗代湖一带击败芦名义广，进入会津黑川城。芦名在本局没有独立势力，此处只记录对伊达家的影响。',
    ['进取会津', '伊达家士气上升，消耗军费。', 'morale:date:14|gold_months:date:-1'],
    ['巩固米泽', '暂缓出兵，伊达加强守备。', 'fortify:date:3'])

  jp('odawara_unification_1590', 1590, 4, null, '天正十八年', { ...after('shizugatake_1583') },
    '小田原征伐', '丰臣秀吉集结诸侯，进攻北条家',
    '关东的北条氏政、氏直父子固守小田原。秀吉调集各地大名包围城池，北条于七月开城。战果取决于本局局势。',
    ['围攻小田原', '由织田旧部代表的秀吉一方与北条交战，北条加强守备。', 'war:oda:hojo:0|fortify:hojo:5'],
    ['接受北条议和', '双方停战，不强行改变领地归属。', 'peace:oda:hojo'])

  jp('sekigahara_1600', 1600, 9, 15, '庆长五年', { ...after('shizugatake_1583') },
    '关原合战', '德川家康的东军与石田三成等人组织的西军对峙',
    '丰臣秀吉死后，诸大名分为两派。毛利辉元担任西军总大将，留在大坂。关原的胜负影响了德川家此后的地位，江户幕府尚未成立。',
    ['支持东军', '德川与毛利进入对立，德川士气上升。', 'war:matsudaira:mori:0|morale:matsudaira:18'],
    ['支持西军', '毛利与德川进入对立，毛利士气上升。', 'war:mori:matsudaira:0|morale:mori:18'])
}

const reorganization = 'china_red_army_reorganization_1937'
const declaration = 'china_cooperation_declaration_1937'

// Both starts reach the same negotiations. The July incident has its own ID
// in each scenario. Count either receipt only when the parties are currently
// cooperating against Japan. Never form a second military front in September.
export function additionalChinaEvents(events) {
  const existing = new Set(events.map(e => e.id))
  const result = []
  function add(id, month, day, actorSpecId, targetSpecId, extra, ...entry) {
    if (existing.has(id)) return
    const event = {
      id, scenarioIds: ['china_1931', 'china_1937'], minDay: 1, maxYear: 1937,
      actorSpecId, targetSpecId, illustration: 'event_xian_1936',
      choices: [{ aiWeight: 0.95 }, { aiWeight: 0.05 }],
      ...extra,
      conditions: [alive('roc'), alive('cpc'), alive('japan'), peace('roc', 'cpc'),
        war('japan', 'roc'), ...(id === declaration ? [war('japan', 'cpc')] : []), ...(extra.conditions ?? [])]
    }
    date(event, 1937, month, day, `1937 年 ${month} 月 ${day} 日`)
    story(event, ...entry)
    result.push(event)
  }
  add(reorganization, 8, 25, 'cpc', 'roc', {
    conditions: [any({ type: 'eventFired', eventId: 'marco_polo_1937' },
      { type: 'eventFired', eventId: 'v3904_c37_lugouqiao' })]
  }, '红军主力改编为八路军', '国共双方就陕北红军改编达成协议',
  '八月二十五日，中共中央革命军事委员会发布改编命令。朱德、彭德怀任正、副总指挥，下辖第一一五、第一二〇、第一二九师。南方红军游击队的改编另有进程。',
  ['接受改编', '编入对日战局，由现有部队抽调兵力赴晋。', 'war:japan:cpc:0|lock_war:japan:cpc:1945|mobilize_front:cpc:太原/大同:2:60|buff:cpc:八路军赴晋:18:24:1.12:0:170'],
  ['暂缓改编', '保留原有编制，继续谈判。国共合作宣言与平型关战斗不再沿史实展开。', 'tension:4'])
  add(declaration, 9, 22, 'roc', 'cpc', after(reorganization),
    '国共合作宣言公布', '国民党中央通讯社发表中共中央的合作宣言',
    '九月二十二日，国民党中央通讯社发表《中共中央为公布国共合作宣言》。史实上，蒋介石于次日发表谈话，实际上承认中国共产党的合法地位。两份公开声明标志着第二次国共合作的实现。',
    ['公开合作宣言', '国民政府获得抗日民族统一战线的长期动员效果，沿用现有部队和通行安排。', 'spirit:roc:spirit_united_front_1937:0'],
    ['暂缓公开', '保留战场协同，双方继续交涉，国内安定下降。', 'stability:roc:-4'])
  if (!existing.has('china_protracted_war_1938')) {
    const speech = {
      id: 'china_protracted_war_1938', scenarioIds: ['china_1931', 'china_1937'], minDay: 1, maxYear: 1938,
      actorSpecId: 'cpc', targetSpecId: 'japan', illustration: 'event_xian_1936',
      conditions: [war('japan', 'cpc'), holding('cpc', '延安')],
      choices: [{ aiWeight: 0.9 }, { aiWeight: 0.1 }]
    }
    date(speech, 1938, 5, 26, '1938 年 5 月 26 日')
    story(speech, '延安讲演 · 论持久战', '抗日战争研究会讨论战争的长期走向',
      '5 月 26 日至 6 月 3 日，毛泽东在延安作系列讲演，分析中日双方的条件，讨论为何战争既不能速胜，也不必走向亡国。',
      ['采纳持久战方针', '长期动员和防御能力增强。', 'spirit:cpc:spirit_protracted_war_guerrilla:0'],
      ['暂不推广', '先休整部队，不获得长期效果。', 'morale:cpc:4'])
    result.push(speech)
  }
  return result
}

function china(byId) {
  const get = id => find(byId, id)
  const resistance = () => any(war('japan', 'roc'), war('japan', 'cpc'))
  const north = () => any(holding('japan', '北平', '天津', '大同', '张家口'),
    near('japan', '大同', '太原', '平型关', '忻口'))
  const northeast = () => any(holding('japan', '沈阳', '锦州', '承德', '长春'),
    holding('manchukuo', '沈阳', '锦州', '承德', '长春'))
  const civilWar = () => war('roc_1946', 'cpc_1946')
  function revise(id, year, month, day, changes = {}, ...entry) {
    const e = get(id)
    date(e, year, month, day, `${year} 年 ${month} 月${day ? ' ' + day + ' 日' : ''}`)
    Object.assign(e, { maxYear: year, ...changes })
    if (entry.length) story(e, ...entry)
    return e
  }

  // The first edition had a one-sided "forbids" on seven pairs. Keep old
  // receipts meaningful even when an archive has already fired the other ID.
  // Both checks are needed: the engine can scan several events in one tick.
  function mutuallyExclusive(a, b) {
    for (const [id, other] of [[a, b], [b, a]]) {
      const e = get(id)
      e.forbidsEvent = other
      e.obsoleteIf = [...(e.obsoleteIf ?? []).filter(c => !(c.type === 'eventFired' && c.eventId === other)),
        { type: 'eventFired', eventId: other }]
    }
  }

  revise('mukden_1931', 1931, 9, 18, { minDay: 1 })
  revise('jiangqiao_1931', 1931, 11, 4, {
    title: '江桥抗战', headline: '马占山率部在嫩江桥一带抵抗日军',
    body: '九一八事变后，日军向黑龙江进逼。马占山率部在嫩江桥一带抵抗，江桥抗战持续至十一月中旬。',
    conditions: [war('japan', 'northeast')]
  })
  revise('jan28_shanghai_1932', 1932, 1, 28)
  revise('manchukuo_1932', 1932, 3, 1, {
    maxYear: 1938,
    body: '1932 年 3 月 1 日，日本扶植的伪满洲国宣告成立，溥仪随后出任执政。1934 年改行帝制。此处的建立条件取决于本局东北的实际控制。'
  })

  revise('v39_c31_rehe_chengde_1933', 1933, 1, null, { conditions: [northeast()] },
    '山海关危机', '日军向山海关进逼',
    '九一八事变后，辽西局势逐步恶化。1933 年一月山海关战事爆发，热河和长城沿线压力随之增加。',
    ['调拨华北守备经费', '国民政府承担额外军费。', 'gold_months:roc:-1|fortify:roc:2'],
    ['争取国际调停', '暂缓调动，国际局势趋紧。', 'tension:5'])
  revise('rehe_gubeikou_1933', 1933, 2, null, { conditions: [northeast()] },
    '热河战事', '承德与长城各口形势紧张',
    '日军二月向热河进攻，三月占领承德，战事向长城沿线发展。承德在本局的归属由实际战况决定。',
    ['增援热河', '国民政府开支增加，华北防务加强。', 'gold_months:roc:-1|fortify:roc:3'],
    ['保全平津主力', '加强平津守备，暂缓增援。', 'fortify:roc:2'])
  revise('great_wall_1933', 1933, 3, 9, { conditions: [northeast()] },
    '长城抗战 · 喜峰口', '第二十九军在喜峰口一带迎战',
    '热河战事蔓延至长城沿线。宋哲元所部第二十九军在喜峰口作战，其他部队分守古北口等地。战事持续至五月。',
    ['坚守长城各口', '国民政府与日本交战，守军士气上升。', 'war:japan:roc:0|fortify:roc:4|morale:roc:12'],
    ['退保平津', '国民政府与日本交战，收缩防线。', 'war:japan:roc:0|fortify:roc:2'])
  revise('v39_c31_great_wall_1933', 1933, 3, 11, { requiresEvent: 'great_wall_1933', conditions: [war('japan', 'roc')] },
    '古北口与南天门', '古北口战事波及密云',
    '古北口守军在三月十一日遭到日军进攻。第二十五师等部退守南天门，密云一带的居民也被卷入战事。',
    ['接应撤退军民', '国民政府支出救济经费，安定提高。', 'gold_months:roc:-1|stability:roc:4'],
    ['优先补充守备', '消耗经费，加强防务。', 'gold_months:roc:-1|fortify:roc:2'])

  revise('v39_c31_chahar_duolun_1933', 1933, 5, 26, { conditions: [northeast()] },
    '察哈尔民众抗日同盟军成立', '冯玉祥、吉鸿昌、方振武等在张家口组织同盟军',
    '同盟军主张联合抗日，收复失地。冯玉祥任总司令，方振武任前敌总司令，吉鸿昌任前敌总指挥。此时尚未收复多伦。',
    ['组织同盟军', '筹措经费，支持察哈尔抗日活动。', 'gold_months:roc:-1|tension:4'],
    ['暂缓组建', '暂时保留经费，后续不再推演同盟军进军多伦。', 'stability:roc:3'])
  revise('chahar_anti_japan_1933', 1933, 7, 12, { ...after('v39_c31_chahar_duolun_1933'), conditions: [northeast()] },
    '察哈尔同盟军收复多伦', '吉鸿昌等率部进入多伦',
    '五月成立的同盟军在察东作战。七月十二日，同盟军收复多伦，消息传开后，各地抗日救亡运动受到鼓舞。',
    ['支援察东同盟军', '救亡士气提高，不额外生成同盟军。', 'morale:roc:12|morale:shanxi:8'],
    ['暂缓推进', '留守张家口，维持地方秩序。', 'stability:shanxi:5'])
  for (const id of ['tanggu_truce_1933', 'v181_tanggu_truce_1933']) {
    revise(id, 1933, 5, 31, { requiresEvent: 'great_wall_1933', conditions: [war('japan', 'roc')] },
      '塘沽停战协定', '长城沿线作战后，中日代表在塘沽谈判',
      '协定涉及停火、撤军和非武装区安排，华北的主权危机并未解除。停战本身不会把承德或山海关划给日本。',
      ['签署停战协定', '国民政府与日本停战，国内安定下降。', 'peace:roc:japan|stability:roc:-6'],
      ['拒绝停战', '战事继续，国民政府加强守备。', 'fortify:roc:4|war_support:roc:8'])
  }
  mutuallyExclusive('tanggu_truce_1933', 'v181_tanggu_truce_1933')

  // The student movement is dated independently of the earlier military and
  // political pressure in North China. Only one of the two regional records pays out.
  for (const id of ['he_umezu_north_china_1935', 'v181_dec9_movement_1935']) {
    revise(id, 1935, 12, 9, { conditions: [northeast()] },
      '一二·九运动', '北平学生走上街头，反对华北自治',
      '面对日本在华北推动的所谓自治运动，北平学生于十二月九日游行，呼吁停止内战、共同抗日。此后各地学生和社会团体相继响应。',
      ['支持救亡活动', '抗战意愿上升。', 'war_support:roc:12|war_support:cpc:12'],
      ['推动停战协商', '国共双方尝试停战。', 'peace:roc:cpc|stability:roc:4'])
  }
  mutuallyExclusive('he_umezu_north_china_1935', 'v181_dec9_movement_1935')
  revise('northeast_kanglian_1934', 1936, 2, null, { conditions: [northeast()] },
    '东北抗日联军改编', '东北各地抗日力量陆续整编',
    '九一八事变后，东北各地已有义勇军和游击队。1936 年二月，东北各抗日武装开始统一整编为东北抗日联军。',
    ['推动统一整编', '增加组织经费，抗战意愿提高。', 'gold_months:cpc:-1|war_support:cpc:12'],
    ['维持分散组织', '保留各地组织和原有经费。', 'morale:cpc:4'])

  revise('v39_c31_suiyuan_bailingmiao', 1936, 11, 15, { conditions: [northeast()] },
    '绥远抗战 · 红格尔图', '绥东守军抵抗日方支持的伪军进攻',
    '红格尔图位于绥远东部。守军抵抗后，傅作义部进一步组织反击，战局逐渐转向百灵庙方向。',
    ['增援绥东', '晋绥方面承担军费，防务加强。', 'gold_months:shanxi:-1|fortify:shanxi:3'],
    ['退守归绥', '晋绥方面维持守备，不触发百灵庙反击。', 'fortify:shanxi:2'])
  for (const id of ['suiyuan_1936', 'bailingmiao_1936']) {
    revise(id, 1936, 11, 24, { ...after('v39_c31_suiyuan_bailingmiao'), conditions: [northeast()] },
      '百灵庙之战', '傅作义部在绥北反击',
      '红格尔图战事后，傅作义部于十一月二十四日收复百灵庙。绥远抗战受到各界关注，各地组织募捐和慰劳。',
      ['进行反击', '晋绥方面士气和抗战意愿上升。', 'morale:shanxi:16|war_support:roc:8'],
      ['集中守备', '晋绥方面增修防务。', 'fortify:shanxi:3'])
  }
  mutuallyExclusive('suiyuan_1936', 'bailingmiao_1936')
  revise('xian_incident_1936', 1936, 12, 12, {},
    '西安事变', '张学良、杨虎城扣留蒋介石，要求停止内战、共同抗日',
    '十二月十二日，张学良、杨虎城在西安发动兵谏。中共派周恩来等参与谈判。史实上，蒋介石于二十五日离开西安，事变和平解决，为国共重新合作创造了条件。',
    ['争取和平解决', '国民政府与红军停战，缓和与东北军及地方各方的冲突，继续商谈合作。', 'remove_spirit:roc:spirit_warlord_fragmentation_1931|peace:roc:cpc|peace:roc:northeast|peace:roc:shanxi|peace:roc:guangxi|peace:roc:sichuan|peace:roc:yunnan'],
    ['拒绝协商', '不实行停战，局势进一步紧张。', 'tension:8'])
  const july = ['七七事变', '卢沟桥与宛平城发生冲突，第二十九军抵抗日军进攻',
    '七月七日夜，日军以士兵失踪为由要求进入宛平城搜查，遭到拒绝。随后日军进攻中国守军，全面抗战由此开始。南京与延安仍在商谈合作，红军尚未改编。']
  // 1931 needs the operational pact here. Do not grant the political spirit
  // or present the August formations as having existed on the night of July 7.
  const marco = get('marco_polo_1937')
  const mobilization = marco.choices[0].effectCode.split('|').filter(c =>
    !c.startsWith('spirit:roc:spirit_united_front_1937:') &&
    !c.startsWith('buff:cpc:敌后游击烽火:') &&
    !c.startsWith('spirit:cpc:spirit_protracted_war_guerrilla:'))
    .join('|').replace('国民革命军第八路军', '陕北红军主力').replace('日军华北方面军', '日军华北驻屯部队')
    .replace('uf_china_1931:抗日民族统一战线:', 'uf_china_1931:本局抗日协作:')
  revise(marco.id, 1937, 7, 7, { conditions: [any(northeast(), war('japan', 'roc'))] }, ...july,
    ['动员各方共同抗战', '本局开启通行和补给协作。1945 年前，国共双方不会自动与日本议和。', mobilization],
    ['局部退让', '让出部分领土，局势仍然紧张。', marco.choices[1].effectCode])
  // The 1937 start already forms uf_china_1937 silently. Re-applying
  // united_front here would broadcast a false July public declaration.
  revise('v3904_c37_lugouqiao', 1937, 7, 7, { minDay: 1 }, ...july,
    ['动员全国抗战', '保留通行和补给协作，南京方面在 1945 年前不会自动与日本议和。', 'lock_war:japan:roc:1945|buff:roc:抗战动员:12:20:1.06:0:220|tension:25'],
    ['固守江淮', '保留开局协作，加强江淮防务。', 'fortify:roc:6|buff:roc:江淮纵深固守:6:28:0.98:0:240|tension:15'])
  revise('songhu_1937', 1937, 8, 13, { ...after('marco_polo_1937'), title: '八一三淞沪会战',
    headline: '上海战事扩大，中日双方调集援军', body: '战事从上海市区向周边扩展，持续三个多月。四行仓库的守卫发生在十月下旬。' })
  revise('v3904_c37_songhu', 1937, 8, 13, { conditions: [war('japan', 'roc')] })
  const shanghai = get('v3904_c37_songhu').choices[0]
  if (!shanghai.effectCode.includes('spirit_songhu_flesh_wall')) shanghai.effectCode += '|spirit:roc:spirit_songhu_flesh_wall:180'
  const oldShanghai = get('songhu_1937').choices[0]
  oldShanghai.effectCode = oldShanghai.effectCode.replace('四行仓库壮志', '淞沪动员')
  if (byId.has(reorganization)) {
    const updated = additionalChinaEvents([...byId.values()].filter(e => e.id !== reorganization))
    Object.assign(get(reorganization), updated.find(e => e.id === reorganization))
  }
  const front = [resistance(), north(), alive('shanxi')]
  for (const id of ['pingxingguan_1937', 'v3904_c37_pingxingguan']) {
    revise(id, 1937, 9, 25, { conditions: front, ...after(reorganization) },
      '平型关战斗', '八路军第一一五师在乔沟一带作战',
      '日军第五师团一部沿灵丘方向进犯。九月二十五日，八路军第一一五师在平型关附近的乔沟作战，打击日军运输部队，配合正面战场。',
      ['协同晋北守军', '八路军士气上升，日军补给开支增加。', 'morale:cpc:16|gold_months:japan:-1'],
      ['分兵组织根据地', '转向地方动员，保存实力。', 'manpower:cpc:5|stability:cpc:4'])
  }
  for (const id of ['taiyuan_xinkou_1937', 'v39_c37_pingxingguan_1937']) {
    revise(id, 1937, 10, 13, { actorSpecId: 'shanxi', targetSpecId: 'japan',
      conditions: [war('japan', 'roc'), north(), holding('shanxi', '太原', '忻口')] },
      '忻口会战', '第二战区在太原以北组织防御',
      '十月，卫立煌等指挥部队在忻口一带抵抗日军，八路军在敌后配合作战。九月的平型关战斗与此役相隔数周。',
      ['依托忻口防线', '晋绥守备加强，国民政府承担补给开支。', 'fortify:shanxi:4|gold_months:roc:-1'],
      ['后撤保卫太原', '晋绥军休整，短期加强防守。', 'buff:shanxi:太原守备:0:18:1:0:90'])
  }
  revise('v39_c37_sihang_warehouse', 1937, 10, 26, { ...after('v3904_c37_songhu'), conditions: [war('japan', 'roc'), near('japan', '上海', '吴淞', '苏州')] })
  revise('v3904_c37_jinshanwei', 1937, 11, 5, { ...after('v3904_c37_songhu'), conditions: [war('japan', 'roc')] })
  revise('chongqing_factory_move_1937', 1937, 11, 5, { ...after('songhu_1937'), title: '杭州湾金山卫登陆',
    headline: '日军从杭州湾北岸登陆，淞沪侧翼告急',
    body: '淞沪会战期间，日军第十军在杭州湾北岸登陆，上海守军面临来自侧后的压力。国民政府移驻重庆的决定在十一月二十日公布。'
  })
  // Relocation and industrial support belong only to the November 20 decision.
  const landing = get('chongqing_factory_move_1937')
  landing.choices[0].title = '从杭州湾登陆'
  landing.choices[0].subtitle = landing.effectSummary = '日军尝试登陆，国民政府调动附近部队应对。'
  landing.choices[0].effectCode = landing.choices[0].effectCode.split('|')
    .filter(clause => !/^(ic:|fortify:sichuan|war_support:)/.test(clause)).join('|')
  for (const id of ['nanjing_chongqing_relocation_1937', 'v181_nanjing_chongqing_1937']) {
    revise(id, 1937, 11, 20, { ...after('songhu_1937'), conditions: [war('japan', 'roc'),
      any(near('japan', '南京', '上海', '苏州', '杭州'), holding('japan', '上海', '苏州', '杭州'))] },
      '国民政府移驻重庆', '南京方面发表移驻重庆宣言',
      '淞沪会战后，国民政府于十一月二十日宣布移驻重庆，政府机关和厂矿陆续内迁。重庆正式定为陪都是 1940 年的事。',
      ['组织内迁', '国民政府承担迁移开支，四川工业增加。', 'spirit:roc:spirit_chongqing_war_capital:0|gold_months:roc:-2|ic:sichuan:12'],
      ['暂留武汉', '暂缓迁移，加强长江沿线守备。', 'fortify:roc:3'])
  }
  mutuallyExclusive('nanjing_chongqing_relocation_1937', 'v181_nanjing_chongqing_1937')
  revise('nanjing_defense_1937', 1937, 12, null, {
    title: '南京保卫战', headline: '日军逼近南京，守军面临去留抉择',
    body: '史实中，南京于十二月十三日失陷。侵华日军在南京杀害大批平民和放下武器的军人。本局城池是否失守，取决于实际战况。',
    conditions: [war('japan', 'roc'), holding('roc', '南京'), near('japan', '南京', '镇江', '苏州')]
  })
  revise('v3904_c37_qingdao_xiamen', 1938, 1, 10, { conditions: [war('japan', 'roc'), holding('shandong', '青岛')] },
    '青岛战事', '日军向胶州湾进逼',
    '日军在一月占领青岛。厦门在当年五月才失陷，两个港口的战事相隔数月。',
    ['进攻青岛', '日军尝试在青岛登陆，战事限于山东海岸。', 'war:japan:shandong:0|amphibious_assault:japan:shandong:青岛:20000:Infantry:青岛登陆支队'],
    ['暂缓登陆', '保留兵力，改为海上戒备。', 'gold_months:japan:-1|stability:japan:4'])
  for (const id of ['taierzhuang_1938', 'v3904_c37_taierzhuang']) {
    revise(id, 1938, 4, 7, { conditions: [war('japan', 'roc'), any(near('japan', '徐州', '滕县', '台儿庄'), holding('japan', '济南', '滕县'))] },
      '台儿庄战役', '第五战区在徐州东北与日军激战',
      '李宗仁指挥第五战区各部在台儿庄一带作战。四月上旬日军撤退。战役重创了日军参战部队，徐州会战仍在继续。',
      ['组织反击', '第五战区士气上升，日军士气下降。', 'morale:roc:12|morale:guangxi:12|morale:japan:-10'],
      ['收缩防线', '守军加固防务，减少正面交锋。', 'fortify:roc:3'])
  }
  revise('new_fourth_army_1939', 1938, 6, null, { conditions: [resistance(), any(holding('japan', '南京', '上海'), near('japan', '镇江', '南京'))] },
    '新四军进入江南', '新四军先遣支队在韦岗与日军作战',
    '新四军先遣支队进入苏南，在镇江西南的韦岗与日军交战。其后，新四军在江南各地开展敌后抗战。',
    ['开展敌后抗战', '新四军一方士气提高。', 'morale:cpc:12'],
    ['延后东进', '部队休整，巩固原有根据地。', 'stability:cpc:6'])

  revise('v3904_c37_guangzhou_landing', 1938, 10, 12, { conditions: [war('japan', 'roc'), holding('roc', '广州')] })
  for (const id of ['v39_c37_wuhan_wanjialing', 'wuhan_wanjialing_1938']) {
    revise(id, 1938, 10, 10, { conditions: [war('japan', 'roc'),
      any(near('japan', '九江', '武汉', '德安'), holding('japan', '九江', '安庆'))],
      title: '武汉会战 · 万家岭战斗', headline: '赣北战事牵动武汉外围防线',
      body: '十月上旬，中国军队在江西德安万家岭一带重创日军第一〇六师团。武汉会战仍在继续，万家岭的战果并不决定武汉的归属。'
    })
  }
  revise('v181_wuhan_stalemate_1938', 1938, 10, 25, {
    conditions: [war('japan', 'roc'), holding('japan', '武汉', '汉口', '武昌')],
    title: '武汉战局与战略相持', headline: '武汉易手，抗战进入新的阶段',
    body: '一九三八年十月下旬，武汉三镇相继失陷。随着战线延长，日军补给压力增加，抗战逐渐进入战略相持阶段。'
  })
  // A change of control at Wuhan does not decide unrelated political choices.
  const wuhan = get('v181_wuhan_stalemate_1938').choices[0]
  wuhan.effectCode = wuhan.effectCode.split('|').filter(c => !/spirit_(united_front_1937|protracted_war_guerrilla)/.test(c)).join('|')
  revise('burma_road_1941', 1938, 12, null, { conditions: [war('japan', 'roc'), holding('yunnan', '昆明'), peace('yunnan', 'uk_india')] },
    '滇缅公路通车', '云南经畹町通往缅甸的公路贯通',
    '沿线各族民众参与筑路。1938 年底，通往缅甸的公路成为外来物资进入中国西南的重要通道。',
    ['开通国际运输', '云南和国民政府获得物资，通车不会自动缔结军事同盟。', 'ic:roc:8|ic:yunnan:6|gold_months:yunnan:1'],
    ['先整修沿线设施', '云南承担费用，改善地方经济。', 'gold_months:yunnan:-1|tech:yunnan:economy:20'])

  for (const id of ['changsha_1939_china31', 'v181_changsha_furnace_1939', 'v3904_c37_changsha']) {
    revise(id, 1939, 9, null, { conditions: [war('japan', 'roc'), holding('roc', '长沙'),
      any(near('japan', '长沙', '岳阳', '南昌'), holding('japan', '武汉', '岳阳', '南昌'))] },
      '第一次长沙会战', '日军从湘北、鄂南和赣北等地发起进攻',
      '第九战区由薛岳指挥，依托湘北河流和丘陵抵抗。战事延续到十月，后来的几次长沙会战各有不同背景。',
      ['保卫长沙', '守军防御暂时加强。', 'buff:roc:湘北守备:0:20:1:0:90'],
      ['撤出部分守军', '保留人力，安定下降。', 'manpower:roc:5|stability:roc:-4'])
  }
  mutuallyExclusive('changsha_1939_china31', 'v181_changsha_furnace_1939')
  for (const id of ['kunlun_pass_1939', 'v39_c37_kunlun_pass_1939']) {
    const e = get(id)
    e.conditions = [war('japan', 'roc'), alive('guangxi'), any(near('japan', '南宁', '昆仑关'), holding('japan', '南宁', '钦州'))]
    e.maxYear = 1940
  }
  revise('zaoyi_zhang_zizhong_1940', 1940, 5, 16, {
    title: '枣宜会战与张自忠', headline: '第五战区在鄂北作战',
    body: '史载第三十三集团军总司令张自忠在枣宜会战期间渡河指挥，五月十六日在湖北宜城南瓜店附近殉国。',
    conditions: [war('japan', 'roc'), any(near('japan', '襄阳', '宜城', '随州', '枣阳'), holding('japan', '武汉', '随州'))]
  })
  for (const id of ['hundred_regiments_1940', 'v181_hundred_regiments_1940', 'v3904_c37_hundred_regiments']) {
    revise(id, 1940, 8, 20, { conditions: [resistance(), north()] },
      '百团大战', '八路军各部在华北发动大规模作战',
      '八路军总部组织各部于八月二十日开始行动，战事延续数月。参战部队陆续增加，百团大战的名称也在作战过程中形成。',
      ['各部协同行动', '八路军士气提高，日军补给开支增加。', 'morale:cpc:16|gold_months:japan:-2'],
      ['分散休整', '巩固根据地，恢复人力。', 'manpower:cpc:6|stability:cpc:4'])
  }
  mutuallyExclusive('hundred_regiments_1940', 'v181_hundred_regiments_1940')
  revise('v3904_c37_hongkong_1941', 1941, 12, 8, { conditions: [holding('uk_hk', '香港')] },
    '香港战事', '太平洋战争爆发，日军向香港进攻',
    '日军十二月八日向香港发起进攻，港英当局于十二月二十五日投降。中国远征军入缅是次年的事。',
    ['进攻香港', '日英开战，香港守备动员，香港归属由本局战况决定。', 'war:japan:uk_hk:1|fortify:uk_hk:3'],
    ['推迟进攻', '日军暂时放弃进攻香港，维持戒备。', 'gold_months:japan:-1'])
  revise('v181_hump_expedition_1942', 1942, 5, null, { conditions: [war('japan', 'roc')] },
    '驼峰航线', '滇缅交通受阻，援华物资转由空中运输',
    '缅甸战局恶化后，中美两国逐步发展从印度飞往中国西南的空运航线。滇西和缅北反攻以及中印公路通车是以后的事。',
    ['组织空运', '国民政府支付运输开支，获得空运援助。', 'gold_months:roc:-1|spirit:roc:spirit_hump_airlift_lend_lease:0'],
    ['优先维持陆路', '增加道路投入，地方经济改善。', 'gold_months:roc:-1|tech:roc:economy:15'])
  for (const id of ['xuefeng_1945', 'v181_xuefeng_victory_1945']) {
    revise(id, 1945, 4, null, { conditions: [war('japan', 'roc'),
      any(near('japan', '雪峰山', '芷江', '邵阳', '衡阳'), holding('japan', '长沙', '衡阳', '邵阳'))] },
      '湘西会战', '日军向芷江方向推进，双方会战于雪峰山一带',
      '一九四五年四月，日军发动湘西攻势。中国守军利用山地展开防御，随后转入反击。战事延续至六月。',
      ['组织湘西防御', '守军防御暂时加强，日军士气下降。', 'buff:roc:湘西防御:0:20:1:0:90|morale:japan:-10'],
      ['集中兵力保卫芷江', '增修防务，消耗部分军费。', 'fortify:roc:4|gold_months:roc:-1'])
  }
  mutuallyExclusive('xuefeng_1945', 'v181_xuefeng_victory_1945')
  const shared = get('v181_xuefeng_victory_1945')
  shared.obsoleteIf=shared.obsoleteIf.filter(c=>!['xiangxi_xuefeng_1945','v39_w2a_west_hunan_1945'].includes(c.eventId))
  for (const id of ['xiangxi_xuefeng_1945','v39_w2a_west_hunan_1945']) {
    const legacy = get(id)
    for (const key of ['title','headline','body','effectSummary','choices','conditions']) legacy[key]=structuredClone(shared[key])
    date(legacy, 1945, 4, null, shared.dateLabel)
    if (!shared.obsoleteIf.some(c=>c.eventId===id)) shared.obsoleteIf.push({type:'eventFired',eventId:id})
  }
  revise('northeast_liberation_1945', 1945, 8, 9, { conditions: [northeast()], title: '苏联对日参战',
    headline: '苏军向日本在东北的控制区推进', body: '苏联在八月八日对日宣战，次日向中国东北进军。日本宣布接受《波茨坦公告》和签署投降书分别发生在此后的八月和九月。' })

  // Other campaigns. Separate actions and results that were previously paid
  // twice, share the same choice ledger, and keep the narrative in sequence.
  revise('op1840_humen_defense', 1841, 2, 26, { conditions: [war('uk_1840', 'qing_1840')] },
    '虎门战事', '英军进攻虎门，广东水师抵抗',
    '广东水师提督关天培率部在虎门抵抗，二月二十六日殉国。广州附近的三元里民众抗英斗争发生在五月。',
    ['增援虎门', '清方增修守备，士气提高。', 'fortify:qing_1840:4|morale:qing_1840:10'],
    ['收缩海防', '清方节省部分开支。', 'gold_months:qing_1840:1'])
  revise('v3885_op_sanyuanli_militia', 1841, 5, null, { conditions: [war('uk_1840', 'qing_1840')] })
  revise('op1840_tokugawa_black_ships_warning', 1842, 8, null, { targetSpecId: null, obsoleteIf: [] },
    '幕府调整对外船政策', '鸦片战争的消息传到日本',
    '德川幕府于天保十三年调整一概驱逐外国船只的政策，允许向遇险船只提供柴薪、淡水和食物。此时《海国图志》尚未在日本传播。',
    ['准许向遇险船只补给', '幕府支出救助费用，局势有所缓和。', 'gold_months:tokugawa_1840:-1|stability:tokugawa_1840:6'],
    ['维持原有政策', '幕府加强沿岸守备。', 'fortify:tokugawa_1840:2'])
  revise('op1840_treaty_of_nanjing', 1842, 8, 29)
  revise('v3885_jw_pungdo_declaration', 1894, 8, 1, {
    minDay: 1, title: '中日正式宣战', headline: '丰岛海战后，中日于八月一日正式宣战',
    body: '七月二十五日，日军在丰岛附近袭击清方船只。八月一日，清政府与日本政府分别正式宣战，战事继续扩大。'
  })
  revise('v3885_jw_shimonoseki_taiwan', 1895, 4, 17, { conditions: [war('qing_1894', 'japan_1894')],
    title: '马关议和', headline: '中日代表在马关商议停战条件',
    body: '清政府代表李鸿章、李经方等与日本代表签署《马关条约》。条约涉及割让台湾、澎湖列岛、辽东半岛和赔款等，随后引发多方反对。'
  })
  revise('jw1894_triple_intervention', 1895, 4, 23, { ...after('v3885_jw_shimonoseki_taiwan'),
    conditions: [peace('qing_1894', 'japan_1894'), alive('qing_1894')],
    body: '《马关条约》签订后，俄、德、法三国就辽东半岛问题向日本提出交涉。辽东的处置与台湾、澎湖的处置此后分开。'
  })
  revise('v39_lb_menglianggu_1947', 1947, 3, 18, { conditions: [civilWar()] },
    '中共中央撤离延安', '国民党军进攻陕北，中央机关转移',
    '三月十八日，毛泽东、周恩来等撤离延安，继续转战陕北。延安的实际归属以本局局势为准。',
    ['转移机关', '解放区支付转移费用，保留组织力量。', 'gold_months:cpc_1946:-1|stability:cpc_1946:4'],
    ['留守延安', '加强守备。', 'fortify:cpc_1946:3'])
  revise('lb1946_menglianggu_victory', 1947, 5, 16, { conditions: [civilWar()] },
    '孟良崮战役', '华东野战军与整编第七十四师在沂蒙山区作战',
    '五月中旬，华东野战军在山东孟良崮一带与国民党军整编第七十四师交战。战事在十六日结束，山东战局发生变化。',
    ['集中力量作战', '华东野战军士气上升，对方士气下降。', 'morale:cpc_1946:16|morale:roc_1946:-10'],
    ['保存主力', '巩固防线，保留经济资源。', 'fortify:cpc_1946:2'])
  revise('v39_lb_dabie_mountains_1947', 1947, 6, 30, { conditions: [civilWar()] },
    '刘邓大军渡过黄河', '晋冀鲁豫野战军进入鲁西南',
    '刘伯承、邓小平率部渡过黄河，展开鲁西南战役。向大别山进军是在此后的八月。',
    ['渡河进军鲁西南', '解放区承担部队转移开支。', 'gold_months:cpc_1946:-1'],
    ['暂留黄河北岸', '巩固原有防线，暂停后续南下。', 'fortify:cpc_1946:3'])
  revise('lb1946_dabie_mountains_leap', 1947, 8, null, { ...after('v39_lb_dabie_mountains_1947'), conditions: [civilWar()] },
    '挺进大别山', '刘伯承、邓小平率部从鲁西南向大别山转进',
    '鲁西南战役后，刘邓大军于八月向大别山进军。战线随之向中原地区扩展。',
    ['转进大别山', '部队短期行动能力提高。', 'buff:cpc_1946:转进大别山:10:10:1.1:0:120'],
    ['留在鲁西南', '部队休整，加强防务。', 'fortify:cpc_1946:2'])
  revise('v39_lb_land_reform_1947', 1947, 9, 13, {},
    '全国土地会议闭幕', '西柏坡会议通过《中国土地法大纲》',
    '全国土地会议在西柏坡召开，九月十三日通过《中国土地法大纲》。会议通过与中共中央正式公布是两个时间节点。',
    ['通过大纲', '组织地方准备，需要支付行政费用。', 'gold_months:cpc_1946:-1'],
    ['继续讨论', '暂缓公布，维持原有政策。', 'stability:cpc_1946:4'])
  revise('v3885_lb_land_reform_outline', 1947, 10, 10, { ...after('v39_lb_land_reform_1947') },
    '公布《中国土地法大纲》', '中共中央公布土地改革文件',
    '全国土地会议通过大纲后，中共中央于十月十日正式公布。各地推行土地改革的进度并不一致。',
    ['逐步推行改革', '解放区获得地方动员支持。', 'manpower:cpc_1946:8|stability:cpc_1946:5'],
    ['分区试行', '优先安定地方。', 'stability:cpc_1946:8'])
  revise('v3885_lb_gold_yuan_crisis', 1948, 8, 19, { requiresEvent: null, requiresHistoricalChoice: false,
    title: '金圆券发行', headline: '国民政府公布财政经济紧急处分令',
    body: '国民政府宣布发行金圆券，限期收兑金银、外汇，并试图冻结物价。市场反应和政策后果将在此后显现。'
  })
  revise('v39_lb_gold_yuan_collapse_1948', 1948, 11, null, { ...after('v3885_lb_gold_yuan_crisis') },
    '金圆券限价失效', '物价上涨，货币信用继续下降',
    '八月推出的币制改革未能遏止通货膨胀。十一月，限价政策难以维持，金圆券购买力继续下跌。',
    ['放宽限价', '国民政府税收和安定受到冲击。', 'gold_months:roc_1946:-2|stability:roc_1946:-10'],
    ['进一步紧缩支出', '财政开支收紧，工业生产受到影响。', 'ic:roc_1946:-3|stability:roc_1946:-4'])
  revise('v3885_lb_beiping_peace_talks', 1949, 4, 1, { conditions: [civilWar()] })
  revise('lb1946_yangtze_crossing_1949', 1949, 4, 20, { ...after('v3885_lb_beiping_peace_talks') })
}

export const retiredTheaterEvents = Object.freeze({})

export function reviseTheaters(events, build) {
  const byId = new Map(events.map(event => [event.id, event]))
  if (build >= 626) japan(byId)
  if (build >= 629) china(byId)
}
