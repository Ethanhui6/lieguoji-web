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

export function reviseRoster(roster, pack, build) {
  if (build >= 623) openingAges(roster, pack)
  if (build >= 626) japan(roster)
  if (build >= 627) europe(roster, pack)
}
