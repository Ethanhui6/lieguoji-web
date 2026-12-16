// The actor order is shared by the compiled roster and the built-in scenario.
// The shogunate is one playable faction even when the shogun's seat is vacant.
export function reviseSengoku(scenarios, events) {
  const houses = scenarios.sengoku_1560
  if (houses.length !== 24) throw new Error('Expected the 24-house Sengoku roster')
  const hojo = houses[4]
  if (hojo.founder.name === '北条氏康') {
    const son = hojo.successors.find(p => p.name === '北条氏政')
    if (!son) throw new Error('Missing Ujimasa')
    const father = {...hojo.founder, role:'Chancellor', title:'北条家前当主', birthYear:1515,
      deathYear:1571, relationNote:'氏政之父，交出家督后仍在小田原辅政'}
    hojo.founder = {...son, title:'北条家当主', role:'Ruler', birthYear:1538,
      relationNote:'永禄二年十二月受父亲氏康传位，父子分掌家政'}
    hojo.successors = hojo.successors.filter(p => p.name !== son.name)
    hojo.notables.unshift(father)
  }
  if (hojo.founder.name !== '北条氏政' || hojo.successors[0].name !== '北条氏直') throw new Error('Hojo queue')
  const seat = houses[15]
  if (seat.founder.name !== '足利义辉' || !seat.successors.some(p => p.name === '足利义昭')) throw new Error('Ashikaga queue')
  if (!seat.successors.some(p => p.name === '足利义荣')) {
    seat.successors.unshift({name:'足利义荣', surname:'足利', given:'义荣', title:'将军候选人',
      age:29, ageEvidence:'estimated', earliestYear:1565, deathYear:1568, gender:0,
      military:50, administrative:55, diplomatic:62, charisma:56, traits:['Diplomatic'],
      role:'Successor', relationNote:'义辉的堂亲，三好一方推举的将军候选人，生年有异说'})
  }
  const trip = events.find(e => e.id === 'kyoto_joraku_1568')
  if (!trip || trip.targetSpecId !== 'ashikaga') throw new Error('Missing Kyoto audience')
  const make = (id, triggerYear, triggerMonth, fields) => ({
    id, scenarioIds:['sengoku_1560'], triggerYear, triggerMonth, minDay:1, maxYear:triggerYear,
    actorSpecId:'ashikaga', targetSpecId:'miyoshi', illustration:'scroll_sekigahara_1600',
    conditions:[{type:'nationAlive',specId:'miyoshi'}],
    obsoleteIf:[{type:'nationDead',specId:'ashikaga'}],
    ...fields,
    effectSummary:fields.choices[0].subtitle
  })
  const choice = (title, subtitle, effectCode, historical=true) =>
    ({title,subtitle,effectCode,isHistorical:historical,aiWeight:historical ? 0.75 : 0.25})
  const incident = make('v650_jp_eiroku', 1565, 5, {
    triggerDay:19, dateLabel:'永禄八年（1565 年，旧历）五月十九日',
    title:'永禄之变', headline:'三好一方包围京都的将军御所',
    body:'足利义辉在御所遇袭身亡。其弟觉庆后来改名义昭，辗转寻求诸侯支持。三好一方另推足利义荣。此后将军之位一度空缺，义荣在本局先代表拥立他的一方。',
    choices:[choice('按史实拥立义荣','义辉身故，义荣以候选人身份出面，幕府威望受挫。','morale:ashikaga:-12'),
             choice('护送义辉撤离','保留义辉，动用财力加强守备，后续拥立另行推演。','gold_months:ashikaga:-1|fortify:ashikaga:2',false)]
  })
  const appointment = make('v650_jp_yoshihide', 1568, 2, {
    dateLabel:'永禄十一年（1568 年，旧历）二月', title:'富田受宣下',
    headline:'足利义荣获任第十四代将军',
    body:'义荣渡海进入畿内后，移居摄津富田的普门寺。他在富田受任征夷大将军，未能入京。义昭仍在寻求各方支持。',
    requiresEvent:incident.id, requiresHistoricalChoice:true,
    choices:[choice('接受将军宣下','义荣正式任将军，幕府一方士气回升。','morale:ashikaga:8'),
             choice('暂辞任命','保留候选身份，整顿领内秩序。','stability:ashikaga:4',false)]
  })
  const handover = make('v650_jp_hojo', 1580, 8, {
    targetSpecId:null, conditions:[], actorSpecId:'hojo', obsoleteIf:[],
    dateLabel:'天正八年（1580 年，旧历）八月', title:'小田原传家督',
    headline:'氏政把北条家督交给氏直',
    body:'北条氏政交出家督，氏直成为第五代当主。氏政退居后继续参与决策，父子并掌家政。',
    choices:[choice('交由氏直接掌','氏直接任当主，氏政仍在世。','stability:hojo:6'),
             choice('暂缓传位','氏政留任，支出一笔军费加强守备。','gold_months:hojo:-1|fortify:hojo:2',false)]
  })
  return [incident,appointment,handover].filter(e => {
    const existing = events.find(x => x.id === e.id)
    if (!existing) return true
    Object.assign(existing, e)
    return false
  })
}
