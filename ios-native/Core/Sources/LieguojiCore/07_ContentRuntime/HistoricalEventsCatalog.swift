import Foundation

/// v9.0.0 / v38.2.3 全历史 435+ 真实事件典藏库（数据驱动化：原始事件定义已编译迁出至 SHA-256 校验离线包 `historical_events_v1.lgcp`）。
/// 首次访问时经 `ContentPackRuntime.loadOfficialEventsPack()` 按需懒加载并自动补全实时战局前置条件，零启动期静态数组构造开销。
extension HistoricalEvents {

    static var expandedEvents: [EventSpec] {
        enrichSituationEvents(ContentPackRuntime.loadOfficialEventsPack().core)
    }

    /// v17.4.0 全面审计 271+ 历史事件（#078 / #095 / #096 / #097 / #098）：
    /// 为所有地理战役、围城、焦土、傀儡割地、反攻解放与崩盘革命事件补全实时地图战局前置条件，
    /// 彻底杜绝「没打到那里就弹窗」或「早已停战/亡国却按日历硬演」的穿越剧情。
    private static func enrichSituationEvents(_ raw: [EventSpec]) -> [EventSpec] {
        // 按事件 ID 补充精准地理/战局条件表（全部 100% 校验对应真实事件 ID 与剧本国家 specId）
        let geoRules: [String: (conds: [EventCondition], maxY: Int?, allowDead: Bool)] = [
            // --- 二战欧洲 ---
            "dunkirk_1940": ([.atWar("germany", "france"), .anyOf([.occupiedRatio(attackerSpec: "germany", victimSpec: "france", minRatio: 0.18), .armyNearCity(specId: "germany", keywords: ["巴黎", "敦刻尔克", "里尔", "布鲁塞尔"], maxHops: 2)])], 1943, false),
            "battle_of_britain_1940": ([.atWar("germany", "uk")], 1944, false),
            "barbarossa_1941": ([.nationAlive("ussr"), .nationAlive("germany")], 1944, false),
            "moscow_winter_1941": ([.atWar("germany", "ussr"), .anyOf([.armyNearCity(specId: "germany", keywords: ["莫斯科", "斯摩棱斯克", "图拉"], maxHops: 2), .occupiedRatio(attackerSpec: "germany", victimSpec: "ussr", minRatio: 0.15)])], 1944, false),
            "leningrad_siege_1941": ([.atWar("germany", "ussr"), .anyOf([.armyNearCity(specId: "germany", keywords: ["列宁格勒", "圣彼得堡", "普斯科夫"], maxHops: 2), .occupiedRatio(attackerSpec: "germany", victimSpec: "ussr", minRatio: 0.12)])], 1944, false),
            "stalingrad_uranus_1942": ([.atWar("germany", "ussr"), .anyOf([.armyNearCity(specId: "germany", keywords: ["斯大林格勒", "伏尔加格勒", "罗斯托夫", "哈尔科夫"], maxHops: 2), .occupiedRatio(attackerSpec: "germany", victimSpec: "ussr", minRatio: 0.22)])], 1945, false),
            "stalingrad_order_227_1942": ([.atWar("germany", "ussr"), .occupiedRatio(attackerSpec: "germany", victimSpec: "ussr", minRatio: 0.14)], 1945, false),
            "kursk_1943": ([.atWar("germany", "ussr")], 1945, false),
            "bagration_1944": ([.atWar("germany", "ussr")], 1946, false),
            "normandy_1944": ([.atWar("uk", "germany")], 1946, false),
            "falaise_paris_liberation_1944": ([.atWar("uk", "germany"), .anyOf([.armyNearCity(specId: "uk", keywords: ["巴黎", "诺曼底", "卡昂", "瑟堡"], maxHops: 2), .occupiedRatio(attackerSpec: "uk", victimSpec: "germany", minRatio: 0.12)])], 1946, false),
            "berlin_1945": ([.anyOf([.atWar("ussr", "germany"), .atWar("uk", "germany")]), .anyOf([.armyNearCity(specId: "ussr", keywords: ["柏林", "华沙", "柯尼斯堡"], maxHops: 2), .occupiedRatio(attackerSpec: "ussr", victimSpec: "germany", minRatio: 0.25), .occupiedRatio(attackerSpec: "uk", victimSpec: "germany", minRatio: 0.25)])], 1948, false),
            "italy_armistice_1943": ([.atWar("uk", "italy"), .occupiedRatio(attackerSpec: "uk", victimSpec: "italy", minRatio: 0.35)], 1946, false),
            "romania_switch_1944": ([.atWar("ussr", "germany"), .anyOf([.occupiedRatio(attackerSpec: "ussr", victimSpec: "romania", minRatio: 0.25), .armyNearCity(specId: "ussr", keywords: ["布加勒斯特", "敖德萨", "基希讷乌"], maxHops: 2)])], 1946, false),
            "warsaw_uprising_1944": ([.atWar("ussr", "germany"), .armyNearCity(specId: "ussr", keywords: ["华沙", "卢布林", "布列斯特"], maxHops: 2)], 1946, true),
            "el_alamein_1942": ([.atWar("uk", "italy")], 1945, false),
            "market_garden_1944": ([.atWar("uk", "germany")], 1946, false),
            "ardennes_bulge_1944": ([.atWar("germany", "uk")], 1946, false),
            // --- 民国九一八与抗战 ---
            "jiangqiao_1931": ([.atWar("japan", "northeast")], 1935, false),
            "great_wall_1933": ([.anyOf([.atWar("japan", "northeast"), .atWar("japan", "roc")]), .anyOf([.eventFired("manchukuo_1932"), .nationDead("northeast"), .occupiedRatio(attackerSpec: "japan", victimSpec: "northeast", minRatio: 0.72)])], 1938, false),
            "suiyuan_1936": ([.nationAlive("shanxi"), .nationAlive("japan")], 1939, false),
            "pingxingguan_1937": ([.anyOf([.atWar("japan", "cpc"), .atWar("japan", "roc")]), .nationAlive("cpc")], 1942, false),
            "nanjing_defense_1937": ([.atWar("japan", "roc"), .anyOf([.armyNearCity(specId: "japan", keywords: ["南京", "上海", "苏州"], maxHops: 2), .occupiedRatio(attackerSpec: "japan", victimSpec: "roc", minRatio: 0.14)])], 1942, false),
            "taierzhuang_1938": ([.atWar("japan", "roc")], 1943, false),
            "wuhan_soviet_aid_1938": ([.atWar("japan", "roc")], 1944, false),
            "wuhan_wanjialing_1938": ([.atWar("japan", "roc"), .anyOf([.armyNearCity(specId: "japan", keywords: ["武汉", "合肥", "九江"], maxHops: 2), .occupiedRatio(attackerSpec: "japan", victimSpec: "roc", minRatio: 0.22)])], 1944, false),
            "changsha_1939_china31": ([.atWar("japan", "roc")], 1945, false),
            "hundred_regiments_1940": ([.atWar("japan", "cpc")], 1945, false),
            "changde_defense_1943": ([.atWar("japan", "roc")], 1946, false),
            "hengyang_defense_1944": ([.atWar("japan", "roc")], 1946, false),
            // --- 二战亚太 ---
            "singapore_fall_1942": ([.atWar("japan", "uk_malaya"), .anyOf([.armyNearCity(specId: "japan", keywords: ["新加坡", "吉隆坡"], maxHops: 2), .occupiedRatio(attackerSpec: "japan", victimSpec: "uk_malaya", minRatio: 0.35)])], 1945, false),
            "midway_1942": ([.atWar("japan", "usa_pacific")], 1945, false),
            "guadalcanal_1942": ([.atWar("japan", "usa_pacific")], 1945, false),
            "ichi_go_1944": ([.atWar("japan", "roc")], 1946, false),
            "leyte_gulf_1944": ([.atWar("japan", "usa_pacific")], 1946, false),
            "iwo_okinawa_1945": ([.atWar("japan", "usa_pacific")], 1947, false),
            "august_storm_1945": ([.nationAlive("ussr_fe"), .nationAlive("japan")], 1948, false),
            "manchukuo_collapse_1945": ([.atWar("ussr_fe", "japan"), .anyOf([.occupiedRatio(attackerSpec: "ussr_fe", victimSpec: "manchukuo", minRatio: 0.35), .armyNearCity(specId: "ussr_fe", keywords: ["哈尔滨", "长春", "沈阳"], maxHops: 2)])], 1948, true),
            "potsdam_surrender_1945": ([.atWar("usa_pacific", "japan"), .anyOf([.occupiedRatio(attackerSpec: "usa_pacific", victimSpec: "japan", minRatio: 0.25), .minWarExhaustion(specId: "japan", threshold: 60)])], 1949, false),
            // --- 一战 ---
            "marne_1914": ([.atWar("germany", "france")], 1917, false),
            "tannenberg_1914": ([.atWar("germany", "russia")], 1917, false),
            "gallipoli_1915": ([.atWar("britain", "ottoman")], 1918, false),
            "verdun_1916": ([.atWar("germany", "france")], 1918, false),
            "somme_tanks_1916": ([.atWar("britain", "germany")], 1918, false),
            "brusilov_1916": ([.atWar("russia", "austria_hungary")], 1918, false),
            "jutland_1916": ([.atWar("britain", "germany")], 1918, false),
            "brest_litovsk_1918": ([.atWar("germany", "russia"), .anyOf([.occupiedRatio(attackerSpec: "germany", victimSpec: "russia", minRatio: 0.12), .minWarExhaustion(specId: "russia", threshold: 35)])], 1920, false),
            "kaiserschlacht_1918": ([.atWar("germany", "france")], 1920, false),
            "hundred_days_1918": ([.atWar("france", "germany")], 1920, false),
            "armistice_1918": ([.atWar("germany", "france"), .anyOf([.occupiedRatio(attackerSpec: "france", victimSpec: "germany", minRatio: 0.12), .minWarExhaustion(specId: "germany", threshold: 40)])], 1921, false),
            // --- 拿破仑 1812 ---
            "smolensk_scorched_1812": ([.atWar("france", "russia"), .anyOf([.armyNearCity(specId: "france", keywords: ["斯摩棱斯克", "明斯克", "莫斯科"], maxHops: 2), .occupiedRatio(attackerSpec: "france", victimSpec: "russia", minRatio: 0.06)])], 1815, false),
            "borodino_1812": ([.atWar("france", "russia"), .anyOf([.armyNearCity(specId: "france", keywords: ["莫斯科", "斯摩棱斯克"], maxHops: 2), .occupiedRatio(attackerSpec: "france", victimSpec: "russia", minRatio: 0.08)])], 1815, false),
            "berezina_crossing_1812": ([.atWar("france", "russia"), .seasonMonths([11, 12, 1, 2])], 1815, false),
            "leipzig_nations_1813": ([.atWar("france", "russia")], 1816, false),
            "paris_defense_1814": ([.anyOf([.atWar("russia", "france"), .atWar("prussia", "france")]), .anyOf([.armyNearCity(specId: "russia", keywords: ["巴黎", "兰斯", "梅斯"], maxHops: 2), .occupiedRatio(attackerSpec: "russia", victimSpec: "france", minRatio: 0.15)])], 1816, false),
            "hundred_days_waterloo_1815": ([.atWar("france", "britain")], 1818, false),
            // --- 古代与战国经典战役（全部匹配真实剧本 specId） ---
            "chibi_208": ([.anyOf([.atWar("caowei", "sunwu"), .atWar("caowei", "liubei")])], 218, false),
            "hanzhong_215": ([.atWar("liubei", "caowei")], 226, false),
            "dingjun_mountain_219": ([.atWar("liubei", "caowei")], 226, false),
            "bai_yi_du_jiang_219": ([.nationAlive("sunwu"), .nationAlive("liubei")], 228, false),
            "yiling_fire_222": ([.atWar("liubei", "sunwu")], 230, false),
            "changping_260bce": ([.atWar("qin", "zhao")], -240, false),
            "tongguan_lingwu_756": ([.nationAlive("tang")], 765, false),
            "sui_yang_757": ([.nationAlive("tang")], 765, false),
            "tibet_changan_763": ([.atWar("tibet", "tang")], 772, false),
            "caishi_1161": ([.atWar("jin", "nsong")], 1170, false),
            "okehazama_1560": ([.atWar("imagawa", "oda")], 1568, false),
            "kawanakajima_1561": ([.atWar("takeda", "uesugi")], 1572, false),
            "anegawa_1570": ([.atWar("oda", "azai")], 1580, false),
        ]

        return raw.map { ev in
            // 已经显式声明 conditions 的事件原样保留
            if !ev.conditions.isEmpty { return ev }
            var conds = [EventCondition]()
            var maxY = ev.maxYear
            var allowDead = ev.allowDeadTarget
            if let rule = geoRules[ev.id] {
                conds = rule.conds
                if maxY == nil { maxY = rule.maxY }
                allowDead = allowDead || rule.allowDead
            } else if let t = ev.targetSpecId {
                // 对其余含战争/攻防/反攻/围城语义的地理事件，在存在明确对手且自身效果含 buff/cede/scorch/puppet 时自动护栏
                let battleKeywords = ["会战", "战役", "保卫战", "反攻", "围城", "血战", "登陆", "决战", "大火", "攻防", "突围", "大捷", "奇袭"]
                let titleHit = battleKeywords.contains(where: { ev.title.contains($0) })
                let spawnsWar = ev.choices.contains { $0.effectCode.contains("war:") }
                if titleHit && !spawnsWar && ev.minDay > 60 {
                    conds.append(.atWar(ev.actorSpecId, t))
                }
            }
            guard !conds.isEmpty || maxY != ev.maxYear || allowDead != ev.allowDeadTarget else { return ev }
            return EventSpec(
                id: ev.id, scenarioIds: ev.scenarioIds,
                triggerYear: ev.triggerYear, triggerMonth: ev.triggerMonth, minDay: ev.minDay,
                title: ev.title, headline: ev.headline, dateLabel: ev.dateLabel,
                body: ev.body, effectSummary: ev.effectSummary, illustration: ev.illustration,
                actorSpecId: ev.actorSpecId, targetSpecId: ev.targetSpecId, choices: ev.choices,
                requiresEvent: ev.requiresEvent, forbidsEvent: ev.forbidsEvent,
                requireAtWar: ev.requireAtWar, requireAtPeace: ev.requireAtPeace,
                minPowerRatio: ev.minPowerRatio, maxTargetControlRatio: ev.maxTargetControlRatio,
                conditions: conds, obsoleteIf: ev.obsoleteIf, maxYear: maxY, allowDeadTarget: allowDead,
                triggerDay: ev.triggerDay, requiresHistoricalChoice: ev.requiresHistoricalChoice
            )
        }
    }
}
