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

export function reviseRoster(roster, pack, build) {
  if (build >= 623) openingAges(roster, pack)
}
