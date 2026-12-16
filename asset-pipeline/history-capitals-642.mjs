// The two-decimal point falls in lake Mälaren on the world coastline.
// Royal Palace, Gamla Stan, GeoNames 6942295. See docs/HISTORY_CAPITALS_642.md.
export function reviseCapitals(pack) {
  const scenario = pack.scenarios.find(x => x.id === 'victorian_1836')
  const seat = scenario?.nations.find(x => x.id === 'sweden_1836')
  if (!seat || seat.capitalName !== '斯德哥尔摩') throw new Error('找不到 1836 年斯德哥尔摩')
  if (seat.capitalLon === 18.07186 && seat.capitalLat === 59.32666) return
  if (seat.capitalLon !== 18.07 || seat.capitalLat !== 59.33) throw new Error('斯德哥尔摩原坐标已改变，请复核史料')
  seat.capitalLon = 18.07186
  seat.capitalLat = 59.32666
}
