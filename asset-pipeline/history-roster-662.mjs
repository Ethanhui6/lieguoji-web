import assert from 'node:assert/strict'

// cuban_1962 starts on 1962-10-16. See docs/HISTORY_ROSTER_662.md for the
// evidence behind the dates. A year alone must remain a year in the UI.
function birth(birthYear, birthMonth, birthDay) {
  if (!birthMonth) return { birthYear, age: 1962 - birthYear, ageEvidence: 'year' }
  const age = 1962 - birthYear - Number(birthMonth * 100 + birthDay > 1016)
  return { birthYear, birthMonth, birthDay, age, ageEvidence: 'recorded' }
}

// Use the same neutral simulation defaults as the other cabinet profiles.
// No fictional family, traits or parent-child link for a political successor.
function person(given, surname, title, role, birthday, relationNote) {
  return {
    name: given + '·' + surname, given, surname, title, role, ...birthday, relationNote,
    gender: 0, military: 56, administrative: 80, diplomatic: 82, charisma: 76, traits: [],
  }
}

export function reviseRoster662(scenarios) {
  const rows = scenarios.cuban_1962
  function nation(index, name, title) {
    const matches = rows.filter(r => r.nationIndex === index)
    assert.equal(matches.length, 1, 'Unexpected nation index ' + index)
    const row = matches[0]
    assert.equal(row.founder.name, name, 'Unexpected founder for cuban_1962/' + index)
    assert.equal(row.founder.title, title, 'Unexpected office for cuban_1962/' + index)
    return row
  }
  const poland = nation(7, '瓦迪斯瓦夫·哥穆尔卡', '第一书记')
  const turkey = nation(11, '伊斯梅特·伊纳尼', '总理')
  function install(row, ruler, notables, successor) {
    // Refuse to discard a later editor's people or overwrite an unrelated queue.
    for (const [current, expected] of [[row.notables, notables], [row.successors, [successor]]]) {
      if (current.length) assert.deepEqual(current, expected, 'Unexpected existing people for ' + row.founder.name)
    }
    Object.assign(row.founder, ruler)
    row.notables = notables
    row.successors = [successor]
  }
  install(poland, {
    ...birth(1905, 2, 6),
    relationNote: '波兰统一工人党中央第一书记，政府由西伦凯维兹主持。',
  }, [
    person('约瑟夫', '西伦凯维兹', '部长会议主席', 'Chancellor', birth(1911, 4, 23),
      '1954 年再度出任波兰总理，主持部长会议。'),
    person('亚当', '拉帕茨基', '外交部长', 'Diplomat', birth(1909, 12, 24),
      '1956 年起担任波兰外交部长。'),
  ], {
    ...person('爱德华', '盖莱克', '第一书记', 'Successor', birth(1913, 1, 6),
      '开局时任卡托维兹省委第一书记。1970 年 12 月 20 日接任波兰统一工人党中央第一书记。'),
    earliestYear: 1970, earliestMonth: 12, earliestDay: 20, deathYear: 2001,
  })
  install(turkey, {
    ...birth(1884, 9, 24),
    relationNote: '主持土耳其联合政府，时任总统为杰马勒·古尔塞勒。',
  }, [
    person('费里特', '梅伦', '财政部长', 'Treasurer', birth(1906),
      '1962 年 6 月 25 日起担任土耳其财政部长。'),
    person('费里敦·杰马尔', '埃尔金', '外交部长', 'Diplomat', birth(1899),
      '1962 年 4 月 1 日起担任土耳其外交部长。'),
  ], {
    ...person('苏阿特·海里', '于尔居普吕', '总理', 'Successor', birth(1903),
      '伊纳尼辞职后，于 1965 年 2 月 20 日组建联合政府。'),
    earliestYear: 1965, earliestMonth: 2, earliestDay: 20, deathYear: 1981,
  })
}
