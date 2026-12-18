import Foundation
import LieguojiCore

/// 只解释同一帧的任务与航次。军令簿仍然保存下令时的目的地和缘由。
struct ArmyDispatch {
    let reading: UnitOrderReading
    let origin: String
    let destination: String?
    let command: String
    let task: String
    let blocked: Bool
    let atSea: Bool
    let trip: GameState.Passage?
    let carrier: GameState.Fleet?
    let needsLanding: Bool
    let hasPassage: Bool
    let localMove: Bool

    static func isTransferring(_ id: String, in passages: [GameState.Passage]?) -> Bool {
        passages?.contains {
            $0.armyId == id && $0.stage != "closed" && $0.stage != "missing" && !$0.stage.isEmpty
        } == true
    }

    init(_ a: GameState.Army, state: GameState, map: WorldMap) {
        func place(_ index: Int?) -> String? {
            guard let index, map.meta.provinces.indices.contains(index) else { return nil }
            let name = map.meta.provinces[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
        let reading = UnitOrderReading(army: a)
        self.reading = reading
        let active = Self.isTransferring(a.id, in: state.passages)
        let manifest = active ? PassageManifest(state) : nil
        let trip = manifest?.trip(for: a.id)
        self.trip = trip
        hasPassage = active
        if let id = manifest?.carrier(for: a.id), manifest?.passenger(on: id) == a.id {
            carrier = state.fleets?.first { $0.id == id && $0.nation == a.nation && $0.ships > 0 && $0.status != "lost" }
        } else { carrier = nil }
        let aboard = a.embarked == true || a.status == "embarked" || carrier != nil || trip?.loaded == true
        let landing = trip?.stage == "landing"
        atSea = aboard || landing
        needsLanding = active && (aboard || landing || (trip?.stage == "boarding" && a.province < 0))
        let fighting = a.status == "fighting"
        blocked = !fighting && !atSea && (a.travel == "blocked" || UnitOrderReading.withdrawalIssue(a) != nil)
        let moving = a.travel == "moving"
        let local = !atSea && !fighting && moving && a.province >= 0 && a.destination == a.province
        localMove = local
        origin = atSea ? (landing ? "靠岸处" : "海上") : (place(a.province) ?? "途中")
        if fighting {
            destination = nil
        } else if atSea {
            let stage = trip?.stage
            // 返航不能沿用原行军目标，停航更不能误报原航次仍在前进。
            var port: String?
            if let id = trip?.destinationPortId, !id.isEmpty,
               let matches = state.ports?.filter({ $0.id == id }),
               matches.count == 1, let name = place(matches[0].province) {
                port = name.hasSuffix("港") ? name : name + "港"
            }
            if stage == "paused" { destination = nil }
            else if stage == "returning" { destination = port }
            else if active && trip == nil { destination = nil }
            else { destination = port ?? place(trip?.plannedProvince) ?? place(a.destination) }
        } else if (moving || blocked) && !local {
            destination = place(a.destination)
        } else {
            destination = nil
        }

        if a.manual { command = "玩家军令" }
        else if let mission = reading.assignment, ["assembling", "outbound", "returning"].contains(mission) {
            command = "自动远征"
        } else { command = "自主调度" }
        if fighting { task = "正在交战" }
        else if blocked { task = a.status == "retreating" ? "撤退受阻" : "行军受阻" }
        else if landing { task = "正在下船" }
        else if atSea {
            switch trip?.stage {
            case "paused": task = "海上停航"
            case "returning": task = "随舰返航"
            case "offshore": task = "近岸等待"
            default: task = a.status == "retreating" ? "海上撤退" : "渡海"
            }
        } else if a.status == "retreating" { task = moving ? "撤退" : "回撤停驻" }
        else if a.status == "sieging" { task = "围城" }
        else if local { task = "本州调动" }
        else if a.travel == "halted" { task = "原地停驻" }
        else if trip?.stage == "boarding" { task = "准备登船" }
        else if let duty = reading.activity, let title = Self.duties[duty] { task = title }
        else { task = moving ? "行军" : "待命" }
    }

    private static let duties = ["attacking": "进攻", "supporting": "驰援", "guarding": "驻防",
                                 "staging": "集结", "converging": "汇合"]

    func itinerary(_ army: GameState.Army, paused: Bool) -> ArmyItinerary {
        ArmyItinerary(army: army, fighting: army.status == "fighting", blocked: blocked, atSea: atSea,
                      passageStage: trip?.stage, hasTarget: destination != nil || localMove, paused: paused)
    }
}
