import SwiftUI
import LieguojiCore

/// The nation panel (original StateInfoUI): ruler and state, treasury and destiny, diplomatic
/// relations, the state's wars, and the state-level actions (国家行为). While open, the map shows
/// the state's relations: enemies red, allies blue, vassals green, the overlord magenta.
struct NationInfo: Decodable {
    struct Ruler: Decodable {
        let name: String; let title: String; let age: Double
        var ageEvidence: String? = nil
        var female: Bool? = nil; var id: Int? = nil; var traits: [String]? = nil; var skills: [Double]? = nil
        var styledName: String? = nil; var eraName: String? = nil; var eraYearText: String? = nil
        var honorific: String? = nil; var surnameLessImperial: Bool? = nil; var traitSummary: [String]? = nil
    }
    /// 国家加成 (自定义) in percent: income, attack, defense, growth, speed.
    var bonus: [String: Double]? = nil
    /// 生计 (民族特性): Agriculture, Nomadic, Maritime, FishAndHunting, Commercial, Other.
    var livelihood: String? = nil
    struct Alliance: Decodable { let name: String; let members: [Int] }
    struct Side: Decodable { let nations: [Int]; let losses: Double }
    struct War: Decodable, Identifiable { let id: Int; let casusBelli: String; let goals: [String]; let months: Double; let sides: [Side]; let side: Int; let score: Double? }
    struct Person: Decodable, Identifiable { let id: Int?; let role: String; let name: String; let age: Double; let female: Bool; let traits: [String]; let skills: [Double]
        var ageEvidence: String? = nil
        var historicalTitle: String? = nil
        var relationNote: String? = nil
        var rosterBirthYear: Int? = nil
        var historyEpisodes: [PersonRecordLines.Episode]? = nil
        var key: Int { id ?? -1 } }
    let name: String; let culture: String; let religion: String; let polity: String
    var baseName: String? = nil; var nameTemplate: String? = nil; var rulingSurname: String? = nil; var restorationOrdinal: String? = nil
    let gold: Double; let goldPerMonth: Double; let destiny: Double
    let alive: Bool; let auto: Bool; let worldAuto: Bool
    let ruler: Ruler?
    /// 元首与掌权者: the head of government's seat where the form of government has one (首相、总理、
    /// 丞相、征夷大将军…), who holds it, and whether he, not the head of state, governs.
    struct Heads: Decodable { let premierTitle: String; let premierRules: Bool; let elected: Bool; var premierName: String? = nil; var premierId: Int? = nil; var premierHouseId: String? = nil }
    var heads: Heads? = nil
    struct ActualRuler: Decodable { let id: Int; let name: String; let title: String; var houseId: String? = nil; var houseName: String? = nil }
    struct PolityDetail: Decodable {
        struct Transition: Decodable, Identifiable { let id: String; let title: String; let subtitle: String; let targetStyle: String; let dramatic: Bool }
        let camp: String; let fiefRule: String; let allowsFiefs: Bool
        let summary: String; let traitLine: String
        let stability: Int; let coupRisk: Int; let coupLevel: String
        let pressure: String; let likelyPath: String
        var defeatShock: Int? = nil
        var mood: Int? = nil
        let transitions: [Transition]
    }
    var polityDetail: PolityDetail? = nil
    struct Claim: Decodable, Identifiable { let nation: Int; let years: Int; var id: Int { nation } }
    var claims: [Claim]? = nil
    struct CourtPower: Decodable {
        let crown: Int; let houses: Int; let military: Int; let council: Int
        let dominant: String; let effect: String; var regency: String? = nil
        var title: String? = nil; var pillars: [String]? = nil; var imbalance: String? = nil
    }
    var courtPower: CourtPower? = nil
    struct CourtAgenda: Decodable {
        struct Choice: Decodable, Identifiable {
            let id: String; let label: String; let tag: String; let detail: String; let tone: String
        }
        let id: String; let title: String; let desc: String
        let support: String; let oppose: String; let effect: String
        var tag: String? = nil
        var cooldownDays: Int? = nil
        var resolvedTitle: String? = nil
        var resolvedOutcome: String? = nil
        var choices: [Choice]? = nil
    }
    var agenda: CourtAgenda? = nil
    struct SeaTransport: Decodable {
        let used: Int; let capacity: Int
        let totalPorts: Int; let blockadedPorts: Int; let unblockedPorts: Int
        var controlScore: Int? = nil; var controlLabel: String? = nil; var tradeBonusPct: Int? = nil
    }
    var seaTransport: SeaTransport? = nil
    struct ReputationInfo: Decodable {
        let score: Int; let label: String; let opinionMod: Int
    }
    var reputation: ReputationInfo? = nil
    struct TechRow: Decodable, Identifiable {
        let id: String; let label: String; let short: String
        let level: Int; let progress: Int; let tierName: String
        let effect: String; let investCost: Int
    }
    var tech: [TechRow]? = nil
    struct ActiveChain: Decodable, Identifiable {
        struct Choice: Decodable, Identifiable {
            let id: String; let label: String; let tag: String; let detail: String
        }
        let id: String; let title: String; let category: String; let desc: String
        let choices: [Choice]
    }
    var activeChain: ActiveChain? = nil
    var strategy: String? = nil
    var strategyCooldown: Int? = nil
    var decreeCooldowns: [String: Int]? = nil
    var taxPolicy: String? = nil
    struct GrandSummary: Decodable {
        let wondersOwned: Int
        let wonderBuilding: String
        let wonderMonthsLeft: Int
        let missionsClaimable: Int
        let missionsClaimed: Int
        let missionsTotal: Int
        let goldenAgeLeft: Int
        let goldenAgeCanStart: Bool
        var expeditionsDone: Int? = nil
        var expeditionsTotal: Int? = nil
        var expeditionActive: String? = nil
    }
    var grand: GrandSummary? = nil
    var reformSlotsUsed: Int? = nil
    var reformSlotsMax: Int? = nil
    var edictQuotaUsed: Int? = nil
    var edictQuotaMax: Int? = nil
    var centralization: String? = nil
    var centralCooldown: Int? = nil
    var reformCooldown: Int? = nil
    var autoDecide: Bool? = nil
    var historicalEra: String? = nil
    var grandStrategy: String? = nil
    var grandStrategyTitle: String? = nil
    var grandStrategySummary: String? = nil
    var eraSevenTier: String? = nil
    var eraSevenTitle: String? = nil
    var eraSevenLockNote: String? = nil
    var dualCalendar: String? = nil
    struct RulerEvalInfo: Decodable { let tier: Int; let label: String; let summary: String }
    struct RealmStrainInfo: Decodable { let level: Int; let label: String; let summary: String }
    struct TacticalIQInfo: Decodable {
        let score: Int; let tier: Int; let label: String; let summary: String
        let commanderName: String; let commanderMilitary: Int; let rulerMilitary: Int
    }
    var rulerEval: RulerEvalInfo? = nil
    var realmStrain: RealmStrainInfo? = nil
    var tacticalIQ: TacticalIQInfo? = nil
    var autoStrategy: Bool? = nil
    var globalAutoGovern: Bool? = nil
    struct CultureDoctrineInfo: Decodable { let title: String; let summary: String; let effectLine: String }
    var cultureDoctrine: CultureDoctrineInfo? = nil
    var holdsHolySite: Bool? = nil
    var emblem: String? = nil
    let enemies: [Int]; let alliance: Alliance?; let overlord: Int; let vassals: [Int]
    let wars: [War]
    struct Truce: Decodable { let nation: Int; let years: Int; let required: Int }
    let truces: [Truce]?
    let people: [Person]?
    struct Office: Decodable { let office: String; let name: String; let age: Double; let fit: Double; let person: Int?; var ageEvidence: String? = nil }
    struct Commander: Decodable { let name: String; let age: Double; let enemy: Int; let person: Int?; var ageEvidence: String? = nil }
    struct House: Decodable {
        let id: String?; let name: String; var surname: String? = nil; var headName: String? = nil; var keyMembers: String? = nil
        var allowFemale: Bool? = nil; let influence: Double; let provinces: Int; let ruling: Bool; var governing: Bool? = nil; var nominalRoyal: Bool? = nil
        let members: Int; let stance: String?; let relation: Double?; var rival: String? = nil
        var history: [Double]? = nil; var fiefCooldown: Int? = nil
    }
    struct Court: Decodable {
        struct AIProfile: Decodable {
            let rulerName: String
            let rulerTitle: String
            let archetype: String
            let summary: String
            let military: Int
            let administrative: Int
            let diplomatic: Int
            let charisma: Int
            let traits: [String]
            let priorities: [String]
        }
        struct AICourtLogEntry: Decodable, Identifiable {
            var id: String { "\(day)|\(category)|\(title)|\(decisionMaker)" }
            let day: Int
            let yearText: String
            let category: String
            let decisionMaker: String
            let title: String
            let detail: String
        }
        let governance: Double; let centralIncome: Double; let offices: [Office]; let temper: Double?; let manual: Bool?
        var fiefRule: String? = nil; var allowsFiefs: Bool? = nil; var actualRuler: ActualRuler? = nil
        var aiAutoGovern: Bool? = nil
        var aiProfile: AIProfile? = nil
        var aiCourtLog: [AICourtLogEntry]? = nil
        struct Trait: Decodable { let name: String; let text: String }
        let traits: [Trait]?
        /// 叛乱形势: whether provinces can rise now and the likeliest ones.
        struct Unrest: Decodable { struct Spot: Decodable { let name: String; let chance: Int }; let status: String; let open: Bool; let destiny: Double?; let provinces: [Spot] }
        let rebellion: Unrest?
        struct Governor: Decodable { let province: Int; let name: String; let holder: String?; let fit: Double?; let person: Int? }
        let governorList: [Governor]?
        let provinces: Int; let occupied: Int; let lost: Int; let governors: Int
        let commanders: [Commander]; let houses: [House]
    }
    let court: Court?
    struct Party: Decodable { let name: String; let seats: Int; var line: String? = nil; var effect: String? = nil; var policies: [String]? = nil }
    struct Treaty: Decodable { let nation: Int; let kind: String; let years: Int }
    let style: String?; let styleLabel: String?
    /// 宗教: the state faith's effect and the realm by faith.
    struct FaithShare: Decodable { let id: String; let name: String; let provinces: Int; let heresy: Bool }
    var creedEffect: String? = nil; var faiths: [FaithShare]? = nil
    /// 国势 and 制度.
    struct Sway: Decodable { let name: String; let value: String; let text: String }
    struct ReformRow: Decodable { let id: String; let name: String; let text: String; let on: Bool }
    var sway: [Sway]? = nil; var reforms: [ReformRow]? = nil
    struct TraitToggle: Decodable { let key: String; let name: String; let text: String; let on: Bool }
    var allTraits: [TraitToggle]? = nil; var customTitles: [String: String]? = nil
    /// 国力走势: monthly strength, the last ten years.
    var power: [Double]? = nil
    let parties: [Party]?
    let treaties: [Treaty]?
}

/// CollapsibleSectionUI (original StateInfoNewUI sections): a header with a chevron; 0.25 s fold
/// animation (m_AnimationDuration). The default state is given per section (m_StartExpanded).
/// 非泛型延迟闭包设计：彻底切断折叠分节向父视图传播的巨型泛型类型树，且收起时不构建子视图树。
struct FoldSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    var summary: String?
    private let key: String
    @State var expanded: Bool
    private let content: () -> AnyView
    /// 展开与否按标题（去掉括号里的数目）记住，下次打开还是玩家上次的样子；收起时标题右侧给一行摘要，
    /// 不展开也知道大概，页面不用一路往下翻。
    init<Content: View>(_ title: String, expanded: Bool, summary: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.summary = summary
        self.content = { AnyView(content()) }
        key = "fold." + (title.components(separatedBy: "（").first ?? title)
        _expanded = State(initialValue: (UserDefaults.standard.object(forKey: key) as? Bool) ?? expanded)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                GameFeel.shared.tap()
                let next = !expanded
                withAnimation(reduceMotion ? nil : (next ? Motion.categoryOpen : Motion.categoryClose)) { expanded = next }
                UserDefaults.standard.set(expanded, forKey: key)
            } label: {
                HStack(spacing: 8) {
                    SectionLabel(title, inset: false).fixedSize()
                    Spacer(minLength: 6)
                    if !expanded, let summary, !summary.isEmpty {
                        Text(summary).font(Theme.label).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8).transition(.opacity)
                    }
                    InkIcon(glyph: .chevronDown, size: 15, weight: 1.65).foregroundStyle(Theme.ink2).rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, Theme.Layout.sectionInset).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.giltRow)
            .accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded { content().transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .clipped()
    }
}
