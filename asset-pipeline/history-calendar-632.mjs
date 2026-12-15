// Dates without a stated day remain month windows. Japanese era dates are
// explicitly supplied by the theater patch, never guessed from the first number.
export function reviseDates(events) {
  for (const event of events) {
    const exact = /^(?:公元)?(\d{3,4})\s*年\s*(\d+)\s*月\s*(\d+)\s*日\s*$/.exec(event.dateLabel)
    if (exact) {
      const [year,month,day] = exact.slice(1).map(Number)
      const checked = new Date(Date.UTC(year,month-1,day))
      if (checked.getUTCFullYear()!==year || checked.getUTCMonth()+1!==month || checked.getUTCDate()!==day) {
        throw new Error('Invalid calendar date '+event.id)
      }
      Object.assign(event,{triggerYear:year,triggerMonth:month,triggerDay:day})
    }
    if(event.scenarioIds.includes('modern_2025')) {
      for (const ch of event.choices) {
        ch.subtitle=ch.subtitle.replace(/^史实\s*·\s*/, '预设走向 · ').replace(/^架空\s*·\s*/, '另一走向 · ')
      }
    }
    if (['v39_kr_06_unsan_chongchon','v39_kr_07_chosin_reservoir'].includes(event.id)) {
      event.requiresHistoricalChoice=true
      event.requireAtWar=['prc','usa_un']
    }
    if(event.id==='v181_battle_of_britain_radar_1940') {
      event.title='不列颠空战 · 九月十五日的空袭'
      event.headline='英格兰南部与伦敦上空再起激战'
    }
  }
}