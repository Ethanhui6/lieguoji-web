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
export function reviseRoster(roster, pack, build) {
  if (build >= 623) openingAges(roster, pack)
  if (build >= 626) japan(roster)
  if (build >= 627) europe(roster, pack)
  if (build >= 629) asia(roster)
}
