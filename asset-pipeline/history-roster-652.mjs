// 城濮开局与后续人才。年代、异文及不录个人名的理由见 docs/HISTORY_CHENGPU_ROSTER_652.md。
// 年龄只参与推演。earliestYear 是可入场的年份，不由年龄反推生年。
const scene = 'chunqiu_632bce'
const rulers = [
  ['姬重耳', '晋文公', 65, '重耳返国后即位，晋军救宋'],
  ['熊恽', '楚成王', 56, '楚王在后方，子玉领兵'],
  ['姜潘', '齐昭公', 35, '昭公元年，国归父、崔夭会师'],
  ['嬴任好', '秦穆公', 50, '秦伯在位，小子憖会师'],
  ['子王臣', '宋成公', 36, '宋襄公之子，遣使求援'],
  ['姬捷', '郑文公', 62, '《春秋》作捷，《史记·郑世家》作踕'],
  ['姬申', '鲁僖公', 48, '鲁僖公二十八年'],
  ['燕襄公', '燕襄公', 47, '燕襄公二十六年，个人名待考', '姬庄'],
  ['吴君（名待考）', '吴君', 40, '句卑、去齐的交接年份待考', '姬去齐'],
  ['越君（名待考）', '越君', 40, '此年越君个人名待考', '姒无壬'],
]

function person(surname, given, title, age, role, relationNote, stats, extra = {}) {
  const [military, administrative, diplomatic, charisma] = stats
  return {name: surname + given, surname, given, title, age, gender: 0, military, administrative,
    diplomatic, charisma, traits: [], role, relationNote, ...extra}
}

// 继任候选先保留公子身份，换位时才用新君的称谓。年内的具体交接由剧情和当局形势决定。
function heir(surname, given, title, accessionTitle, earliestYear, deathYear, age, relationNote, stats, extra = {}) {
  return person(surname, given, title, age, 'Successor', relationNote, stats,
    {accessionTitle, earliestYear, deathYear, ...extra})
}

export function reviseRoster652(roster, pack) {
  const rows = roster[scene]
  const byIndex = new Map(rows?.map(row => [row.nationIndex, row]))
  if (rows?.length !== rulers.length || byIndex.size !== rulers.length) throw new Error('Expected ten Chengpu polities')
  for (const [i, [name, title, age, relationNote, old]] of rulers.entries()) {
    const row = byIndex.get(i)
    if (!row?.founder?.name || ![name, old].includes(row.founder.name)) {
      throw new Error('Unexpected Chengpu founder at index ' + i)
    }
    Object.assign(row.founder, {name, title, age, relationNote})
    // 姓氏供原有家族系统识别。没有姓名证据时以国君称谓为显示名。
    if (old) row.founder.given = title
  }
  const [jin, chu, qi, qin, song, zheng, lu, yan] = rulers.map((_, i) => byIndex.get(i))
  function retain(row, name, fields) {
    const original = row.notables.find(p => p.name === name)
    if (!original) throw new Error('Missing Chengpu official ' + name)
    return {...original, ...fields}
  }
  // 郤縠二月卒。沿用先轸的常见写法，原轸是同一人。
  jin.notables = [
    retain(jin, '先轸', {title: '中军将', relationNote: '又称原轸，继郤縠将中军'}),
    person('郤', '溱', '中军佐', 43, 'WarCommander', '与先轸同领中军', [86, 76, 73, 79]),
    person('狐', '毛', '上军将', 60, 'WarCommander', '狐偃让将于狐毛', [89, 77, 74, 80]),
    retain(jin, '狐偃', {title: '上军佐', role: 'WarCommander', relationNote: '又称子犯，晋文公舅氏'}),
    person('栾', '枝', '下军将', 46, 'WarCommander', '又称栾贞子', [88, 77, 70, 79]),
    person('胥', '臣', '下军佐', 49, 'WarCommander', '先轸改领中军后佐下军', [87, 79, 74, 80]),
    person('荀', '林父', '晋御戎', 27, 'WarCommander', '被庐之蒐为御戎，后来领晋中军', [84, 83, 77, 81]),
    retain(jin, '赵衰', {title: '晋大夫', role: 'Chancellor', relationNote: '随重耳出亡，荐举将帅'}),
    person('赵', '盾', '晋卿', 35, 'Chancellor', '赵衰之子，亦称赵宣子', [82, 91, 86, 82], {earliestYear: -621}),
    person('先', '縠', '中军佐', 36, 'WarCommander', '邲之战主张渡河，与城濮前已卒的郤縠并非同人', [79, 66, 62, 71], {earliestYear: -597, deathYear: -596}),
    person('栾', '书', '晋卿', 35, 'WarCommander', '邲之战佐下军，又称栾武子', [89, 85, 86, 84], {earliestYear: -597}),
    person('士', '燮', '晋卿', 45, 'Diplomat', '又称范文子，代表晋国与盟', [80, 87, 90, 83], {earliestYear: -579}),
  ]
  jin.successors = [
    heir('姬', '欢', '晋公子', '晋襄公', -628, -621, 24, '晋文公之子，名亦作驩', [88, 81, 83, 85]),
    heir('姬', '夷皋', '晋太子', '晋灵公', -621, -607, 5, '晋襄公之子，幼年即位', [54, 49, 50, 53]),
    heir('姬', '黑臀', '晋公子', '晋成公', -607, -600, 38, '晋文公之子，晋襄公之弟', [76, 78, 77, 75]),
    heir('姬', '据', '晋公子', '晋景公', -600, -581, 23, '晋成公之子', [82, 81, 80, 77]),
    heir('姬', '寿曼', '晋公子', '晋厉公', -581, -573, 22, '晋景公之子', [83, 69, 68, 66]),
  ]
  chu.notables = [
    retain(chu, '成得臣', {title: '令尹·子玉', relationNote: '领楚中军'}),
    person('斗', '宜申', '左军将·子西', 44, 'WarCommander', '子玉令其将左军', [85, 79, 77, 80]),
    retain(chu, '斗勃', {title: '右军将·子上', relationNote: '子玉令其将右军'}),
    person('潘', '尪', '楚大夫', 36, 'Diplomat', '受楚庄王之命入郑订盟', [73, 77, 84, 75], {earliestYear: -597}),
    person('熊', '婴齐', '楚令尹', 46, 'Chancellor', '楚公子婴齐，字子重，与华元有交', [82, 84, 84, 80], {name: '子重', earliestYear: -580}),
    person('熊', '罢', '楚公子', 38, 'Diplomat', '与许偃代表楚国与盟', [74, 77, 86, 77], {name: '公子罢', earliestYear: -579}),
    person('许', '偃', '楚大夫', 39, 'Diplomat', '与公子罢代表楚国与盟', [73, 78, 85, 76], {earliestYear: -579}),
  ]
  chu.successors = [
    heir('熊', '商臣', '楚太子', '楚穆王', -626, -613, 26, '楚成王之子', [78, 77, 73, 69]),
    heir('熊', '侣', '楚公子', '楚庄王', -613, -591, 18, '楚穆王之子', [92, 88, 92, 93]),
    heir('熊', '审', '楚公子', '楚共王', -591, -560, 10, '楚庄王之子', [74, 75, 78, 77]),
  ]
  qi.notables = [
    retain(qi, '国归父', {title: '齐卿', role: 'WarCommander', relationNote: '与崔夭会师城濮'}),
    person('崔', '夭', '齐大夫', 39, 'WarCommander', '与国归父会师城濮', [80, 74, 76, 74]),
  ]
  qi.successors = [
    heir('姜', '舍', '齐太子', '齐君舍', -613, -613, 16, '齐昭公之子，在位短暂', [62, 66, 64, 65]),
    heir('姜', '商人', '齐公子', '齐懿公', -613, -609, 42, '齐昭公之弟', [74, 64, 67, 64]),
    heir('姜', '元', '齐公子', '齐惠公', -609, -599, 43, '齐桓公之子', [75, 78, 77, 76]),
  ]
  qin.notables = [
    person('嬴', '憖', '秦公子', 29, 'WarCommander', '秦穆公之子，会师城濮', [82, 76, 80, 76], {name: '小子憖'}),
    retain(qin, '百里奚', {relationNote: '又作百里傒，五羖大夫'}),
    retain(qin, '蹇叔', {title: '秦大夫', relationNote: '百里奚荐于秦穆公'}),
    retain(qin, '孟明视', {title: '秦将', relationNote: '百里奚之子，与西乞术、白乙丙将兵', earliestYear: -628}),
    person('西乞', '术', '秦将', 37, 'WarCommander', '与孟明视、白乙丙将兵', [79, 69, 69, 71], {earliestYear: -628}),
    person('白乙', '丙', '秦将', 34, 'WarCommander', '与孟明视、西乞术将兵', [78, 69, 72, 72], {earliestYear: -628}),
    person('由', '余', '秦客卿', 41, 'Diplomat', '原为戎使，后归秦', [78, 86, 90, 81], {earliestYear: -625}),
  ]
  qin.successors = [
    heir('嬴', '罃', '秦太子', '秦康公', -621, -609, 28, '秦穆公之子', [79, 75, 72, 74]),
  ]
  song.notables = [
    person('公孙', '固', '宋大夫', 48, 'Diplomat', '楚围宋，奉命如晋告急', [78, 80, 88, 81]),
    person('', '般', '宋门尹', 40, 'Diplomat', '奉命至晋军告急，门尹为官称', [65, 76, 83, 74], {name: '门尹般'}),
    person('华', '元', '宋右师', 30, 'Diplomat', '宋卿，后往来晋楚之间', [79, 85, 92, 86], {earliestYear: -611}),
  ]
  song.successors = [
    heir('子', '杵臼', '宋公子', '宋昭公', -620, -611, 20, '宋成公之子', [62, 57, 59, 56]),
    heir('子', '鲍', '宋公子', '宋文公', -611, -589, 26, '宋昭公之弟', [77, 80, 82, 86]),
    heir('子', '瑕', '宋公子', '宋共公', -589, -576, 26, '宋文公之子，《春秋》作固', [70, 77, 81, 77]),
  ]
  zheng.notables = [
    person('姬', '詹', '郑大夫', 54, 'Chancellor', '郑文公之弟，曾劝礼遇重耳', [70, 84, 87, 80], {name: '叔詹'}),
    person('子人', '九', '郑大夫', 37, 'Diplomat', '受郑伯之命出使晋国', [69, 77, 84, 75]),
    person('佚之', '狐', '郑大夫', 49, 'Diplomat', '荐烛之武见秦伯', [67, 80, 85, 76], {earliestYear: -630}),
    person('烛之', '武', '郑使', 61, 'Diplomat', '晋秦围郑时受命见秦伯', [62, 77, 96, 88], {earliestYear: -630}),
    person('弦', '高', '郑商人', 40, 'Diplomat', '赴周途中遇秦师，急告郑国', [67, 80, 88, 81], {earliestYear: -627}),
  ]
  zheng.successors = [
    heir('姬', '兰', '郑太子', '郑穆公', -628, -606, 28, '郑文公之子，曾出奔晋国', [77, 83, 82, 77]),
    heir('姬', '夷', '郑公子', '郑灵公', -606, -605, 22, '郑穆公之子', [66, 63, 65, 61]),
    heir('姬', '坚', '郑公子', '郑襄公', -605, -587, 21, '郑灵公之弟', [72, 77, 84, 74]),
  ]
  lu.notables = [
    person('臧', '文仲', '鲁卿', 54, 'Chancellor', '臧孙辰，鲁国大夫', [72, 88, 85, 80]),
    person('姬', '遂', '鲁卿', 40, 'Diplomat', '又称东门襄仲，曾如楚乞师', [74, 82, 84, 72], {name: '公子遂'}),
  ]
  lu.successors = [
    heir('姬', '兴', '鲁公子', '鲁文公', -627, -609, 23, '鲁僖公之子', [67, 79, 78, 75]),
  ]
  yan.successors = [
    heir('姬', '燕桓公', '燕公子', '燕桓公', -618, -602, 27, '继燕襄公而立，个人名待考', [72, 75, 74, 72], {name: '燕桓公'}),
  ]
  // 推演年龄不代表已考定的岁数。后续补有据生年时仍可由引擎按年换算。
  for (const row of rows) {
    for (const spec of [row.founder, ...row.notables, ...row.successors]) {
      if (spec.birthYear == null) spec.ageEvidence = 'unknown'
    }
  }
  // 当前官方开局由 V23 Swift 生成。若外部情景包也收录，按稳定标识核对后同步。
  const external = pack?.scenarios?.find(s => s.id === scene)
  if (external) {
    const ids = ['jin', 'chu', 'qi', 'qin', 'song', 'zheng', 'lu', 'yan', 'wu', 'yue']
    ids.forEach((key, index) => {
      const nation = external.nations.find(n => n.id === key + '_632')
      if (!nation) throw new Error('Missing Chengpu nation ' + key)
      const {name, title} = byIndex.get(index).founder
      Object.assign(nation, {rulerName: name, rulerTitle: title})
    })
  }
}
