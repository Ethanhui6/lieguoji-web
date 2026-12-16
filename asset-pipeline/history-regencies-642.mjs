// The 1812 opening is compiled from Swift. Keep its rulers and the in-game
// offices in step with this roster. See docs/HISTORY_REGENCIES_642.md.
function born(birthYear, birthMonth, birthDay) {
  const age = Math.max(0, 1812 - birthYear - Number(birthMonth > 6 || (birthMonth === 6 && birthDay > 24)))
  if (!birthMonth) return {birthYear, age}
  return {birthYear, birthMonth, birthDay, age}
}

function find(list, ...names) {
  const found = list.filter(p => names.includes(p.name))
  if (found.length !== 1) throw new Error('Expected one 1812 person from ' + names.join(' / '))
  return found[0]
}

function opening(row, monarch, regent, accessionName, relationNote, title) {
  if (![monarch.name, accessionName].includes(row.founder.name)) {
    throw new Error('Unexpected 1812 founder at ' + row.nationIndex + ': ' + row.founder.name)
  }
  const person = row.notables.find(p => p.name === regent.name) ?? row.founder
  if (person.name !== regent.name && person.name !== accessionName) {
    throw new Error('Missing original 1812 regent ' + regent.name)
  }
  // Keep the original statesman's game stats with him when restoring the
  // reigning monarch. The successor uses the same name to link the live ID.
  const acting = {...person, ...regent, role: 'Regent'}
  const heir = {...acting, title, role: 'Successor', relationNote, accessionName}
  row.founder = {...monarch, role: 'Ruler'}
  row.notables = [acting, ...row.notables.filter(p => p.name !== acting.name)]
  row.successors = [heir, ...row.successors.filter(p => p.name !== acting.name)]
}

// Keep the pre-accession title on the live person, and the sovereign title
// on the queue entry. Both entries refer to one person by name.
function heir(row, accessionName, name, title, dates, relationNote, reignTitle) {
  const entry = find(row.successors, accessionName, name)
  Object.assign(entry, {...dates, name, accessionName, relationNote, title: reignTitle})
  const person = {...entry, title, role: 'Heir'}
  delete person.accessionName
  row.notables = [...row.notables.filter(n => n.name !== name), person]
  row.successors = [entry, ...row.successors.filter(n => n !== entry)]
}

function dateOtherCourts(byIndex) {
  for (const [i, name, year, month, day] of [
    [0, '拿破仑·波拿巴', 1769, 8, 15], [1, '亚历山大一世', 1777, 12, 23],
    [3, '弗朗茨一世', 1768, 2, 12], [4, '腓特烈·威廉三世', 1770, 8, 3],
    [7, '马哈茂德二世', 1785, 7, 20], [9, '弗雷德里克六世', 1768, 1, 28],
  ]) {
    const ruler = byIndex(i).founder
    if (ruler.name !== name) throw new Error('Unexpected ruler at 1812 index ' + i)
    Object.assign(ruler, born(year, month, day))
  }
  const france = byIndex(0), russia = byIndex(1), austria = byIndex(3), prussia = byIndex(4)
  heir(france, '拿破仑二世', '拿破仑·弗朗索瓦', '罗马王', born(1811, 3, 20), '长子', '法兰西皇帝')
  Object.assign(find(france.successors, '约瑟夫·波拿巴'), {...born(1768, 1, 7), title: '法兰西皇帝', relationNote: '皇兄，时为西班牙国王约瑟夫一世'})
  Object.assign(find(france.successors, '路易十八'), {...born(1755, 11, 17), earliestYear: 1814})
  heir(russia, '尼古拉一世', '尼古拉·帕夫洛维奇', '俄国大公', born(1796, 7, 6), '皇弟', '全俄皇帝')
  Object.assign(find(russia.successors, '亚历山大二世'), {...born(1818, 4, 29), relationNote: '尼古拉一世之子'})
  heir(austria, '斐迪南一世', '斐迪南', '奥地利皇太子', born(1793, 4, 19), '长子', '奥地利皇帝')
  Object.assign(find(austria.successors, '弗朗茨·约瑟夫一世'), {...born(1830, 8, 18), relationNote: '斐迪南一世之侄'})
  heir(prussia, '腓特烈·威廉四世', '腓特烈·威廉', '普鲁士王储', born(1795, 10, 15), '长子', '普鲁士国王')
  Object.assign(find(prussia.successors, '威廉一世'), {...born(1797, 3, 22), title: '普鲁士国王', relationNote: '腓特烈·威廉四世之弟'})
  const spain = byIndex(5)
  spain.founder.relationNote = '加的斯摄政团代表被拘留的费尔南多七世行使政权'
  Object.assign(find(spain.successors, '伊莎贝拉二世'), {...born(1830, 10, 10), earliestYear: 1833, relationNote: '费尔南多七世之女'})
  if (!spain.successors.some(n => n.name === '费尔南多七世')) {
    spain.successors.unshift({
      name: '费尔南多七世', surname: '波旁', given: '费尔南多', title: '西班牙国王', ...born(1784, 10, 14),
      gender: 0, military: 50, administrative: 55, diplomatic: 57, charisma: 60, traits: ['Stubborn'],
      role: 'Successor', earliestYear: 1814, relationNote: '被拘留后回国复位',
    })
  }
  Object.assign(find(byIndex(7).successors, '阿卜杜勒-迈吉德一世'), {...born(1823, 4, 25), relationNote: '马哈茂德二世之子'})
  heir(byIndex(9), '克里斯蒂安八世', '克里斯蒂安·弗雷德里克', '丹麦王子', born(1786, 9, 18), '堂弟', '丹麦国王')
}

export function reviseRegencies(roster, pack) {
  const rows = roster.napoleon_1812
  const byIndex = index => {
    const row = rows?.find(n => n.nationIndex === index)
    if (!row) throw new Error('Missing 1812 roster at ' + index)
    return row
  }
  dateOtherCourts(byIndex)
  const britain = byIndex(2), portugal = byIndex(6), sweden = byIndex(8)
  opening(britain, {
    name: '乔治三世', surname: '汉诺威', given: '乔治', title: '英国国王', ...born(1738, 6, 4),
    gender: 0, military: 58, administrative: 60, diplomatic: 64, charisma: 74, traits: ['Patient'],
    relationNote: '因病由威尔士亲王乔治摄政',
  }, {
    name: '乔治', title: '英国摄政王', ...born(1762, 8, 12), relationNote: '威尔士亲王，自 1811 年代行王权',
  }, '乔治四世', '长子', '英国国王')
  Object.assign(find(britain.successors, '威廉四世'), {...born(1765, 8, 21), relationNote: '乔治三世之子，乔治四世之弟'})
  Object.assign(find(britain.successors, '维多利亚'), {
    ...born(1819, 5, 24), earliestYear: 1837, relationNote: '乔治三世的孙女，肯特公爵之女',
  })
  // Collingwood died at sea in March 1810. Keep Pellew on Mediterranean command.
  britain.notables = britain.notables.filter(p => p.name !== '卡斯伯特·科林伍德')
  Object.assign(find(britain.notables, '罗伯特·利物浦', '罗伯特·詹金逊'), {
    name: '罗伯特·詹金逊', title: '首相·利物浦伯爵', ...born(1770, 6, 7), relationNote: '1812 年 6 月受命组阁',
  })
  Object.assign(find(britain.notables, '阿瑟·威灵顿', '阿瑟·韦尔斯利'), {
    name: '阿瑟·韦尔斯利', title: '威灵顿伯爵', ...born(1769, 5, 1), relationNote: '率领半岛战场的英葡联军',
  })
  const wellesley = britain.families.find(f => f.surname === '韦尔斯利')
  if (wellesley) wellesley.label = '韦尔斯利家族'
  Object.assign(find(britain.notables, '爱德华·佩柳'), {
    title: '地中海舰队司令', ...born(1757), relationNote: '1811 年起指挥地中海舰队',
  })
  Object.assign(find(britain.notables, '罗伯特·卡斯尔雷', '罗伯特·斯图尔特'), {
    name: '罗伯特·斯图尔特', title: '外交大臣·卡斯尔雷子爵', ...born(1769, 6, 18),
  })
  Object.assign(find(britain.notables, '尼古拉斯·范西塔特'), born(1766, 4, 29))
  opening(portugal, {
    name: '玛丽亚一世', surname: '布拉干萨', given: '玛丽亚', title: '葡萄牙女王', ...born(1734, 12, 17),
    gender: 1, military: 52, administrative: 60, diplomatic: 65, charisma: 72, traits: ['Patient'],
    relationNote: '宫廷迁至里约热内卢，由若昂摄政',
  }, {
    name: '若昂', title: '摄政王', ...born(1767, 5, 13), relationNote: '玛丽亚一世之子，1799 年正式摄政',
  }, '若昂六世', '玛丽亚一世之子', '葡萄牙国王')
  Object.assign(find(portugal.successors, '佩德罗四世'), {...born(1798, 10, 12), relationNote: '若昂六世之子'})
  Object.assign(find(portugal.notables, '威廉·贝雷斯福德'), born(1768))
  Object.assign(find(portugal.notables, '帕尔梅拉公爵', '佩德罗·德·索萨·霍尔斯坦'), {
    name: '佩德罗·德·索萨·霍尔斯坦', title: '葡萄牙外交官', ...born(1781), relationNote: '葡萄牙驻外使节',
  })
  opening(sweden, {
    name: '卡尔十三世', surname: '荷尔斯泰因-戈托普', given: '卡尔', title: '瑞典国王', ...born(1748, 9, 26),
    gender: 0, military: 72, administrative: 64, diplomatic: 72, charisma: 70, traits: ['NavalMastery'],
    relationNote: '1809 年登基，收养经议会选立的王储贝尔纳多特',
  }, {
    name: '卡尔·约翰', given: '卡尔·约翰', title: '瑞典王储', ...born(1763, 1, 26),
    relationNote: '让-巴蒂斯特·贝尔纳多特，1810 年获选并主持政务',
  }, '卡尔十四世·贝尔纳多特', '养子', '瑞典国王')
  Object.assign(find(sweden.successors, '奥斯卡一世'), {
    ...born(1799, 7, 4), title: '瑞典国王', relationNote: '卡尔·约翰之子',
  })
  const dynasty = sweden.families.find(f => f.isRuling)
  if (!dynasty) throw new Error('Missing 1812 Swedish dynasty')
  Object.assign(dynasty, {surname: sweden.founder.surname, label: '荷尔斯泰因-戈托普王室'})
  if (!sweden.families.some(f => f.surname === '贝尔纳多特')) {
    sweden.families.push({surname: '贝尔纳多特', label: '贝尔纳多特家族', influence: 78, relationToRuler: 80, isRuling: false})
  }
  // The JSON expansion currently does not contain this built-in scenario.
  // A future migration must keep the same state identifiers and opening date.
  const copy = pack?.scenarios?.find(s => s.id === 'napoleon_1812')
  if (copy) {
    for (const [row, id, office, officeTitle] of [
      [britain, 'britain', '罗伯特·詹金逊', '首相·利物浦伯爵'],
      [portugal, 'portugal', '若昂', '摄政王'],
      [sweden, 'sweden', '卡尔·约翰', '主持政务的王储'],
    ]) {
      const n = copy.nations[row.nationIndex]
      if (n?.id !== id) throw new Error('Mismatched 1812 country index for ' + id)
      Object.assign(n, {rulerName: row.founder.name, rulerTitle: row.founder.title, headOfGovernment: office, headOfGovernmentTitle: officeTitle})
      if (id === 'britain') Object.assign(n, {polity: 'Kingdom', style: 'constitutional'})
    }
  }
}
