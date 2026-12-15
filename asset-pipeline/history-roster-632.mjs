// Corrections apply to decoded official data before the compiler signs both copies.
// See docs/HISTORY_ROSTER_632.md. Re-running any completed build is safe.
function row(roster, id, index) {
  const nation = roster[id]?.find(n => n.nationIndex === index)
  if (!nation) throw new Error(`Missing roster ${id}[${index}]`)
  return nation
}

function country(pack, id, index) {
  const nation = pack.scenarios.find(s => s.id === id)?.nations[index]
  if (!nation) throw new Error(`Missing scenario ${id}[${index}]`)
  return nation
}

function amend(person, name, values) {
  if (person?.name !== name && (!values.name || person?.name !== values.name)) {
    throw new Error(`Expected ${name}, got ${person?.name}`)
  }
  Object.assign(person, values)
}

function dateOfBirth(age, birthYear, birthMonth, birthDay) {
  return {age, birthYear, birthMonth, birthDay}
}

function openingAges(roster, pack) {
  const queens = [
    ['victorian_1836', 9, '伊莎贝拉二世', dateOfBirth(5, 1830, 10, 10)],
    ['victorian_1836', 10, '玛丽亚二世', dateOfBirth(16, 1819, 4, 4)],
    ['europe_1870', 3, '维多利亚女王', dateOfBirth(51, 1819, 5, 24)],
    ['opium_1840', 1, '维多利亚', dateOfBirth(21, 1819, 5, 24)],
    ['jiawu_1894', 4, '维多利亚', dateOfBirth(75, 1819, 5, 24)],
    ['seven_years_1756', 3, '玛丽亚·特蕾莎', dateOfBirth(39, 1717, 5, 13)],
    ['seven_years_1756', 4, '伊丽莎白·彼得罗芙娜', dateOfBirth(46, 1709, 12, 29)],
  ]
  for (const [id, i, name, birth] of queens) {
    amend(row(roster, id, i).founder, name, {gender: 1, ...birth})
  }
  amend(row(roster, 'barbarossa_1941', 4).founder, '菲利普·贝当', dateOfBirth(85, 1856, 4, 24))
  amend(row(roster, 'victorian_1836', 15).founder, '佩德罗二世', {
    ...dateOfBirth(10, 1825, 12, 2), title: '巴西皇帝',
  })
  Object.assign(country(pack, 'victorian_1836', 9), {
    headOfGovernment: '玛丽亚·克里斯蒂娜', headOfGovernmentTitle: '摄政王太后',
  })
  Object.assign(country(pack, 'victorian_1836', 15), {
    rulerTitle: '巴西皇帝', headOfGovernment: '迪奥戈·费若', headOfGovernmentTitle: '帝国摄政',
  })
  // The office of regent does not make its holder heir to the throne.
  for (const i of [9, 15]) {
    const n = row(roster, 'victorian_1836', i)
    n.successors = n.successors.filter(p => !['迪奥戈·费若', '巴尔多梅罗·埃斯帕特罗'].includes(p.name))
  }
  amend(row(roster, 'zhanguo_260bce', 0).successors.find(p => p.name === '嬴政'), '嬴政', {
    title: '秦王', birthYear: -259, earliestYear: -247, age: 12, relationNote: '秦庄襄王之子',
  })
  amend(row(roster, 'sengoku_1560', 9).successors.find(p => p.name === '伊达政宗'), '伊达政宗', {
    title: '伊达家当主', birthYear: 1567, earliestYear: 1584, age: 17, relationNote: '伊达辉宗之子',
  })
}


// 能确定生年、未确定生日的战国人物按公历年差估龄。提前继位只限有据的顺位。
// 未知实际官职时采用地域或家臣身份，不把后世追赠头衔写入开局。
function japan(roster) {
  const clan = i => row(roster, 'sengoku_1560', i)
  const remove = (i, ...names) => {
    const n = clan(i)
    n.notables = n.notables.filter(p => !names.includes(p.name))
  }
  remove(0, '竹中半兵卫', '九鬼嘉隆')
  remove(1, '太原雪斋遗弟子')
  remove(11, '朝仓宗滴')
  // 万福丸未继任浅井家，出生年份亦存疑。
  clan(16).successors = clan(16).successors.filter(p => p.name !== '浅井万福丸')
  const notables = [
    [0, '明智光秀', 1528, 1569, 1582, '织田家臣', '生年有异说，约永禄十二年起仕于织田氏'],
    [0, '黑田官兵卫', 1546, 1575, 1604, '播磨武将', '天正三年赴岐阜谒见信长'],
    [9, '片仓景纲', 1557, 1575, 1615, '伊达家臣', '曾任政宗的傅役'],
    [12, '竹中半兵卫', 1544, 1562, 1579, '美浓竹中氏家主', '继承家督后仕于斋藤龙兴'],
    [18, '九鬼嘉隆', 1542, 1560, 1600, '志摩水军', '初属伊势北畠氏，后归织田'],
    [22, '鲑延秀纲', 1562, 1583, 1646, '出羽武将', '归属最上氏的年份有异说，此处取较晚记载'],
  ]
  for (const [i, name, birthYear, earliestYear, deathYear, title, relationNote] of notables) {
    amend(clan(i).notables.find(p => p.name === name), name, {
      birthYear, earliestYear, deathYear, title, relationNote, age: earliestYear - birthYear,
    })
  }
  // 保留亲属与师承，不能将年幼继承人作为其父的部将或家督预先出场。
  const oda = clan(0)
  if (!oda.successors.some(p => p.name === '织田秀信')) {
    oda.successors.splice(1, 0, {
      name: '织田秀信', surname: '织田', given: '秀信', title: '织田家当主', age: 2,
      gender: 0, military: 20, administrative: 20, diplomatic: 20, charisma: 20, traits: [],
      role: 'Successor', relationNote: '幼名三法师，织田信忠之子，清须会议所立',
    })
  }
  const succession = [
    [0, '织田信忠', 1557, 1575, '织田家当主'],
    [0, '织田秀信', 1580, 1582, '织田家当主'],
    [1, '今川氏真', 1538, 1560, '今川家当主'],
    [2, '武田胜赖', 1546, 1573, '武田家当主'],
    [3, '上杉景胜', 1556, 1578, '上杉家当主'],
    [4, '北条氏直', 1562, 1580, '北条家当主'],
    [5, '毛利辉元', 1553, 1563, '毛利家当主'],
    [7, '岛津义久', 1533, 1566, '岛津家当主'],
    [8, '大友义统', 1558, 1576, '大友家当主'],
    [9, '伊达辉宗', 1544, 1565, '伊达家当主'],
    [9, '伊达政宗', 1567, 1584, '伊达家当主'],
    [12, '斋藤龙兴', 1548, 1561, '斋藤家当主'],
    [14, '德川秀忠', 1579, 1605, '征夷大将军'],
    [15, '足利义昭', 1537, 1568, '征夷大将军'],
    [20, '宇喜多秀家', 1572, 1581, '宇喜多家当主'],
  ]
  for (const [i, name, birthYear, earliestYear, title] of succession) {
    amend(clan(i).successors.find(p => p.name === name), name, {
      birthYear, earliestYear, title, age: earliestYear - birthYear,
    })
  }
  amend(clan(5).founder, '毛利元就', {birthYear: 1497, age: 63})
  amend(clan(7).founder, '岛津贵久', {birthYear: 1514, age: 46})
  amend(clan(16).founder, '浅井长政', {birthYear: 1545, age: 15})
}


function leader(n, identity, label) {
  const name = identity.given + '·' + identity.surname
  n.founder = {...identity, name, gender: 0, role: 'Ruler'}
  const house = n.families.find(f => f.isRuling)
  if (house) Object.assign(house, {surname: identity.surname, label})
  n.families = n.families.filter(f => f.isRuling || f.surname !== identity.surname)
  n.successors = n.successors.filter(p => p.name !== name)
  n.notables = n.notables.filter(p => p.name !== name)
}

function publishLeader(n, spec) {
  const f = n.founder
  Object.assign(spec, {
    rulerName: f.name, rulerTitle: f.title, rulerMilitary: f.military, rulerAdmin: f.administrative,
    rulerDiplo: f.diplomatic, rulerCharisma: f.charisma, rulerTraits: f.traits,
  })
}

function europe(roster, pack) {
  for (const [id, index, age] of [['ww1_1914', 9, 33], ['ww2_eve_1936', 10, 55], ['ww2_europe_1939', 10, 59]]) {
    amend(row(roster, id, index).founder, '威廉明娜', dateOfBirth(age, 1880, 8, 31))
  }
  for (const [id, age] of [['ww2_eve_1936', 39], ['ww2_europe_1939', 43]]) {
    amend(row(roster, id, 17).founder, '夏洛特女大公', dateOfBirth(age, 1896, 1, 23))
  }
  for (const [id, age] of [['ww2_eve_1936', 64], ['ww2_europe_1939', 68]]) {
    const france = row(roster, id, 3)
    leader(france, {
      given: '阿尔贝', surname: '勒布伦', title: '法兰西共和国总统', ...dateOfBirth(age, 1871, 8, 29),
      military: 60, administrative: 78, diplomatic: 80, charisma: 76, traits: ['Patient', 'Administrator'],
      relationNote: '第三共和国总统，内阁由总理主持',
    }, '第三共和国总统府')
    // 不把总理名单当作总统法定继任顺位。
    france.successors = []
    if (id === 'ww2_eve_1936') {
      france.parties[0].name = '社会党及左翼盟友'
      france.notables = france.notables.filter(p => p.name !== '马克西姆·魏刚')
    }
    for (const p of france.notables) {
      if (p.name === '夏尔·戴高乐') {
        Object.assign(p, {title: id === 'ww2_eve_1936' ? '陆军中校' : '陆军上校', relationNote: '机械化部队倡议者'})
      }
      if (p.name === '弗朗索瓦·达尔朗' && id === 'ww2_eve_1936') p.title = '海军将领'
      if (p.name === '马克西姆·魏刚') p.title = '东地中海战区指挥官'
    }
  }
  const spain = row(roster, 'ww2_eve_1936', 6)
  leader(spain, {
    given: '尼塞托', surname: '阿尔卡拉-萨莫拉', title: '西班牙共和国总统', age: 58,
    military: 54, administrative: 80, diplomatic: 80, charisma: 78, traits: ['Patient', 'Diplomatic'],
    relationNote: '第二共和国总统，1936 年 4 月被罢免',
  }, '第二共和国总统府')
  spain.power.isLifetimeRuler = false
  spain.power.termYears = 6
  spain.parties[0].name = '中右翼议会派'
  spain.successors = [{
    name: '迭戈·马丁内斯·巴里奥', surname: '马丁内斯·巴里奥', given: '迭戈', title: '西班牙共和国代总统',
    age: 52, birthYear: 1883, earliestYear: 1936, gender: 0, military: 51, administrative: 79, diplomatic: 80,
    charisma: 74, traits: ['Patient'], role: 'Successor', relationNote: '议会议长，1936 年 4 月至 5 月代行总统职权',
  }, {
    name: '曼努埃尔·阿萨尼亚', surname: '阿萨尼亚', given: '曼努埃尔', title: '西班牙共和国总统',
    age: 56, birthYear: 1880, earliestYear: 1936, gender: 0, military: 66, administrative: 80, diplomatic: 80,
    charisma: 82, traits: ['Scholar', 'Reformer', 'Patient'], role: 'Successor', relationNote: '共和国左翼领袖',
  }]
  const spanishRoles = ['社会主义工人党领袖', '西班牙陆军军官', '西班牙陆军将领']
  spain.notables.forEach((p, i) => {
    if (spanishRoles[i]) Object.assign(p, {title: spanishRoles[i], relationNote: ''})
  })

  // 1944 年 6 月沿用吕蒂，曼纳海姆同时在名将册与总统候选队列里，只建一个人。
  const finland = row(roster, 'europe_1944', 9)
  const earlier = row(roster, 'barbarossa_1941', 7)
  leader(finland, {...earlier.founder, age: 55, birthYear: 1889}, '芬兰共和国总统府')
  const marshal = {
    name: '卡尔·曼纳海姆', given: '卡尔', surname: '曼纳海姆', ...dateOfBirth(77, 1867, 6, 4),
    gender: 0, military: 96, administrative: 90, diplomatic: 90, charisma: 96,
    traits: ['Genius', 'Strategist', 'Beloved', 'Diplomatic'], relationNote: '时任芬兰国防军总司令',
  }
  finland.notables = finland.notables.filter(p => p.name !== marshal.name)
  finland.notables.unshift({...marshal, role: 'WarCommander', title: '芬兰国防军总司令'})
  finland.successors = finland.successors.filter(p => p.name !== marshal.name)
  finland.successors.unshift({...marshal, role: 'Successor', title: '芬兰总统', earliestYear: 1944})
  for (const p of finland.notables) {
    if (p.name === '卡尔·厄施' || p.name === '亚尔马·西拉斯沃') p.title = '芬兰陆军将领'
  }
  publishLeader(finland, country(pack, 'europe_1944', 9))

  // 联邦主席是合议制下的年度主持人。总司令留在将领名录，不得占用主席席位。
  const swiss = [
    ['ww1_1914', 11, '阿图尔', '霍夫曼', dateOfBirth(57, 1857, 6, 19)],
    ['ww2_eve_1936', 18, '阿尔贝特', '迈耶', {age: 65}],
    ['ww2_europe_1939', 18, '菲利普', '埃特', dateOfBirth(47, 1891, 12, 21)],
    ['barbarossa_1941', 14, '恩斯特', '韦特', dateOfBirth(63, 1877, 8, 27)],
    ['europe_1944', 14, '瓦尔特', '施坦普夫利', dateOfBirth(59, 1884, 12, 3)],
  ]
  for (const [id, i, given, surname, birthday] of swiss) {
    const n = row(roster, id, i)
    const old = n.founder
    if (['乌尔里希·维勒', '亨利·吉桑'].includes(old.name) && !n.notables.some(p => p.name === old.name)) {
      const title = id === 'ww1_1914' ? '瑞士陆军军官' : '瑞士联邦总司令'
      n.notables.unshift({...old, title, age: id === 'ww1_1914' ? 66 : old.age, role: 'WarCommander', relationNote: ''})
    }
    leader(n, {
      given, surname, title: '瑞士联邦主席', ...birthday, military: 55, administrative: 88, diplomatic: 88,
      charisma: 80, traits: ['Patient', 'Administrator'], relationNote: '联邦委员会轮值主席，集体执政',
    }, '瑞士联邦委员会')
    n.successors = n.successors.filter(p => p.name !== '亨利·吉桑')
    n.notables = n.notables.filter(p => !['阿尔卑斯航空司令', '恩斯特·诺布斯', '鲁道夫·明格'].includes(p.name))
    if (id === 'barbarossa_1941' || id === 'europe_1944') publishLeader(n, country(pack, id, i))
  }
}

// 填补缺失的继承人。即位年份只决定最早可用时间，不能取代事件强制换人。
function record(n, {name, surname, given, title, age, birthYear, earliestYear, relationNote,
                    role = 'Successor', ...dates}) {
  const list = role === 'Successor' ? n.successors : n.notables
  if (!list.some(p => p.name === name)) {
    list.push({
      name, surname, given, title, age, birthYear, earliestYear, relationNote, role,
      military: 55, administrative: 65, diplomatic: 65, charisma: 60, traits: [], gender: 0,
      ...dates,
    })
  }
}

function exclude(n, ...names) {
  n.notables = n.notables.filter(p => !names.includes(p.name))
  n.successors = n.successors.filter(p => !names.includes(p.name))
}

function asia(roster) {
  const n31 = i => row(roster, 'china_1931', i)
  const n37 = i => row(roster, 'china_1937', i)
  const n41 = i => row(roster, 'ww2_asia_1941', i)
  // 把名义元首、行政与军事职务分开。蒋中正在 1943 年才接任主席。
  const roc = n37(0)
  if (roc.founder.name !== '林森') {
    const lin = roc.successors.find(p => p.name === '林森')
    if (!lin || roc.founder.name !== '蒋中正') throw new Error('Unexpected ROC presidency in 1937')
    const jiang = {...roc.founder, ...dateOfBirth(49, 1887, 10, 31), relationNote: '主持行政院及军事委员会'}
    roc.founder = {...lin, role: 'Ruler'}
    roc.successors = [{...jiang, role: 'Successor', title: '国民政府主席', earliestYear: 1943}]
    roc.notables.unshift({...jiang, role: 'WarCommander', title: '行政院院长兼军事委员会委员长'})
    Object.assign(roc.families.find(f => f.isRuling), {surname: '林', label: '国民政府主席府'})
  }
  for (const [n, age] of [[roc, 69], [n41(0), 73]]) {
    amend(n.founder, '林森', {...dateOfBirth(age, 1868, 2, 11), relationNote: '国民政府主席'})
  }
  const jiang41 = n41(0).notables.find(p => p.name === '蒋中正')
  if (jiang41 && !n41(0).successors.some(p => p.name === '蒋中正')) {
    n41(0).successors.unshift({...jiang41, ...dateOfBirth(54, 1887, 10, 31), role: 'Successor',
      title: '国民政府主席', earliestYear: 1943})
  }
  const titles = [
    [n31(2), '毛泽东', '红一方面军总政治委员', '中央苏区领导人'],
    [n31(4), '阎锡山', '晋绥地方首领', '晋绥军人物'],
    [n31(6), '刘湘', '川军总司令', '四川地方军政首领'],
    [n37(1), '毛泽东', '中央军委主席', '中共中央领导人'],
    [n37(4), '德穆楚克栋鲁普', '德王', '伪蒙古军政府人物'],
    [n37(5), '阎锡山', '太原绥靖公署主任', '晋绥军首领'],
    [n37(6), '韩复榘', '山东省主席', '主政山东'],
    [n37(7), '李宗仁', '桂系主政者', '新桂系首领'],
    [n37(8), '刘湘', '四川省主席', '川军首领'],
    [n37(9), '龙云', '云南省主席', '主政云南'],
    [n37(10), '马步芳', '青海地方军政首领', '青海马家军人物'],
    [n41(7), '道格拉斯·麦克阿瑟', '美国远东陆军总司令', '驻菲律宾'],
    [row(roster, 'beifa_1927', 1), '张作霖', '安国军总司令', '奉系首领'],
    [row(roster, 'beifa_1927', 6), '刘湘', '国民革命军第二十一军军长', '四川军政人物'],
  ]
  for (const [n, name, title, relationNote] of titles) amend(n.founder, name, {title, relationNote})
  n37(4).parties[0].name = '伪蒙古军政府'
  exclude(n37(11), '张培元')
  record(n37(11), {name: '毛泽民', surname: '毛', given: '泽民', role: 'Treasurer',
    ...dateOfBirth(42, 1896, 4, 3), title: '新疆财政工作者', earliestYear: 1938, deathYear: 1943,
    relationNote: '化名周彬，赴新疆整顿财政'})
  record(row(roster, 'beifa_1927', 6), {name: '潘文华', surname: '潘', given: '文华', role: 'WarCommander',
    birthYear: 1886, age: 41, title: '川军师长', relationNote: '刘湘部将'})
  exclude(n31(6), '龙云')
  exclude(row(roster, 'beifa_1927', 1), '郭松龄')
  // 12 月 1 日的尼米兹尚在美国海军航海局，不能在菲律宾和太平洋各建一人。
  const nimitz = n41(7).notables.find(p => p.name === '切斯特·尼米兹')
  if (nimitz) record(n41(12), {...nimitz, title: '美国海军航海局局长', relationNote: '时在华盛顿任职'})
  exclude(n41(7), '威廉·哈尔西', '雷蒙德·斯普鲁恩斯', '切斯特·尼米兹')
  const role31 = {
    '张治中': '陆军军官', '卫立煌': '陆军将领', '张自忠': '西北军将领', '杜聿明': '陆军军官',
    '孙立人': '陆军军官', '王耀武': '陆军军官', '马占山': '东北军将领', '杨靖宇': '中共地下工作者',
    '林彪': '红四军军长', '粟裕': '红军指挥员', '刘伯承': '红军将领', '聂荣臻': '中共干部',
    '罗荣桓': '红军政治工作干部', '陈毅': '红军将领', '左权': '红军指挥员',
    '冈村宁次': '日本陆军军官', '格奥尔基·朱可夫': '苏联骑兵军官',
  }
  const role37 = {
    '何应钦': '军政部长', '张自忠': '第三十八师师长', '杜聿明': '陆军军官', '白崇禧': '桂系将领',
    '朱德': '红军总司令', '叶挺': '革命军人', '山下奉文': '日本陆军军官', '丰田副武': '日本海军将领',
    '詹姆斯·萨默维尔': '英国海军将领', '威廉·斯利姆': '英国陆军军官',
    '尼古拉·库兹涅佐夫': '苏联海军军官', '卢汉': '滇军将领', '孙渡': '滇军将领',
    '安恩溥': '滇军将领', '让·德古': '法国海军将领',
  }
  const role41 = {
    '卫立煌': '国民革命军将领', '宋子文': '外交代表', '周恩来': '中共中央南方局书记',
    '栗林忠道': '日本陆军将领', '铃木贯太郎': '枢密顾问官', '喜多诚一': '日本陆军将领',
    '基里尔·梅列茨科夫': '苏联陆军将领', '威廉·斯利姆': '英国陆军将领',
    '路易斯·蒙巴顿': '英国海军军官', '乔纳森·温莱特': '驻菲美军将领',
    '威廉·哈尔西': '美国海军将领', '雷蒙德·斯普鲁恩斯': '美国海军将领',
  }
  for (const [id, roles] of [['china_1931', role31], ['china_1937', role37], ['ww2_asia_1941', role41]]) {
    for (const n of roster[id]) for (const p of [...n.notables, ...n.successors]) {
      let title = roles[p.name]
      if (!title && id === 'china_1937') {
        if (/八路军|新四军|第一一五师|第一二九师|第一二〇师/.test(p.title)) title = '红军将领'
        if (/集团军|战区/.test(p.title)) title = '中国军队将领'
        if (/华北方面军|上海派遣军/.test(p.title)) title = '日本陆军将领'
      }
      if (title) Object.assign(p, {title, relationNote: ''})
    }
  }
  for (const n of [n31(3), n37(2), n41(2), row(roster, 'coldwar_1950', 8)]) {
    amend(n.successors.find(p => p.name === '明仁'), '明仁', {
      ...dateOfBirth(55, 1933, 12, 23), title: '天皇', earliestYear: 1989, relationNote: '裕仁之子',
    })
  }
  for (const [id, index, name, birthday] of [
    ['beifa_1927', 0, '蒋中正', dateOfBirth(39, 1887, 10, 31)],
    ['china_1931', 0, '蒋中正', dateOfBirth(43, 1887, 10, 31)],
    ['china_1931', 2, '毛泽东', dateOfBirth(37, 1893, 12, 26)],
    ['china_1937', 1, '毛泽东', dateOfBirth(43, 1893, 12, 26)],
    ['ww2_asia_1941', 1, '毛泽东', dateOfBirth(47, 1893, 12, 26)],
    ['ww2_asia_1941', 12, '富兰克林·罗斯福', dateOfBirth(59, 1882, 1, 30)],
    ['liberation_1946', 0, '毛泽东', dateOfBirth(52, 1893, 12, 26)],
    ['liberation_1946', 1, '蒋中正', dateOfBirth(58, 1887, 10, 31)],
    ['opium_1840', 4, '尼古拉一世', dateOfBirth(43, 1796, 7, 6)],
    ['jiawu_1894', 6, '朱拉隆功', dateOfBirth(40, 1853, 9, 20)],
    ['jiawu_1894', 1, '睦仁', dateOfBirth(41, 1852, 11, 3)],
    ['jiawu_1894', 3, '亚历山大三世', dateOfBirth(49, 1845, 3, 10)],
    ['jiawu_1894', 5, '让·卡西米尔-佩里埃', dateOfBirth(46, 1847, 11, 8)],
  ]) amend(row(roster, id, index).founder, name, birthday)
  for (const [n, age] of [[n31(9), 52], [n37(17), 58], [n41(4), 62], [row(roster, 'liberation_1946', 3), 67]]) {
    amend(n.founder, '约瑟夫·斯大林', {...dateOfBirth(age, 1878, 12, 18), relationNote: '苏联领导人'})
  }
  const opium = i => row(roster, 'opium_1840', i)
  const jiawu = i => row(roster, 'jiawu_1894', i)
  amend(opium(3).founder, '李焞', {
    name: '李烉', surname: '李', given: '烉', relationNote: '纯元王后垂帘听政', ...dateOfBirth(12, 1827, 9, 8),
  })
  record(opium(0), {name: '爱新觉罗·奕詝', surname: '爱新觉罗', given: '奕詝', title: '清帝',
    age: 18, birthYear: 1831, earliestYear: 1850, relationNote: '道光帝第四子'})
  record(opium(4), {name: '亚历山大二世', surname: '罗曼诺夫', given: '亚历山大', title: '全俄皇帝',
    ...dateOfBirth(36, 1818, 4, 29), earliestYear: 1855, relationNote: '尼古拉一世之长子'})
  record(opium(3), {name: '李昪', surname: '李', given: '昪', title: '朝鲜哲宗',
    age: 18, birthYear: 1831, earliestYear: 1849, relationNote: '宪宗无嗣，由纯元王后迎立'})
  record(opium(3), {name: '纯元王后', surname: '金', given: '', title: '大王大妃', role: 'Chancellor',
    age: 51, gender: 1, birthYear: 1789, relationNote: '宪宗祖母，代行王事'})
  record(jiawu(0), {name: '爱新觉罗·溥仪', surname: '爱新觉罗', given: '溥仪', title: '清帝',
    ...dateOfBirth(2, 1906, 2, 7), earliestYear: 1908, relationNote: '载沣之长子，光绪帝之侄'})
  record(jiawu(1), {name: '嘉仁', surname: '', given: '嘉仁', title: '天皇',
    ...dateOfBirth(32, 1879, 8, 31), earliestYear: 1912, relationNote: '睦仁之子'})
  record(jiawu(3), {name: '尼古拉二世', surname: '罗曼诺夫', given: '尼古拉', title: '全俄皇帝',
    ...dateOfBirth(26, 1868, 5, 18), earliestYear: 1894, relationNote: '亚历山大三世之长子'})
  for (const n of [opium(1), jiawu(4)]) {
    record(n, {name: '爱德华七世', surname: '萨克森-科堡-哥达', given: '阿尔伯特·爱德华', title: '英国国王',
      ...dateOfBirth(59, 1841, 11, 9), earliestYear: 1901, relationNote: '维多利亚女王与阿尔伯特亲王的长子'})
  }
  record(jiawu(5), {name: '夏尔·迪皮伊', surname: '迪皮伊', given: '夏尔', title: '法国总理',
    ...dateOfBirth(42, 1851, 11, 5), role: 'Chancellor', relationNote: '主持内阁'})
  record(jiawu(5), {name: '费利克斯·福尔', surname: '福尔', given: '费利克斯', title: '共和国总统',
    ...dateOfBirth(53, 1841, 1, 30), earliestYear: 1895, relationNote: '卡西米尔-佩里埃辞职后当选'})
}

// 只清理人物字段中没有姓名的泛称。地名、机构和当代抽象职务保留原有语义。
function classical(roster) {
  for (const [id, ns] of Object.entries(roster)) {
    if (id === 'modern_2025') continue
    for (const n of ns) n.notables = n.notables.filter(p =>
      !/先辈|先贤|先臣|旧部|后裔|残帅|长老$|^[左右]贤王$/.test(p.name))
  }
  const notable = (n, name, values) => amend(n.notables.find(p => p.name === name), name, values)
  const heir = (n, name, values) => amend(n.successors.find(p => p.name === name), name, values)
  const gates = (n, items) => {
    for (const [name, birthYear, earliestYear, title, relationNote] of items) {
      heir(n, name, {birthYear, earliestYear, age: earliestYear - birthYear, title, relationNote})
    }
  }
  const qin = row(roster, 'zhanguo_260bce', 0)
  const zhao = row(roster, 'zhanguo_260bce', 1)
  heir(qin, '嬴柱', {relationNote: '秦昭襄王之子，安国君'})
  heir(qin, '嬴子楚', {earliestYear: -250, relationNote: '秦孝文王之子，曾质于赵'})
  // 到秦时点或正式出任相应职务的最早可证年份。生年无定论者保留原有估龄。
  notable(qin, '蒙恬', {earliestYear: -221, deathYear: -210, title: '秦将', relationNote: '蒙武之子'})
  notable(qin, '李斯', {earliestYear: -247, deathYear: -208, title: '秦国客卿', relationNote: '楚国上蔡人'})
  notable(qin, '王翦', {earliestYear: -236, title: '秦将', relationNote: '频阳人'})
  exclude(qin, '魏冉')
  exclude(zhao, '赵奢')
  notable(zhao, '廉颇', {title: '上卿', relationNote: '率赵军在长平与秦军相持'})
  notable(zhao, '李牧', {title: '赵将', relationNote: '赵国北境将领'})
  record(zhao, {name: '赵括', surname: '赵', given: '括', title: '赵将', role: 'WarCommander',
    age: 30, deathYear: -260, relationNote: '马服君赵奢之子'})
  record(zhao, {name: '虞卿', surname: '虞', given: '卿', title: '赵国上卿', role: 'Diplomat',
    age: 45, relationNote: '在长平战事中参与和战之议'})
  const han = row(roster, 'hanwu_133bce', 0)
  notable(han, '霍去病', {birthYear: -140, earliestYear: -123, deathYear: -117, age: 17,
    title: '骠姚校尉', relationNote: '卫青外甥'})
  record(han, {name: '刘弗陵', surname: '刘', given: '弗陵', title: '汉帝', age: 7, birthYear: -94,
    earliestYear: -87, deathYear: -74, relationNote: '汉武帝少子'})
  const cao = row(roster, 'sanguo_208', 0)
  const sun = row(roster, 'sanguo_208', 1)
  const liu = row(roster, 'sanguo_208', 2)
  amend(cao.founder, '曹操', {title: '丞相', relationNote: '奉汉献帝都许'})
  amend(sun.founder, '孙权', {title: '讨虏将军', relationNote: '领会稽太守，据有江东'})
  amend(liu.founder, '刘备', {title: '左将军', relationNote: '与孙权合兵抗曹'})
  exclude(cao, '郭嘉')
  exclude(sun, '太史慈')
  cao.successors = cao.successors.filter(p => p.name !== '司马懿')
  liu.successors = liu.successors.filter(p => p.name !== '姜维')
  gates(cao, [['曹丕', 187, 220, '魏王', '曹操与卞氏之子']])
  heir(cao, '曹叡', {earliestYear: 226, relationNote: '曹丕之子'})
  gates(sun, [
    ['孙亮', 243, 252, '吴帝', '孙权少子'],
    ['孙休', 235, 258, '吴帝', '孙权之子，孙亮之兄'],
    ['孙皓', 242, 264, '吴帝', '孙和之子，孙权之孙'],
  ])
  gates(liu, [['刘禅', 207, 223, '汉帝', '刘备之子']])
  notable(liu, '诸葛亮', {birthYear: 181, title: '刘备幕僚', relationNote: '出使江东联孙抗曹'})
  for (const [name, year, end, title] of [
    ['庞统', 211, 214, '军师中郎将'], ['法正', 211, 220, '益州使者'],
    ['黄忠', 209, 220, '刘备部将'], ['魏延', 211, 234, '刘备部将'],
  ]) notable(liu, name, {earliestYear: year, deathYear: end, title, relationNote: ''})
  for (const [n, names, title] of [
    [cao, ['张辽', '曹仁', '张郃', '徐晃', '于禁'], '曹军将领'],
    [sun, ['周瑜', '程普'], '江东将领'], [liu, ['关羽', '张飞', '赵云'], '刘备部将'],
  ]) for (const name of names) notable(n, name, {title, relationNote: ''})
  const tang = row(roster, 'tang_755', 0)
  amend(tang.founder, '李隆基', {age: 70, birthYear: 685})
  tang.fixedEraName = '天宝'
  gates(tang, [
    ['李亨', 711, 756, '唐帝', '唐玄宗之子'],
    ['李豫', 726, 762, '唐帝', '唐肃宗之子'],
    ['李适', 742, 779, '唐帝', '唐代宗之子'],
  ])
  notable(tang, '李愬', {birthYear: 773, earliestYear: 817, deathYear: 821, age: 44, relationNote: '李晟之子'})
  notable(tang, '李晟', {title: '唐军将领', relationNote: '陇右军中任职'})
  notable(tang, '张巡', {title: '真源令', relationNote: '任职真源'})
  notable(tang, '郭子仪', {title: '朔方将领', relationNote: '朔方军中任职'})
  exclude(row(roster, 'tang_755', 1), '论恐热')
  const wu = row(roster, 'wudai_936', 2)
  const next = wu.successors.find(p => ['李昪', '徐知诰'].includes(p.name))
  amend(next, '李昪', {name: '徐知诰', surname: '徐', given: '知诰', earliestYear: 937,
    title: '齐帝', relationNote: '受禅后改国号，后复姓李，名昪'})
  const qing = row(roster, 'ming_qing_1644', 0)
  exclude(qing, '多铎')
  exclude(row(roster, 'ming_qing_1644', 2), '李定国')
  notable(row(roster, 'ming_qing_1644', 3), '李定国', {title: '张献忠部将', relationNote: '张献忠养子'})
}

// 同一人在不同年代的剧本保持相同生日和身份。时点变动单独标注。
function modern(roster) {
  const cold = i => row(roster, 'coldwar_1950', i)
  const cuba = i => row(roster, 'cuban_1962', i)
  const prussia = i => row(roster, 'europe_1870', i)
  const cross = (src, dst, name, identity, posts) => {
    const ref = [...src.notables, ...src.successors].find(p => p.name === name)
    if (!ref) throw new Error('Missing linked person ' + name)
    for (const post of posts) record(dst, {...ref, ...identity, ...post})
  }
  const same = (n, name) => n.notables.find(p => p.name === name)
  const promote = (n, values) => {
    const p = same(n, values.name)
    if (p && !n.successors.some(q => q.name === p.name)) {
      n.successors.unshift({...p, ...values, role: 'Successor'})
    }
  }
  for (const [n, name, values] of [
    [cold(0), '哈里·杜鲁门', dateOfBirth(66, 1884, 5, 8)],
    [cold(1), '约瑟夫·斯大林', dateOfBirth(71, 1878, 12, 18)],
    [cold(2), '毛泽东', dateOfBirth(56, 1893, 12, 26)],
    [cold(5), '康拉德·阿登纳', dateOfBirth(74, 1876, 1, 5)],
    [cold(7), '贾瓦哈拉尔·尼赫鲁', dateOfBirth(60, 1889, 11, 14)],
    [cold(11), '罗伯特·孟席斯', dateOfBirth(55, 1894, 12, 20)],
    [cuba(2), '毛泽东', dateOfBirth(68, 1893, 12, 26)],
    [cuba(5), '夏尔·戴高乐', dateOfBirth(71, 1890, 11, 22)],
    [cuba(6), '康拉德·阿登纳', dateOfBirth(86, 1876, 1, 5)],
    [cuba(8), '贾瓦哈拉尔·尼赫鲁', dateOfBirth(72, 1889, 11, 14)],
    [cuba(9), '池田勇人', dateOfBirth(62, 1899, 12, 3)],
    [cuba(12), '若昂·古拉特', dateOfBirth(43, 1919, 3, 1)],
    [cuba(13), '罗伯特·孟席斯', dateOfBirth(67, 1894, 12, 20)],
    [prussia(1), '路德维希二世', dateOfBirth(24, 1845, 8, 25)],
    [prussia(4), '弗朗茨·约瑟夫一世', dateOfBirth(39, 1830, 8, 18)],
    [prussia(5), '亚历山大二世', dateOfBirth(52, 1818, 4, 29)],
    [prussia(6), '维托里奥·埃马努埃莱二世', {birthYear: 1820, age: 50}],
    [prussia(9), '利奥波德二世', dateOfBirth(35, 1835, 4, 9)],
    [prussia(10), '威廉三世', dateOfBirth(53, 1817, 2, 19)],
    [prussia(12), '卡尔十五世', {birthYear: 1826, age: 44}],
    [prussia(13), '克里斯蒂安九世', dateOfBirth(52, 1818, 4, 8)],
    [row(roster, 'beifa_1927', 6), '刘湘', {birthYear: 1888, age: 39}],
    [row(roster, 'china_1937', 8), '刘湘', {birthYear: 1888, age: 49}],
    [row(roster, 'ww2_eve_1936', 1), '约瑟夫·斯大林', dateOfBirth(57, 1878, 12, 18)],
    [row(roster, 'ww2_europe_1939', 1), '约瑟夫·斯大林', dateOfBirth(60, 1878, 12, 18)],
  ]) amend(n.founder, name, values)
  // 李宗仁已有桂系席位。德加斯佩里、纳赛尔、庇隆、乌布利希各归所在国。
  exclude(row(roster, 'china_1931', 0), '李宗仁')
  exclude(cold(5), '阿尔奇德·德·加斯佩里')
  exclude(cold(6), '瓦尔特·乌布利希', '海因茨·霍夫曼')
  exclude(cold(9), '贾迈勒·纳赛尔')
  exclude(cold(10), '胡安·庇隆')
  exclude(cold(20), '阿尤布·汗')
  amend(same(cold(5), '路德维希·艾哈德'), '路德维希·艾哈德', {title: '经济部长', ...dateOfBirth(53, 1897, 2, 4)})
  promote(cold(5), {name: '路德维希·艾哈德', title: '联邦总理', earliestYear: 1963})
  if (!cold(10).successors.some(p => p.name === '热图利奥·瓦加斯')) {
    record(cold(10), {name: '热图利奥·瓦加斯', surname: '瓦加斯', given: '热图利奥', title: '巴西总统',
      ...dateOfBirth(68, 1882, 4, 19), earliestYear: 1951, deathYear: 1954, relationNote: '1950 年大选获胜'})
    cold(10).successors.unshift(cold(10).successors.pop())
  }
  const pakistan = cold(20)
  record(pakistan, {name: '赫瓦贾·纳齐姆丁', surname: '纳齐姆丁', given: '赫瓦贾',
    age: 55, birthYear: 1894, role: 'Chancellor', title: '巴基斯坦总督', relationNote: '1948 年就任总督'})
  promote(pakistan, {name: '赫瓦贾·纳齐姆丁', title: '巴基斯坦总理', earliestYear: 1951})
  cross(cold(0), cuba(0), '林登·约翰逊', {...dateOfBirth(54, 1908, 8, 27), relationNote: '肯尼迪政府副总统'}, [
    {role: 'Chancellor', title: '美国副总统'}, {role: 'Successor', title: '美国总统', earliestYear: 1963},
  ])
  cross(cold(5), cuba(6), '路德维希·艾哈德', dateOfBirth(65, 1897, 2, 4), [
    {role: 'Treasurer', title: '经济部长兼副总理'}, {role: 'Successor', title: '联邦总理', earliestYear: 1963},
  ])
  cross(cold(7), cuba(8), '拉尔·夏斯特里', dateOfBirth(58, 1904, 10, 2), [
    {role: 'Chancellor', title: '印度内政部长'}, {role: 'Successor', title: '印度总理', earliestYear: 1964},
  ])
  cross(cold(11), cuba(13), '哈罗德·霍尔特', dateOfBirth(54, 1908, 8, 5), [
    {role: 'Treasurer', title: '财政部长'}, {role: 'Successor', title: '澳大利亚总理', earliestYear: 1966},
  ])
  record(cuba(9), {name: '佐藤荣作', surname: '佐藤', given: '荣作', title: '内阁总理大臣',
    ...dateOfBirth(63, 1901, 3, 27), earliestYear: 1964, relationNote: '池田勇人辞任后接任'})
  record(cuba(4), {name: '亚历克·道格拉斯-霍姆', surname: '道格拉斯-霍姆', given: '亚历克',
    ...dateOfBirth(59, 1903, 7, 2), title: '外交大臣', role: 'Diplomat', relationNote: '第十四代霍姆伯爵'})
  promote(cuba(4), {name: '亚历克·道格拉斯-霍姆', title: '英国首相', earliestYear: 1963})
  promote(cuba(5), {name: '乔治·蓬皮杜', title: '法国总统', earliestYear: 1969, birthYear: 1911})
  record(cuba(9), {name: '大平正芳', surname: '大平', given: '正芳', title: '外务大臣', role: 'Diplomat',
    birthYear: 1910, age: 52, relationNote: '1962 年 7 月改组内阁时就任'})
  record(cuba(12), {name: '埃尔梅斯·利马', surname: '利马', given: '埃尔梅斯', title: '总理兼外交部长',
    ...dateOfBirth(59, 1902, 12, 22), role: 'Chancellor', relationNote: '议会制时期主持内阁'})
  const swiss = row(roster, 'ww2_eve_1936', 18)
  record(swiss, {name: '朱塞佩·莫塔', surname: '莫塔', given: '朱塞佩', title: '联邦政治部部长',
    ...dateOfBirth(64, 1871, 12, 29), role: 'Diplomat', relationNote: '任联邦委员，主管对外事务'})
  promote(swiss, {name: '朱塞佩·莫塔', title: '瑞士联邦主席', earliestYear: 1937})
  record(prussia(5), {name: '亚历山大·戈尔恰科夫', surname: '戈尔恰科夫', given: '亚历山大',
    ...dateOfBirth(72, 1798, 6, 15), role: 'Diplomat', title: '外交大臣', relationNote: '俄国外交事务主管'})
  record(prussia(10), {name: '彼得·范博塞', surname: '范博塞', given: '彼得', title: '财政大臣',
    ...dateOfBirth(60, 1809, 12, 16), role: 'Treasurer', relationNote: '与福克共同主持内阁'})
  record(prussia(13), {name: '路德维格·霍尔斯坦-霍尔斯坦堡', surname: '霍尔斯坦-霍尔斯坦堡',
    given: '路德维格', birthYear: 1815, age: 55, role: 'Chancellor', title: '丹麦首相',
    relationNote: '1870 年 5 月组阁'})
  const edward = row(roster, 'jiawu_1894', 4).successors.find(p => p.name === '爱德华七世')
  record(prussia(3), edward)
  record(prussia(5), {name: '亚历山大三世', surname: '罗曼诺夫', given: '亚历山大', title: '沙皇',
    ...dateOfBirth(36, 1845, 3, 10), earliestYear: 1881, relationNote: '亚历山大二世之子'})
  record(prussia(10), {name: '威廉明娜', surname: '奥兰治-拿骚', given: '威廉明娜', title: '荷兰女王',
    ...dateOfBirth(10, 1880, 8, 31), gender: 1, earliestYear: 1890, relationNote: '威廉三世之女，由母亲埃玛摄政'})
  record(prussia(9), {name: '阿尔贝一世', surname: '萨克森-科堡', given: '阿尔贝', title: '比利时国王',
    ...dateOfBirth(34, 1875, 4, 8), earliestYear: 1909, relationNote: '利奥波德二世之侄'})
  record(prussia(12), {name: '奥斯卡二世', surname: '贝尔纳多特', given: '奥斯卡', title: '瑞典国王',
    age: 43, birthYear: 1829, earliestYear: 1872, relationNote: '卡尔十五世之弟'})
  record(prussia(13), {name: '弗雷德里克八世', surname: '格吕克斯堡', given: '弗雷德里克', title: '丹麦国王',
    ...dateOfBirth(62, 1843, 6, 3), earliestYear: 1906, relationNote: '克里斯蒂安九世之子'})
  for (const [i, surname] of [[0, '霍亨索伦'], [1, '维特尔斯巴赫'], [2, '波拿巴'], [3, '汉诺威'],
    [4, '哈布斯堡-洛林'], [6, '萨伏伊'], [7, '奥斯曼'], [9, '萨克森-科堡'],
    [10, '奥兰治-拿骚'], [12, '贝尔纳多特'], [13, '格吕克斯堡']]) {
    const n = prussia(i)
    n.founder.surname = surname
    Object.assign(n.families.find(f => f.isRuling), {surname, label: surname + '王朝'})
  }
  for (const [id, i] of [['opium_1840', 4], ['jiawu_1894', 3], ['europe_1870', 5]]) {
    const n = row(roster, id, i)
    n.founder.surname = '罗曼诺夫'
    Object.assign(n.families.find(f => f.isRuling), {surname: '罗曼诺夫', label: '罗曼诺夫王朝'})
  }
}

function checkLedger(roster) {
  let count = 0
  for (const [id, ns] of Object.entries(roster)) {
    const indexes = new Set()
    const names = new Map()
    for (const n of ns) {
      if (indexes.has(n.nationIndex)) throw new Error('Duplicate index ' + id + ' ' + n.nationIndex)
      indexes.add(n.nationIndex)
      count++
      for (const p of [n.founder, ...n.notables, ...n.successors]) {
        if (!p.name?.trim() || /先辈|先臣|先贤|旧部|后裔|遗弟子/.test(p.name)) throw new Error('Unnamed role ' + id + ' ' + p.name)
        if (p.deathYear && p.earliestYear && p.deathYear < p.earliestYear) throw new Error('Posthumous appointment ' + p.name)
        if (id === 'modern_2025') continue
        const key = p.name
        if (names.has(key) && names.get(key) !== n.nationIndex &&
            !(id === 'ww1_1914' && key === '斐迪南一世') &&
            !(id === 'victorian_1836' && key === '威廉一世')) {
          throw new Error('Cross-country appointment ' + id + ' ' + key)
        }
        names.set(key, n.nationIndex)
      }
    }
  }
  if (Object.keys(roster).length !== 38 || count !== 537) throw new Error('Expected all 38 official scenarios / 537 rows')
}

export function reviseRoster(roster, pack, build) {
  if (build >= 623) openingAges(roster, pack)
  if (build >= 626) japan(roster)
  if (build >= 627) europe(roster, pack)
  if (build >= 629) asia(roster)
  if (build >= 630) {
    classical(roster)
    modern(roster)
    checkLedger(roster)
  }
}
