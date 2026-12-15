// 42.3.2 (631). Hand-reviewed dependencies only. A previous battle may
// legitimately have two different approaches. It does not automatically
// require its historical option for the next event to make sense.
export function reviseBranches(events) {
  const byId = new Map(events.map(event => [event.id, event]))
  const event = id => {
    const e = byId.get(id)
    if (!e) throw new Error(`缺少待核对的分支事件 ${id}`)
    return e
  }
  function historical(id, predecessor) {
    const e = event(id)
    if (e.requiresEvent !== predecessor) throw new Error(`请重新核对 ${id} 当前的前件 ${e.requiresEvent}`)
    e.requiresHistoricalChoice = true
  }
  function fighting(id, a, b) {
    const e = event(id)
    if (e.requireAtWar && (!e.requireAtWar.includes(a) || !e.requireAtWar.includes(b))) {
      throw new Error(`请保留并复查 ${id} 原有的交战条件`)
    }
    e.requireAtWar = [a, b]
  }

  // A pact that was never signed cannot subsequently be broken. An
  // alternative that keeps Berlin open does not lead to the Wall's fall.
  historical('bohemia_1939', 'munich_1938')
  historical('berlin_wall_fall_1989', 'berlin_wall_1961')

  // Three predecessors in these four pairs come from the embedded V22
  // catalog. Their exact IDs and choice metadata are checked in Swift.
  historical('v3879_punic_pergamon_fleet_211', 'punic_macedon_pact_215bce')
  fighting('v3879_punic_pergamon_fleet_211', 'macedon', 'rome')
  historical('v3879_crusade_cyprus_base_1191', 'v3879_crusade_richard_coronation_1189')
  fighting('v3879_crusade_cyprus_base_1191', 'england_crusade', 'ayyubid')
  historical('v3879_crusade_arsuf_battle_1191', 'crusade_siege_of_acre_1191')
  fighting('v3879_crusade_arsuf_battle_1191', 'england_crusade', 'ayyubid')
  Object.assign(event('v3879_crusade_arsuf_battle_1191'), {
    triggerDay: 7, dateLabel: '1191年9月7日', maxYear: 1191,
    body: '史实上，阿卡守军在七月投降。理查一世率军沿海岸向雅法行进，九月七日在阿苏夫附近与萨拉丁的军队交战。'
  })
  historical('v3879_fp1870_siege_of_paris', 'fp1870_battle_of_sedan')
  fighting('v3879_fp1870_siege_of_paris', 'prussia_1870', 'france_1870')

  // A choice of staying in Bashu, abiding by the Hong Canal agreement or
  // avoiding a battle cannot directly produce the rejected campaign.
  historical('v39_ch_02_chencang', 'v39_ch_01_dengtan')
  fighting('v39_ch_02_chencang', 'han_liu', 'yong_qin')
  fighting('v39_ch_05_pengcheng', 'xichu', 'han_liu')
  historical('v39_ch_15_gaixia_ambush', 'v39_ch_14_honggou_treaty')
  fighting('v39_ch_15_gaixia_ambush', 'han_liu', 'xichu')
  historical('v39_st_08_liuheita_revolt', 'v39_st_05_hulao_battle')
  historical('v39_st_18_wagang_heroes', 'v39_st_02_mangshan_wagang')
  // The choice of trading policy at the founding of the Ming does not
  // determine whether a northern expedition is actually taking place.
  fighting('v39_ym_09_dadu_fall', 'zhu_ming', 'yuan')
  historical('v39_wl_20_northeast_flag_change', 'v39_wl_19_huanggutun_1928')
  historical('v3885_bf_disbandment_conference', 'bf1927_northeast_flag_replacement')

  // Sweden stays on the coast, France supplies subsidies only, or Spain
  // extends the truce. Check the parties actually named in each encounter.
  historical('v39_ty_07_breitenfeld', 'v39_ty_06_gustavus_lands')
  fighting('v39_ty_07_breitenfeld', 'sweden', 'bavaria')
  fighting('v39_ty_08_lutzen_battle', 'sweden', 'habsburg')
  historical('v39_ty_10_rocroi_conde', 'v39_ty_09_nordlingen_france')
  fighting('v39_ty_10_rocroi_conde', 'france', 'spain')
  historical('v39_ty_12_dutch_silver_fleet', 'v39_ty_02_dutch_truce_end')
  fighting('v39_ty_12_dutch_silver_fleet', 'netherlands', 'spain')
  historical('v39_sy_10_portugal_pombal', 'v39_sy_08_bourbon_pact')
  fighting('v39_sy_10_portugal_pombal', 'spain_1756', 'britain')
  historical('v39_e44_05_cobra_falaise', 'v39_e44_01_dday_overlord')
  fighting('v39_e44_05_cobra_falaise', 'usa', 'germany')
  historical('v39_e44_11_budapest_hungary', 'v39_e44_07_romania_bulgaria_flip')

  // The US air/sea-only choice does not put US ground forces at Pusan.
  // Both alternatives at Pusan still leave a ground campaign at issue.
  historical('v39_kr_03_pusan_perimeter', 'v39_kr_02_un_intervention_7thfleet')
  fighting('v39_kr_03_pusan_perimeter', 'usa_un', 'dprk')
  fighting('v39_kr_04_inchon_landing', 'usa_un', 'dprk')
  // 06 and 07 already use this check in 624/625. 08 describes coordination
  // with the volunteers. It must not cause a Soviet-American declaration.
  historical('v39_kr_08_mig_alley_ussr', 'v39_kr_05_pva_cross_yalu')
  fighting('v39_kr_08_mig_alley_ussr', 'prc', 'usa_un')
  const air = event('v39_kr_08_mig_alley_ussr')
  Object.assign(air, {
    title: '鸭绿江上空与苏联援助', headline: '志愿军入朝后，中苏讨论空中支援问题',
    body: '志愿军入朝后，中方与苏方就空中支援继续交涉。苏联参与和中国空军参战各有自己的时间表。此处的援助安排不会使美苏两国正式宣战。'
  })
  air.choices.find(c => c.isHistorical).subtitle = '苏联增加援助，支持志愿军。'
  fighting('v39_kr_10_third_offensive_seoul', 'prc', 'rok')
  fighting('v39_kr_11_ridgway_magnetic_tactics', 'prc', 'usa_un')
  fighting('v39_kr_14_fifth_offensive_stabilize', 'prc', 'usa_un')
  fighting('v39_kr_15_kaesong_panmunjom_talks', 'prc', 'usa_un')
  historical('v39_kr_16_shangganling_1952', 'v39_kr_15_kaesong_panmunjom_talks')
  fighting('v39_kr_16_shangganling_1952', 'prc', 'usa_un')
  fighting('v39_kr_18_jincheng_offensive', 'prc', 'rok')
  fighting('v39_kr_20_dien_bien_phu_1954', 'vietminh_1950', 'french_ic_1950')

  // The first Five-Year Plan did not require an air campaign. The armistice
  // and Indochina likewise remain independent of the player's October choice.
  const plan = event('v39_kr_17_prc_first_five_year')
  if (plan.requiresEvent && plan.requiresEvent !== air.id) throw new Error('一五计划前件已更改，须重新核对')
  delete plan.requiresEvent
  delete plan.requiresHistoricalChoice
  Object.assign(plan, {
    title: '第一个五年计划', headline: '中国开始执行第一个五年计划',
    body: '1953年起，中国按第一个五年计划安排经济建设，重点发展重工业。苏联援建项目陆续展开。计划覆盖1953年至1957年，正式文本在1955年由全国人大通过。',
    effectSummary: '优先发展重工业，或调整建设投资的方向。'
  })
  const industry = plan.choices.find(c => c.isHistorical)
  industry.title = '优先发展重工业'
  industry.subtitle = '增加工业产能和建设资金。'
}
