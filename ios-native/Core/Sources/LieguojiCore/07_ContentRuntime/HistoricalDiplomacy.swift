import Foundation

/// 活跃交战与同盟从当前局读取。开局时的争端、后援不隐式触发共同参战。
public enum HistoricalDiplomacy {
    public struct Link: Sendable, Equatable {
        public let partnerId: String
        public let partnerName: String
        public let kind: String
        public let note: String
    }

    private struct Background: Sendable {
        let a: String
        let b: String
        let kind: String
        let note: String

        init(_ a: String, _ b: String, _ kind: String, _ note: String) {
            self.a = a
            self.b = b
            self.kind = kind
            self.note = note
        }

        func partner(of id: String) -> String? {
            id == a ? b : (id == b ? a : nil)
        }
    }

    // 防务协定进入双边条约表。军援与对峙为开局背景说明，不写成军事同盟。
    private static let backgrounds: [String: [Background]] = [
        "ww1_1914": [
            Background("britain", "belgium", "防务协定", "英国与列强共同保证比利时中立"),
            Background("germany", "belgium", "争端对峙", "比利时中立与德军过境问题"),
            Background("austria_hungary", "russia", "争端对峙", "七月危机与俄国动员"),
            Background("germany", "france", "争端对峙", "德法动员，西线局势紧张")
        ],
        "ww2_europe_1939": [
            Background("uk", "poland", "防务协定", "英波互助协定"),
            Background("france", "poland", "防务协定", "法波同盟与安全保证"),
            Background("uk", "germany", "争端对峙", "英国要求德国从波兰撤军"),
            Background("france", "germany", "争端对峙", "法国要求德国从波兰撤军")
        ],
        "coldwar_1950": [
            Background("korea_north", "korea_south", "争端对峙", "三八线两侧的半岛对峙"),
            Background("ussr", "korea_north", "军援协助", "苏方提供装备和顾问援助"),
            Background("usa", "korea_south", "军援协助", "美方驻韩军事顾问团")
        ],
        "korean_1950": [
            Background("prc", "dprk", "军援协助", "志愿军入朝，尚未与南方部队交战"),
            Background("ussr", "dprk", "军援协助", "苏方提供装备和顾问援助"),
            Background("japan_sc", "usa_un", "军援协助", "日本境内的联合国军后勤基地")
        ],
        "cuban_1962": [
            Background("usa_1962", "japan_1962", "防务协定", "日美安保条约"),
            Background("usa_1962", "australia_1962", "防务协定", "澳新美安全条约"),
            Background("ussr_1962", "cuba_1962", "军援协助", "苏联向古巴提供军事援助"),
            Background("usa_1962", "cuba_1962", "争端对峙", "加勒比海危机"),
            Background("usa_1962", "ussr_1962", "争端对峙", "古巴问题上的美苏对峙"),
            Background("prc_1962", "india_1962", "争端对峙", "中印边界争端")
        ],
        "modern_2025": [
            Background("usa", "japan", "防务协定", "日美安保条约"),
            Background("usa", "south_korea", "防务协定", "美韩共同防御条约"),
            Background("usa", "australia", "防务协定", "澳新美安全条约"),
            Background("usa", "ukraine", "军援协助", "美国向乌克兰提供军事援助"),
            Background("uk", "ukraine", "军援协助", "英国向乌克兰提供军事援助"),
            Background("india", "pakistan", "争端对峙", "克什米尔争端")
        ]
    ]

    static func explicitOpeningPairs(_ r: JS, scenario: HistoricalScenario) -> Bool {
        guard scenario.isOfficial, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return false }
        switch scenario.id {
        case "ww1_1914", "ww2_europe_1939", "korean_1950", "modern_2025": return true
        default: return false
        }
    }

    static func applyOpeningLinks(_ r: JS, scenario: HistoricalScenario) {
        guard scenario.isOfficial, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624 else { return }
        for bg in backgrounds[scenario.id] ?? [] where bg.kind == "防务协定" {
            // 列强保证比利时中立不等同于英国与比利时缔结双边军事同盟。
            guard scenario.id != "ww1_1914",
                  let a = HistoricalEvents.nationId(r, specId: bg.a),
                  let b = HistoricalEvents.nationId(r, specId: bg.b) else { continue }
            DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "defense", years: 10)
        }
    }

    /// 同一个对手只显示当前最直接的关系，交战与停战优先于开局资料。
    public static func links(_ r: JS, nationId: String) -> [Link] {
        guard !r.regimes.isNull, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              let scene = r.regimes.historicalScenarioId.optionalString,
              let me = r.regimes.historicalSpecIds[nationId].optionalString else { return [] }
        let alive = Vassals.livingNations(r)
        guard alive.contains(nationId) else { return [] }
        let alliance = Vassals.allianceOf(r, nationId)
        let members = Set(alliance?.members.asArray.map(\.asString) ?? [])
        let defense = Set(DiplomacyDeep.defensePartners(r, of: nationId))
        let background = backgrounds[scene] ?? []
        var result = [Link]()
        for n in r.world.nations.asArray {
            let other = n.id.asString
            guard other != nationId, alive.contains(other) else { continue }
            let spec = r.regimes.historicalSpecIds[other].optionalString
            let rel = Wars.relation(r, nationId, other)
            let bg = spec.flatMap { peer in background.first { $0.partner(of: me) == peer } }
            let kind: String
            let note: String
            if rel?.status.optionalString == "war" {
                kind = "交战"
                note = "双方现处于交战状态"
            } else if members.contains(other) {
                kind = "同盟"
                note = alliance?.name.optionalString ?? "已结盟"
            } else if defense.contains(other) {
                kind = "防务协定"
                note = bg?.kind == kind ? "开局资料 · \(bg?.note ?? "")" : "共同防御条约仍然有效"
            } else if HistoricalEvents.isPermanentNeutral(r, nationId: other) {
                kind = "武装中立"
                note = "当前保持中立"
            } else if let bg, bg.kind != "防务协定" || scene == "ww1_1914" {
                // 停战后不能再把原有对峙显示为正在发生。
                guard (rel?.truceUntilDay.safeOptionalInt ?? 0) == 0,
                      (rel?.sinceDay.safeOptionalInt ?? 0) == 0 else { continue }
                kind = bg.kind
                note = "开局资料 · \(bg.note)"
            } else {
                continue
            }
            result.append(Link(partnerId: other, partnerName: n.name.asString, kind: kind, note: note))
        }
        return result
    }

    /// 从每日事件时钟调用。只处理当天仍满足因果条件的外交响应，避免对旧局或改写历史的路线补宣战。
    public static func advance(_ r: JS, year: Int, month: Int, day: Int) {
        guard !r.regimes.isNull, (r.regimes["historyRevision"].safeOptionalInt ?? 0) >= 624,
              HistoricalEvents.isHistoricalRoute(r),
              let scene = r.regimes.historicalScenarioId.optionalString else { return }

        func choice(_ event: String) -> Bool {
            r.regimes["historyChoices"][event]["historical"].isTruthy
        }
        func ids(_ left: String, _ right: String) -> (String, String)? {
            guard let a = HistoricalEvents.nationId(r, specId: left),
                  let b = HistoricalEvents.nationId(r, specId: right),
                  a != b, Vassals.alive(r, a), Vassals.alive(r, b) else { return nil }
            return (a, b)
        }
        func fighting(_ left: String, _ right: String) -> Bool {
            guard let (a, b) = ids(left, right) else { return false }
            return Wars.relation(r, a, b)?.status.optionalString == "war"
        }
        func enter(_ left: String, _ right: String, _ reason: String) {
            guard let (a, b) = ids(left, right) else { return }
            let rel = Wars.relation(r, a, b)
            guard rel?.status.optionalString != "war",
                  (rel?.truceUntilDay.safeOptionalInt ?? 0) <= r.world.day.asInt,
                  !DiplomacyDeep.hasTreaty(r, a, b, kind: "pact"),
                  !(Vassals.allianceOf(r, a)?.members.asArray.contains { $0.asString == b } ?? false) else { return }
            HistoricalEvents.forceHistoricalWar(r, attacker: a, defender: b, callAllies: false, reason: reason)
        }

        switch (scene, year, month, day) {
        case ("ww1_1914", 1914, 8, 3):
            if fighting("germany", "russia") {
                enter("germany", "france", "8月3日 · 德国向法国宣战")
            }
        case ("ww1_1914", 1914, 8, 6):
            if fighting("germany", "russia") && fighting("austria_hungary", "serbia") {
                enter("austria_hungary", "russia", "8月6日 · 奥匈向俄国宣战")
                enter("serbia", "germany", "8月6日 · 塞尔维亚与德国进入战争状态")
            }
        case ("ww1_1914", 1914, 8, 12):
            if fighting("austria_hungary", "russia") {
                if fighting("france", "germany") { enter("france", "austria_hungary", "8月12日 · 法国向奥匈递交照会") }
                if fighting("britain", "germany") { enter("britain", "austria_hungary", "8月12日 · 英国向奥匈宣战") }
            }
        case ("ww1_1914", 1914, 11, 2):
            if choice("ottoman_entry_1914") {
                enter("russia", "ottoman", "黑海事件后俄国向奥斯曼宣战")
            }
        case ("ww1_1914", 1914, 11, 5):
            if choice("ottoman_entry_1914") && fighting("russia", "ottoman") {
                enter("britain", "ottoman", "英国向奥斯曼宣战")
                enter("france", "ottoman", "法国向奥斯曼宣战")
            }
        case ("ww2_eve_1936", 1939, 9, 3), ("ww2_europe_1939", 1939, 9, 3):
            guard choice("fall_weiss_1939"), fighting("germany", "poland") else { return }
            enter("uk", "germany", "9月3日 · 撤军通牒到期，英国向德国宣战")
            enter("france", "germany", "9月3日 · 法国向德国宣战")
        case ("coldwar_1950", 1950, 10, 25):
            if choice("inchon_yalu_1950") && fighting("korea_north", "korea_south") {
                enter("prc", "korea_south", "志愿军入朝后首次交战")
            }
        case ("coldwar_1950", 1950, 11, 1):
            if choice("inchon_yalu_1950") && fighting("usa", "korea_north") && fighting("prc", "korea_south") {
                enter("prc", "usa", "云山战事 · 志愿军与美军交战")
            }
        case ("korean_1950", 1950, 10, 25):
            if choice("v39_kr_05_pva_cross_yalu") && fighting("dprk", "rok") {
                enter("prc", "rok", "志愿军入朝后首次交战")
            }
        case ("korean_1950", 1950, 11, 1):
            if choice("v39_kr_05_pva_cross_yalu") && fighting("usa_un", "dprk") && fighting("prc", "rok") {
                enter("prc", "usa_un", "云山战事 · 志愿军与美军交战")
            }
        case ("coldwar_1950", 1952, 4, 28):
            if choice("japan_boom_1951"), let (a, b) = ids("usa", "japan"), !fighting("usa", "japan") {
                DiplomacyDeep.upsertTreaty(r, a: a, b: b, kind: "defense", years: 10)
            }
        case ("coldwar_1950", 1953, 7, 27):
            guard choice("v3879_cw_peninsula_flashpoint_1950") else { return }
            var participants = [String]()
            for north in ["korea_north", "prc"] {
                for south in ["korea_south", "usa"] {
                    guard let (a, b) = ids(north, south), fighting(north, south) else { continue }
                    HistoricalEvents.forceHistoricalPeace(r, a: a, b: b)
                    for id in [a, b] where !participants.contains(id) { participants.append(id) }
                }
            }
            if !participants.isEmpty {
                _ = People.announce(r, kind: "diplomacy", text: "朝鲜半岛停战协定生效",
                                    reason: "7月27日，板门店停战，半岛交战各方停止战斗。",
                                    nations: participants, province: nil)
            }
        default: break
        }
    }
}
