// Applies to the 6 June 1944 and 2025 scenarios. See docs/HISTORY_BOUNDARIES_642.md.
export function reviseBoundaries(pack) {
  const scenario = pack.scenarios.find(s => s.id === 'europe_1944')
  if (scenario?.year !== 1944 || scenario.startMonth !== 6 || scenario.startDay !== 6) {
    throw new Error('Expected the Normandy landing scenario')
  }
  const partisans = scenario.nations.find(n => n.id === 'yugoslav_part')
  if (!partisans || !['波斯尼亚据点', '维斯岛据点'].includes(partisans.capitalName)) {
    throw new Error('Missing 1944 Yugoslav base')
  }
  const modern = pack.scenarios.find(s => s.id === 'modern_2025' && s.year === 2025)
  const south = modern?.nations.find(n => n.id === 'south_korea')
  if (!south || modern.nations.some(n => n.id === 'north_korea')) {
    throw new Error('Review the 2025 Korean Peninsula roster before applying the exclusion')
  }
  south.anchors = south.anchors.filter(a => !(a.provinceName === '半岛北疆' && a.lon === 125.75 && a.lat === 39.02))
  // An established island base, not a claim about Tito's location that morning.
  Object.assign(partisans, {capitalName: '维斯岛据点', capitalLon: 16.18698, capitalLat: 43.05315})
  const german = scenario.nations.find(n => n.id === 'germany')
  if (!german) throw new Error('Missing 1944 occupation faction')
  for (const [provinceName, lon, lat] of [
    ['萨拉热窝', 18.41, 43.86], ['贝尔格莱德', 20.45, 44.79], ['波德戈里察', 19.26, 42.44]
  ]) {
    if (!german.anchors.some(a => a.provinceName === provinceName)) {
      german.anchors.push({provinceName, lon, lat, weight: 1.0})
    }
  }
  partisans.anchors = partisans.anchors.filter(a =>
    !(a.lon === 19.26 && a.lat === 42.44 || a.lon === 20.45 && a.lat === 44.79))
}
