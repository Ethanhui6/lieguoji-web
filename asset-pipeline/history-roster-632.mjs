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

export function reviseRoster(roster, pack, build) {
  if (build >= 623) openingAges(roster, pack)
  if (build >= 626) japan(roster)
}
