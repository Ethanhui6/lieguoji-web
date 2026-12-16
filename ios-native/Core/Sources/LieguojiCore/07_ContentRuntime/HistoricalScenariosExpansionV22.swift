import Foundation

/// v22.0.0（Stage M3-02 / M3-03）历史剧本大资料片扩容引擎：
/// 1. 保留 `officialScenarios`（12 部 GIS 烘焙核心剧本）100% 向下兼容既有回归契约；
/// 2. 内置 4 部全新旗舰史诗剧本（`expansionScenarios`）：
///    - `rome_218bce`    《第二次布匿战争 · 汉尼拔越阿尔卑斯》（公元前218年 · 地中海与欧亚）
///    - `crusades_1187`  《赫丁风云 · 第三次十字军东征》（公元1187年 · 地中海与欧亚）
///    - `ming_qing_1644` 《甲申鼎革 · 明清易代》（公元1644年 · 中国全图）
///    - `europe_1870`    《铁血宰相 · 普法战争》（公元1870年 · 欧洲全图）
///    搭配 24 条专属战局实控/因果链事件、真实战略枢纽锚点与卷首史话；
/// 3. 提供线程安全外部 JSON 剧本热更仓（`HistoricalScenarioPack` / `loadExternalScenarioPack`），
///    支持从 COS/R2 2GB+ 模块包免换包热加载扩展至 24+ 部真实历史剧本。
extension HistoricalScenarios {

    // MARK: - 1. 外部 JSON 剧本热更包模型与线程安全存储

    public struct HistoricalScenarioPack: Codable, Equatable, Sendable {
        public let packVersion: Int
        public let packId: String
        public let scenarios: [HistoricalScenario]

        public init(packVersion: Int = 1, packId: String, scenarios: [HistoricalScenario]) {
            self.packVersion = packVersion
            self.packId = packId
            self.scenarios = scenarios
        }
    }

    public struct ExternalScenarioPackResult: Codable, Equatable, Sendable {
        public let ok: Bool
        public let packId: String
        public let loadedCount: Int
        public let totalScenarioCount: Int
        public let errors: [String]
        public let reason: String
    }

    private static let externalScenariosLock = NSLock()
    private static var externalScenarioOverrides: [String: HistoricalScenario] = [:]

    public static var externalScenarioCount: Int {
        externalScenariosLock.lock()
        defer { externalScenariosLock.unlock() }
        return externalScenarioOverrides.count
    }

    /// v39.2.3 最初 12 部核心基础剧本 ID 集合（主剧本馆默认精选精修入口；其余 26 部保留在归档折叠区，零删档零新增）。
    public static let coreScenarioIds: Set<String> = Set(officialScenarios.map(\.id))

    /// 主剧本馆精选：最初 12 部基础历史剧本（若存在同名外部覆写则透明替换）。
    public static var coreScenarios: [HistoricalScenario] {
        allScenarios.filter { coreScenarioIds.contains($0.id) }
    }

    /// 折叠归档区：其余扩展历史剧本（26 部内置扩展及额外外部剧本），默认收起以免冲淡主打剧本打磨重心。
    public static var archivedScenarios: [HistoricalScenario] {
        allScenarios.filter { !coreScenarioIds.contains($0.id) }
    }

    /// 全部可玩历史剧本：12 部核心 GIS 精绘剧本 + 4 部 v22 + 9 部 v23 + 13 部 v39 史诗剧本（共 38 部内置）+ 热更外部剧本。
    public static var allScenarios: [HistoricalScenario] {
        externalScenariosLock.lock()
        let ext = externalScenarioOverrides
        externalScenariosLock.unlock()
        var out = officialScenarios + expansionScenarios + expansionScenariosV23 + expansionScenariosV39
        guard !ext.isEmpty else { return out }
        var idxById = Dictionary(uniqueKeysWithValues: out.enumerated().map { ($0.element.id, $0.offset) })
        for sid in ext.keys.sorted() {
            guard let sc = ext[sid] else { continue }
            if let existing = idxById[sid] {
                out[existing] = sc
            } else {
                idxById[sid] = out.count
                out.append(sc)
            }
        }
        return out
    }

    /// 校验并原子热加载外部 JSON 历史剧本包（非法定义或重复国 ID 时整包拒绝，绝不污染线上剧本库）。
    @discardableResult
    public static func loadExternalScenarioPack(jsonData: Data) -> ExternalScenarioPackResult {
        let pack: HistoricalScenarioPack
        do {
            pack = try JSONDecoder().decode(HistoricalScenarioPack.self, from: jsonData)
        } catch {
            return ExternalScenarioPackResult(
                ok: false,
                packId: "",
                loadedCount: 0,
                totalScenarioCount: allScenarios.count,
                errors: ["decode_failed:\(error.localizedDescription)"],
                reason: "外部剧本包 JSON 解析失败：\(error.localizedDescription)"
            )
        }
        return loadExternalScenarioPack(pack)
    }

    @discardableResult
    public static func loadExternalScenarioPack(_ pack: HistoricalScenarioPack) -> ExternalScenarioPackResult {
        var errors = [String]()
        var seenSc = Set<String>()
        for sc in pack.scenarios {
            if sc.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                errors.append("empty_scenario_id")
                continue
            }
            if !seenSc.insert(sc.id).inserted {
                errors.append("duplicate_scenario_id:\(sc.id)")
            }
            if sc.nations.count < 2 {
                errors.append("too_few_nations:\(sc.id)")
            }
            var nids = Set<String>()
            for n in sc.nations {
                if n.id.isEmpty || n.name.isEmpty || n.capitalName.isEmpty {
                    errors.append("incomplete_nation:\(sc.id):\(n.id)")
                }
                if !nids.insert(n.id).inserted {
                    errors.append("duplicate_nation:\(sc.id):\(n.id)")
                }
            }
            for w in sc.openingWars {
                if !nids.contains(w.attackerId) || !nids.contains(w.defenderId) {
                    errors.append("invalid_war_ref:\(sc.id):\(w.attackerId)->\(w.defenderId)")
                }
            }
        }
        if !errors.isEmpty {
            return ExternalScenarioPackResult(
                ok: false,
                packId: pack.packId,
                loadedCount: 0,
                totalScenarioCount: allScenarios.count,
                errors: errors,
                reason: "外部剧本包校验未通过（\(errors.count) 处错误），已原子拒收。"
            )
        }
        externalScenariosLock.lock()
        for sc in pack.scenarios {
            externalScenarioOverrides[sc.id] = sc
        }
        externalScenariosLock.unlock()
        let total = allScenarios.count
        return ExternalScenarioPackResult(
            ok: true,
            packId: pack.packId,
            loadedCount: pack.scenarios.count,
            totalScenarioCount: total,
            errors: [],
            reason: "已成功热加载外部剧本包「\(pack.packId)」（\(pack.scenarios.count) 部剧本，总库 \(total) 部）。"
        )
    }

    public static func resetExternalScenarios() {
        externalScenariosLock.lock()
        externalScenarioOverrides.removeAll()
        externalScenariosLock.unlock()
    }

    // MARK: - 2. 四部全新 M3 旗舰资料片历史剧本

    public static let expansionScenarios: [HistoricalScenario] = [
        rome218BCE,
        crusades1187,
        mingQing1644,
        europe1870,
    ]

    // 资料片剧本 1：第二次布匿战争（公元前 218 年 · 地中海与欧亚 · 10 国）
    private static let rome218BCE = HistoricalScenario(
        id: "rome_218bce",
        title: "第二次布匿战争",
        subtitle: "汉尼拔翻越阿尔卑斯 · 地中海争霸",
        region: .mediterranean,
        year: -218,
        startMonth: 5,
        startDay: 1,
        eraName: "罗马执政官纪元前218年",
        description: "公元前218年，迦太基统帅汉尼拔率步骑战象跨越伊比利亚与阿尔卑斯雪岭直插意大利腹地；罗马共和国凭借顽强元老院与公民军团誓死抵抗，马其顿、塞琉古与托勒密埃及三大希腊化帝国虎视东地中海。",
        author: "列国纪 M3 资料片",
        isOfficial: true,
        provinceCount: 240,
        nations: [
            HistoricalNationSpec(
                id: "rome", name: "罗马共和国", shortName: "罗马", color: "#B83B2A",
                culture: "roman", religion: "grecoRoman", polity: "Republic", style: "parliamentary",
                capitalLon: 12.50, capitalLat: 41.90, capitalName: "罗马",
                anchors: [
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "卡普阿", weight: 1.3),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.2),
                    HistoricalAnchor(lon: 15.29, lat: 37.07, provinceName: "叙拉古", weight: 1.3),
                    HistoricalAnchor(lon: 17.24, lat: 40.47, provinceName: "塔兰托", weight: 1.1),
                    HistoricalAnchor(lon: 9.12, lat: 39.22, provinceName: "卡利亚里", weight: 1.0),
                ],
                rulerName: "普布利乌斯·西庇阿", rulerTitle: "执政官", rulerMilitary: 92, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 90
            ),
            HistoricalNationSpec(
                id: "carthage", name: "迦太基帝国", shortName: "迦太基", color: "#4D3D7A",
                culture: "arab", religion: "indigenous", polity: "Republic", style: "confederation",
                capitalLon: 10.32, capitalLat: 36.85, capitalName: "迦太基",
                anchors: [
                    HistoricalAnchor(lon: -0.99, lat: 37.60, provinceName: "新迦太基", weight: 1.4),
                    HistoricalAnchor(lon: -0.28, lat: 39.68, provinceName: "萨贡托", weight: 1.15),
                    HistoricalAnchor(lon: -4.78, lat: 37.89, provinceName: "科尔多瓦", weight: 1.1),
                    HistoricalAnchor(lon: -6.29, lat: 36.53, provinceName: "加的斯", weight: 1.2),
                    HistoricalAnchor(lon: 7.76, lat: 36.90, provinceName: "希波", weight: 1.1),
                    HistoricalAnchor(lon: 13.19, lat: 32.89, provinceName: "莱普提斯", weight: 1.0),
                ],
                rulerName: "汉尼拔·巴卡", rulerTitle: "大统帅", rulerMilitary: 98, rulerAdmin: 80, rulerDiplo: 85, rulerCharisma: 95
            ),
            HistoricalNationSpec(
                id: "macedon", name: "马其顿王国", shortName: "马其顿", color: "#3D6C94",
                culture: "greek", religion: "grecoRoman", polity: "Kingdom", style: "absolute",
                capitalLon: 22.52, capitalLat: 40.76, capitalName: "佩拉",
                anchors: [
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典", weight: 1.2),
                    HistoricalAnchor(lon: 22.94, lat: 40.64, provinceName: "帖撒罗尼迦", weight: 1.1),
                ],
                rulerName: "腓力五世", rulerTitle: "国王", rulerMilitary: 84, rulerAdmin: 76, rulerDiplo: 78, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "seleucid", name: "塞琉古帝国", shortName: "塞琉古", color: "#C89D3C",
                culture: "greek", religion: "grecoRoman", polity: "Empire", style: "empire",
                capitalLon: 36.16, capitalLat: 36.20, capitalName: "安条克",
                anchors: [
                    HistoricalAnchor(lon: 44.42, lat: 33.10, provinceName: "塞琉西亚", weight: 1.3),
                    HistoricalAnchor(lon: 36.28, lat: 33.51, provinceName: "大马士革", weight: 1.2),
                    HistoricalAnchor(lon: 38.79, lat: 37.16, provinceName: "埃德萨", weight: 1.0),
                ],
                rulerName: "安条克三世", rulerTitle: "大帝", rulerMilitary: 88, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 85
            ),
            HistoricalNationSpec(
                id: "ptolemy", name: "托勒密埃及", shortName: "埃及", color: "#2D7B68",
                culture: "greek", religion: "kemetic", polity: "Kingdom", style: "dynasty",
                capitalLon: 29.92, capitalLat: 31.20, capitalName: "亚历山大",
                anchors: [
                    HistoricalAnchor(lon: 31.24, lat: 30.04, provinceName: "孟菲斯", weight: 1.3),
                    HistoricalAnchor(lon: 35.21, lat: 31.77, provinceName: "耶路撒冷", weight: 1.1),
                    HistoricalAnchor(lon: 21.86, lat: 32.82, provinceName: "昔兰尼", weight: 1.0),
                ],
                rulerName: "托勒密四世", rulerTitle: "法老", rulerMilitary: 68, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 72
            ),
            HistoricalNationSpec(
                id: "gaul", name: "高卢诸部", shortName: "高卢", color: "#5C8344",
                culture: "french", religion: "indigenous", polity: "Tribal", style: "chiefdom",
                capitalLon: 3.10, capitalLat: 46.99, capitalName: "阿莱西亚",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "卢格杜努姆", weight: 1.2),
                    HistoricalAnchor(lon: 5.37, lat: 43.30, provinceName: "马赛", weight: 1.1),
                ],
                rulerName: "阿尼奥罗斯特斯", rulerTitle: "大酋长", rulerMilitary: 80, rulerAdmin: 60, rulerDiplo: 66, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "iberia", name: "伊比利亚诸部", shortName: "伊比利亚", color: "#B56F3C",
                culture: "spanish", religion: "indigenous", polity: "Tribal", style: "chiefdom",
                capitalLon: -3.70, capitalLat: 40.42, capitalName: "托莱多",
                anchors: [
                    HistoricalAnchor(lon: -0.88, lat: 41.65, provinceName: "萨拉戈萨", weight: 1.1),
                    HistoricalAnchor(lon: -9.14, lat: 38.72, provinceName: "里斯本", weight: 1.0),
                ],
                rulerName: "因迪比利斯", rulerTitle: "酋长", rulerMilitary: 78, rulerAdmin: 62, rulerDiplo: 65, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "numidia", name: "努米底亚王国", shortName: "努米底亚", color: "#B8984C",
                culture: "arab", religion: "indigenous", polity: "Kingdom", style: "chiefdom",
                capitalLon: 6.61, capitalLat: 36.37, capitalName: "锡尔塔",
                anchors: [
                    HistoricalAnchor(lon: -0.64, lat: 35.70, provinceName: "西加", weight: 1.1),
                ],
                rulerName: "马西尼萨", rulerTitle: "国王", rulerMilitary: 85, rulerAdmin: 72, rulerDiplo: 78, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "pergamon", name: "帕加马王国", shortName: "帕加马", color: "#9C5B7A",
                culture: "greek", religion: "grecoRoman", polity: "Kingdom", style: "principality",
                capitalLon: 27.18, capitalLat: 39.12, capitalName: "帕加马",
                anchors: [
                    HistoricalAnchor(lon: 27.14, lat: 38.42, provinceName: "士麦那", weight: 1.1),
                    HistoricalAnchor(lon: 29.00, lat: 41.01, provinceName: "拜占庭", weight: 1.1),
                ],
                rulerName: "阿塔罗斯一世", rulerTitle: "国王", rulerMilitary: 79, rulerAdmin: 84, rulerDiplo: 88, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "parthia", name: "帕提亚安息", shortName: "安息", color: "#7E4B6E",
                culture: "turkic", religion: "zoroastrian", polity: "Empire", style: "empire",
                capitalLon: 54.35, capitalLat: 36.17, capitalName: "赫卡托姆皮洛斯",
                anchors: [
                    HistoricalAnchor(lon: 51.39, lat: 35.69, provinceName: "拉格斯", weight: 1.2),
                ],
                rulerName: "阿尔萨息一世", rulerTitle: "万王之王", rulerMilitary: 84, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 80
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "carthage", defenderId: "rome", casusBelli: "萨贡托争端与布匿霸权之战"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "罗马—帕加马友邦", memberIds: ["rome", "pergamon"]),
        ],
        tags: ["古典", "地中海", "罗马", "迦太基", "M3资料片"],
        rebelMode: "historical",
        eraOverride: "antiquity"
    )

    // 资料片剧本 2：第三次十字军东征（公元 1187 年 · 地中海与欧亚 · 10 国）
    private static let crusades1187 = HistoricalScenario(
        id: "crusades_1187",
        title: "赫丁风云 · 十字军东征",
        subtitle: "1187年7月4日 · 赫丁会战与耶路撒冷的前途",
        region: .mediterranean,
        year: 1187,
        startMonth: 7,
        startDay: 4,
        eraName: "公元1187年 · 赫丁之役",
        description: "1187年夏，阿尤布苏丹萨拉丁和耶路撒冷王国的军队在加利利湖以西相遇。地中海另一岸，亨利二世仍在英格兰王位上，腓力二世统治法国。第三次十字军东征尚未开始。",
        author: "列国纪 M3 资料片",
        isOfficial: true,
        provinceCount: 240,
        nations: [
            HistoricalNationSpec(
                id: "ayyubid", name: "阿尤布王朝", shortName: "阿尤布", color: "#C69B2B",
                culture: "arab", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 31.24, capitalLat: 30.04, capitalName: "开罗",
                anchors: [
                    HistoricalAnchor(lon: 36.28, lat: 33.51, provinceName: "大马士革", weight: 1.4),
                    HistoricalAnchor(lon: 37.16, lat: 36.20, provinceName: "阿勒颇", weight: 1.2),
                    HistoricalAnchor(lon: 29.92, lat: 31.20, provinceName: "亚历山大", weight: 1.2),
                    HistoricalAnchor(lon: 43.13, lat: 36.34, provinceName: "摩苏尔", weight: 1.1),
                ],
                rulerName: "萨拉丁", rulerTitle: "苏丹", rulerMilitary: 95, rulerAdmin: 88, rulerDiplo: 92, rulerCharisma: 96
            ),
            HistoricalNationSpec(
                id: "jerusalem", name: "耶路撒冷王国", shortName: "耶路撒冷", color: "#D6C58E",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 35.21, capitalLat: 31.77, capitalName: "耶路撒冷",
                anchors: [
                    HistoricalAnchor(lon: 35.08, lat: 32.93, provinceName: "阿卡", weight: 1.3),
                    HistoricalAnchor(lon: 35.85, lat: 34.44, provinceName: "的黎波里", weight: 1.1),
                    HistoricalAnchor(lon: 36.16, lat: 36.20, provinceName: "安条克", weight: 1.1),
                ],
                rulerName: "居伊·德·吕西尼昂", rulerTitle: "国王", rulerMilitary: 68, rulerAdmin: 65, rulerDiplo: 72, rulerCharisma: 70
            ),
            HistoricalNationSpec(
                id: "byzantium", name: "拜占庭帝国", shortName: "拜占庭", color: "#7A3468",
                culture: "greek", religion: "orthodox", polity: "Empire", style: "empire",
                capitalLon: 28.98, capitalLat: 41.01, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 22.94, lat: 40.64, provinceName: "塞萨洛尼基", weight: 1.2),
                    HistoricalAnchor(lon: 29.72, lat: 40.43, provinceName: "尼西亚", weight: 1.1),
                    HistoricalAnchor(lon: 23.73, lat: 37.98, provinceName: "雅典", weight: 1.1),
                ],
                rulerName: "伊萨克二世", rulerTitle: "巴西琉斯", rulerMilitary: 72, rulerAdmin: 70, rulerDiplo: 78, rulerCharisma: 71
            ),
            HistoricalNationSpec(
                id: "rum", name: "罗姆苏丹国", shortName: "罗姆", color: "#35786E",
                culture: "turkic", religion: "islam", polity: "Kingdom", style: "sultanate",
                capitalLon: 32.48, capitalLat: 37.87, capitalName: "科尼亚",
                anchors: [
                    HistoricalAnchor(lon: 32.86, lat: 39.93, provinceName: "安卡拉", weight: 1.2),
                    HistoricalAnchor(lon: 37.02, lat: 39.75, provinceName: "锡瓦斯", weight: 1.1),
                ],
                rulerName: "基利杰阿尔斯兰二世", rulerTitle: "苏丹", rulerMilitary: 82, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 78
            ),
            HistoricalNationSpec(
                id: "hre", name: "神圣罗马帝国", shortName: "神罗", color: "#686258",
                culture: "german", religion: "catholic", polity: "Empire", style: "feudal",
                capitalLon: 11.08, capitalLat: 49.45, capitalName: "纽伦堡",
                anchors: [
                    HistoricalAnchor(lon: 16.37, lat: 48.21, provinceName: "维也纳", weight: 1.2),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.1),
                    HistoricalAnchor(lon: 14.44, lat: 50.08, provinceName: "布拉格", weight: 1.1),
                ],
                rulerName: "腓特烈·巴巴罗萨", rulerTitle: "罗马皇帝", rulerMilitary: 91, rulerAdmin: 85, rulerDiplo: 82, rulerCharisma: 92
            ),
            HistoricalNationSpec(
                id: "france_crusade", name: "法兰西王国", shortName: "法兰西", color: "#345C96",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.2),
                    HistoricalAnchor(lon: 5.37, lat: 43.30, provinceName: "马赛", weight: 1.1),
                ],
                rulerName: "腓力二世·奥古斯都", rulerTitle: "国王", rulerMilitary: 86, rulerAdmin: 90, rulerDiplo: 88, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "england_crusade", name: "英格兰王国", shortName: "英格兰", color: "#A83226",
                culture: "english", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -0.58, lat: 44.84, provinceName: "波尔多", weight: 1.2),
                ],
                rulerName: "亨利二世", rulerTitle: "国王", rulerMilitary: 86, rulerAdmin: 88, rulerDiplo: 84, rulerCharisma: 84,
                headOfGovernment: "理查（阿基坦公爵）", headOfGovernmentTitle: "王储统帅"
            ),
            HistoricalNationSpec(
                id: "venice", name: "威尼斯共和国", shortName: "威尼斯", color: "#3D8A9C",
                culture: "italian", religion: "catholic", polity: "Republic", style: "parliamentary",
                capitalLon: 12.32, capitalLat: 45.44, capitalName: "威尼斯",
                anchors: [
                    HistoricalAnchor(lon: 12.50, lat: 41.90, provinceName: "罗马", weight: 1.1),
                    HistoricalAnchor(lon: 15.23, lat: 44.12, provinceName: "扎拉", weight: 1.0),
                ],
                rulerName: "奥里奥·马斯特罗皮耶罗", rulerTitle: "总督", rulerMilitary: 76, rulerAdmin: 88, rulerDiplo: 90, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "sicily", name: "西西里王国", shortName: "西西里", color: "#C46E3D",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 13.36, capitalLat: 38.12, capitalName: "巴勒莫",
                anchors: [
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.2),
                ],
                rulerName: "威廉二世", rulerTitle: "国王", rulerMilitary: 76, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 77
            ),
            HistoricalNationSpec(
                id: "hungary_1187", name: "匈牙利王国", shortName: "匈牙利", color: "#587D4B",
                culture: "hungarian", religion: "catholic", polity: "Kingdom", style: "feudal",
                capitalLon: 19.04, capitalLat: 47.50, capitalName: "布达",
                anchors: [
                    HistoricalAnchor(lon: 15.98, lat: 45.81, provinceName: "萨格勒布", weight: 1.1),
                ],
                rulerName: "贝拉三世", rulerTitle: "国王", rulerMilitary: 80, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 80
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "ayyubid", defenderId: "jerusalem", casusBelli: "赫丁之战与圣城光复"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "十字军东征同盟", memberIds: ["jerusalem", "england_crusade", "france_crusade"]),
        ],
        tags: ["中古", "地中海", "十字军", "萨拉丁", "M3资料片"],
        rebelMode: "historical",
        eraOverride: "medieval"
    )

    // 资料片剧本 3：甲申鼎革 · 明清易代（公元 1644 年 · 中国全图 · 9 国）
    private static let mingQing1644 = HistoricalScenario(
        id: "ming_qing_1644",
        title: "甲申鼎革 · 明清易代",
        subtitle: "山海关决战 · 江南江防 · 逐鹿神州",
        region: .china,
        year: 1644,
        startMonth: 5,
        startDay: 20,
        eraName: "明崇祯十七年五月 · 清顺治元年",
        description: "公元1644年5月，大顺军破燕京、崇祯帝殉国未满一月，山海关风云突变。摄政王多尔衮率八旗铁骑虎视关内，李自成坐镇京畿与关中，福王朱由崧监国南京筹建弘光朝廷，张献忠据巴蜀，漠西准噶尔与奉明正朔的东南郑氏水师各成一极。",
        author: "列国纪 M3 资料片",
        isOfficial: true,
        provinceCount: 280,
        nations: [
            HistoricalNationSpec(
                id: "qing", name: "大清帝国", shortName: "大清", color: "#C89B2E",
                culture: "mongol", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 123.43, capitalLat: 41.80, capitalName: "盛京",
                anchors: [
                    HistoricalAnchor(lon: 119.75, lat: 40.00, provinceName: "山海关", weight: 1.4),
                    HistoricalAnchor(lon: 121.13, lat: 41.11, provinceName: "锦州", weight: 1.3),
                    HistoricalAnchor(lon: 126.55, lat: 43.84, provinceName: "吉林", weight: 1.2),
                    HistoricalAnchor(lon: 129.47, lat: 44.58, provinceName: "宁古塔", weight: 1.0),
                ],
                rulerName: "爱新觉罗·多尔衮", rulerTitle: "摄政王", rulerMilitary: 94, rulerAdmin: 88, rulerDiplo: 86, rulerCharisma: 89
            ),
            HistoricalNationSpec(
                id: "dashun", name: "大顺", shortName: "大顺", color: "#A8522E",
                culture: "chinese", religion: "chineseFolk", polity: "Empire", style: "dynasty",
                capitalLon: 116.40, capitalLat: 39.90, capitalName: "北京",
                anchors: [
                    HistoricalAnchor(lon: 108.94, lat: 34.26, provinceName: "西安", weight: 1.4),
                    HistoricalAnchor(lon: 112.55, lat: 37.87, provinceName: "太原", weight: 1.3),
                    HistoricalAnchor(lon: 114.35, lat: 34.79, provinceName: "开封", weight: 1.2),
                    HistoricalAnchor(lon: 112.12, lat: 32.01, provinceName: "襄阳", weight: 1.1),
                ],
                rulerName: "李自成", rulerTitle: "永昌帝", rulerMilitary: 88, rulerAdmin: 70, rulerDiplo: 66, rulerCharisma: 86
            ),
            HistoricalNationSpec(
                id: "nanming", name: "南明", shortName: "南明", color: "#B5382B",
                culture: "chinese", religion: "confucian", polity: "Empire", style: "dynasty",
                capitalLon: 118.78, capitalLat: 32.06, capitalName: "南京",
                anchors: [
                    HistoricalAnchor(lon: 119.41, lat: 32.39, provinceName: "扬州", weight: 1.3),
                    HistoricalAnchor(lon: 120.15, lat: 30.27, provinceName: "杭州", weight: 1.3),
                    HistoricalAnchor(lon: 114.30, lat: 30.59, provinceName: "武昌", weight: 1.3),
                    HistoricalAnchor(lon: 113.26, lat: 23.13, provinceName: "广州", weight: 1.2),
                    HistoricalAnchor(lon: 115.86, lat: 28.68, provinceName: "南昌", weight: 1.2),
                    HistoricalAnchor(lon: 102.71, lat: 25.04, provinceName: "昆明", weight: 1.1),
                ],
                rulerName: "朱由崧", rulerTitle: "弘光帝", rulerMilitary: 62, rulerAdmin: 64, rulerDiplo: 68, rulerCharisma: 70
            ),
            HistoricalNationSpec(
                id: "daxi", name: "大西", shortName: "大西", color: "#6E5287",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "dynasty",
                capitalLon: 104.07, capitalLat: 30.67, capitalName: "成都",
                anchors: [
                    HistoricalAnchor(lon: 106.55, lat: 29.56, provinceName: "重庆", weight: 1.3),
                    HistoricalAnchor(lon: 106.08, lat: 30.80, provinceName: "保宁", weight: 1.1),
                ],
                rulerName: "张献忠", rulerTitle: "大西王", rulerMilitary: 84, rulerAdmin: 58, rulerDiplo: 55, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "zheng_fleet", name: "闽海郑氏", shortName: "郑氏", color: "#2D6F7D",
                culture: "chinese", religion: "chineseFolk", polity: "Kingdom", style: "warlord",
                capitalLon: 118.09, capitalLat: 24.48, capitalName: "厦门",
                anchors: [
                    HistoricalAnchor(lon: 119.30, lat: 26.07, provinceName: "福州", weight: 1.3),
                    HistoricalAnchor(lon: 120.20, lat: 23.00, provinceName: "台南", weight: 1.2),
                ],
                rulerName: "郑芝龙", rulerTitle: "南安伯", rulerMilitary: 86, rulerAdmin: 84, rulerDiplo: 82, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "dzungar", name: "准噶尔汗国", shortName: "准噶尔", color: "#4D6D8C",
                culture: "mongol", religion: "tantric", polity: "Kingdom", style: "khanate",
                capitalLon: 81.32, capitalLat: 43.92, capitalName: "伊犁",
                anchors: [
                    HistoricalAnchor(lon: 87.62, lat: 43.82, provinceName: "迪化", weight: 1.2),
                    HistoricalAnchor(lon: 75.99, lat: 39.47, provinceName: "喀什", weight: 1.1),
                ],
                rulerName: "巴图尔浑台吉", rulerTitle: "浑台吉", rulerMilitary: 86, rulerAdmin: 76, rulerDiplo: 74, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "khoshut", name: "和硕特汗国", shortName: "和硕特", color: "#8C6545",
                culture: "tibetan", religion: "tantric", polity: "Kingdom", style: "lamaism",
                capitalLon: 91.13, capitalLat: 29.65, capitalName: "拉萨",
                anchors: [
                    HistoricalAnchor(lon: 101.78, lat: 36.62, provinceName: "西宁", weight: 1.2),
                ],
                rulerName: "固始汗", rulerTitle: "护法汗", rulerMilitary: 84, rulerAdmin: 74, rulerDiplo: 76, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "khalkha", name: "喀尔喀蒙古", shortName: "喀尔喀", color: "#6D834E",
                culture: "mongol", religion: "tantric", polity: "Tribal", style: "khanate",
                capitalLon: 106.91, capitalLat: 47.92, capitalName: "库伦",
                anchors: [
                    HistoricalAnchor(lon: 102.83, lat: 47.20, provinceName: "哈拉和林", weight: 1.1),
                ],
                rulerName: "土谢图汗", rulerTitle: "大汗", rulerMilitary: 78, rulerAdmin: 70, rulerDiplo: 72, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "joseon", name: "朝鲜王国", shortName: "朝鲜", color: "#4D7E69",
                culture: "korean", religion: "confucian", polity: "Kingdom", style: "dynasty",
                capitalLon: 126.98, capitalLat: 37.57, capitalName: "汉城",
                anchors: [
                    HistoricalAnchor(lon: 125.76, lat: 39.03, provinceName: "平壤", weight: 1.2),
                    HistoricalAnchor(lon: 129.07, lat: 35.18, provinceName: "釜山", weight: 1.1),
                ],
                rulerName: "朝鲜仁祖", rulerTitle: "国王", rulerMilitary: 68, rulerAdmin: 74, rulerDiplo: 72, rulerCharisma: 70
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "qing", defenderId: "dashun", casusBelli: "山海关大战与入主中原"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "南明—郑氏抗清同盟", memberIds: ["nanming", "zheng_fleet"]),
        ],
        openingVassals: [
            HistoricalVassalSpec(overlordId: "qing", vassalId: "joseon", tributeRate: 0.12),
            HistoricalVassalSpec(overlordId: "nanming", vassalId: "zheng_fleet", tributeRate: 0.10),
        ],
        tags: ["明清", "中国", "火药时代", "甲申之变", "M3资料片"],
        rebelMode: "historical",
        eraOverride: "gunpowder"
    )

    // 资料片剧本 4：普法战争与德意志统一（公元 1870 年 · 欧洲全图 · 14 国）
    private static let europe1870 = HistoricalScenario(
        id: "europe_1870",
        title: "铁血宰相 · 普法战争",
        subtitle: "色当决战 · 镜厅加冕 · 德意志统一",
        region: .europe,
        year: 1870,
        startMonth: 7,
        startDay: 19,
        eraName: "公元1870年 · 埃姆斯密电",
        description: "公元1870年夏，埃姆斯密电引爆普法战争。俾斯麦与老毛奇统率北德意志联邦及南德诸邦以铁路总动员与后装克虏伯大炮直指阿尔萨斯—洛林；法兰西第二帝国孤注一掷，英俄奥意四大列强冷眼旁观欧陆新霸主诞生。",
        author: "列国纪 M3 资料片",
        isOfficial: true,
        provinceCount: 300,
        nations: [
            HistoricalNationSpec(
                id: "prussia_1870", name: "北德意志联邦", shortName: "北德", color: "#4E5B69",
                culture: "german", religion: "protestant", polity: "Empire", style: "constitutional",
                capitalLon: 13.40, capitalLat: 52.52, capitalName: "柏林",
                anchors: [
                    HistoricalAnchor(lon: 6.96, lat: 50.94, provinceName: "科隆", weight: 1.3),
                    HistoricalAnchor(lon: 9.99, lat: 53.55, provinceName: "汉堡", weight: 1.2),
                    HistoricalAnchor(lon: 20.51, lat: 54.71, provinceName: "柯尼斯堡", weight: 1.2),
                    HistoricalAnchor(lon: 8.68, lat: 50.11, provinceName: "法兰克福", weight: 1.2),
                ],
                rulerName: "威廉一世", rulerTitle: "普鲁士国王", rulerMilitary: 88, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 88,
                headOfGovernment: "奥托·冯·俾斯麦", headOfGovernmentTitle: "联邦宰相"
            ),
            HistoricalNationSpec(
                id: "bavaria_1870", name: "巴伐利亚王国", shortName: "巴伐利亚", color: "#4B86B4",
                culture: "german", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 11.58, capitalLat: 48.14, capitalName: "慕尼黑",
                anchors: [
                    HistoricalAnchor(lon: 9.18, lat: 48.78, provinceName: "斯图加特", weight: 1.2),
                ],
                rulerName: "路德维希二世", rulerTitle: "国王", rulerMilitary: 76, rulerAdmin: 78, rulerDiplo: 75, rulerCharisma: 80
            ),
            HistoricalNationSpec(
                id: "france_1870", name: "法兰西第二帝国", shortName: "法兰西", color: "#32589C",
                culture: "french", religion: "catholic", polity: "Empire", style: "empire",
                capitalLon: 2.35, capitalLat: 48.86, capitalName: "巴黎",
                anchors: [
                    HistoricalAnchor(lon: 6.18, lat: 49.12, provinceName: "梅斯", weight: 1.4),
                    HistoricalAnchor(lon: 7.75, lat: 48.57, provinceName: "斯特拉斯堡", weight: 1.3),
                    HistoricalAnchor(lon: 4.83, lat: 45.76, provinceName: "里昂", weight: 1.2),
                    HistoricalAnchor(lon: 5.37, lat: 43.30, provinceName: "马赛", weight: 1.2),
                ],
                rulerName: "拿破仑三世", rulerTitle: "皇帝", rulerMilitary: 74, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 78
            ),
            HistoricalNationSpec(
                id: "uk_1870", name: "大英帝国", shortName: "英国", color: "#B8433E",
                culture: "english", religion: "protestant", polity: "Kingdom", style: "parliamentary",
                capitalLon: -0.13, capitalLat: 51.51, capitalName: "伦敦",
                anchors: [
                    HistoricalAnchor(lon: -2.24, lat: 53.48, provinceName: "曼彻斯特", weight: 1.2),
                    HistoricalAnchor(lon: -3.19, lat: 55.95, provinceName: "爱丁堡", weight: 1.1),
                    HistoricalAnchor(lon: -6.26, lat: 53.35, provinceName: "都柏林", weight: 1.1),
                ],
                rulerName: "维多利亚女王", rulerTitle: "女王", rulerMilitary: 84, rulerAdmin: 92, rulerDiplo: 94, rulerCharisma: 90
            ),
            HistoricalNationSpec(
                id: "austria_1870", name: "奥匈帝国", shortName: "奥匈", color: "#C9A55A",
                culture: "german", religion: "catholic", polity: "Empire", style: "dualMonarchy",
                capitalLon: 16.37, capitalLat: 48.21, capitalName: "维也纳",
                anchors: [
                    HistoricalAnchor(lon: 19.04, lat: 47.50, provinceName: "布达佩斯", weight: 1.3),
                    HistoricalAnchor(lon: 14.44, lat: 50.08, provinceName: "布拉格", weight: 1.2),
                ],
                rulerName: "弗朗茨·约瑟夫一世", rulerTitle: "皇帝", rulerMilitary: 78, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 82
            ),
            HistoricalNationSpec(
                id: "russia_1870", name: "俄罗斯帝国", shortName: "沙俄", color: "#396A47",
                culture: "slavic", religion: "orthodox", polity: "Empire", style: "tsardom",
                capitalLon: 30.31, capitalLat: 59.93, capitalName: "圣彼得堡",
                anchors: [
                    HistoricalAnchor(lon: 37.62, lat: 55.75, provinceName: "莫斯科", weight: 1.45),
                    HistoricalAnchor(lon: 21.01, lat: 52.23, provinceName: "华沙", weight: 1.3),
                    HistoricalAnchor(lon: 30.52, lat: 50.45, provinceName: "基辅", weight: 1.3),
                    HistoricalAnchor(lon: 30.73, lat: 46.48, provinceName: "敖德萨", weight: 1.25),
                    HistoricalAnchor(lon: 24.94, lat: 60.17, provinceName: "赫尔辛基", weight: 1.15),
                ],
                rulerName: "亚历山大二世", rulerTitle: "沙皇", rulerMilitary: 82, rulerAdmin: 86, rulerDiplo: 84, rulerCharisma: 83
            ),
            HistoricalNationSpec(
                id: "italy_1870", name: "意大利王国", shortName: "意大利", color: "#5D9256",
                culture: "italian", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 11.25, capitalLat: 43.77, capitalName: "佛罗伦萨",
                anchors: [
                    HistoricalAnchor(lon: 12.50, lat: 41.90, provinceName: "罗马", weight: 1.3),
                    HistoricalAnchor(lon: 9.19, lat: 45.46, provinceName: "米兰", weight: 1.2),
                    HistoricalAnchor(lon: 14.27, lat: 40.85, provinceName: "那不勒斯", weight: 1.2),
                ],
                rulerName: "维托里奥·埃马努埃莱二世", rulerTitle: "国王", rulerMilitary: 78, rulerAdmin: 80, rulerDiplo: 82, rulerCharisma: 84
            ),
            HistoricalNationSpec(
                id: "ottoman_1870", name: "奥斯曼帝国", shortName: "奥斯曼", color: "#3A7E6B",
                culture: "turkic", religion: "islam", polity: "Empire", style: "sultanate",
                capitalLon: 28.98, capitalLat: 41.01, capitalName: "君士坦丁堡",
                anchors: [
                    HistoricalAnchor(lon: 23.32, lat: 42.70, provinceName: "索非亚", weight: 1.1),
                    HistoricalAnchor(lon: 26.10, lat: 44.43, provinceName: "布加勒斯特", weight: 1.1),
                ],
                rulerName: "阿卜杜勒-阿齐兹一世", rulerTitle: "苏丹", rulerMilitary: 72, rulerAdmin: 68, rulerDiplo: 72, rulerCharisma: 70
            ),
            HistoricalNationSpec(
                id: "spain_1870", name: "西班牙王国", shortName: "西班牙", color: "#C68B3C",
                culture: "spanish", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: -3.70, capitalLat: 40.42, capitalName: "马德里",
                anchors: [
                    HistoricalAnchor(lon: 2.17, lat: 41.39, provinceName: "巴塞罗那", weight: 1.2),
                ],
                rulerName: "胡安·普里姆", rulerTitle: "摄政宰相", rulerMilitary: 76, rulerAdmin: 72, rulerDiplo: 74, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "belgium_1870", name: "比利时王国", shortName: "比利时", color: "#B89A42",
                culture: "french", religion: "catholic", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.35, capitalLat: 50.85, capitalName: "布鲁塞尔",
                anchors: [],
                rulerName: "利奥波德二世", rulerTitle: "国王", rulerMilitary: 68, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 72
            ),
            HistoricalNationSpec(
                id: "netherlands_1870", name: "荷兰王国", shortName: "荷兰", color: "#C97538",
                culture: "dutch", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 4.90, capitalLat: 52.37, capitalName: "阿姆斯特丹",
                anchors: [],
                rulerName: "威廉三世", rulerTitle: "国王", rulerMilitary: 70, rulerAdmin: 82, rulerDiplo: 80, rulerCharisma: 74
            ),
            HistoricalNationSpec(
                id: "switzerland_1870", name: "瑞士联邦", shortName: "瑞士", color: "#A84A44",
                culture: "german", religion: "protestant", polity: "Federation", style: "federal",
                capitalLon: 7.45, capitalLat: 46.95, capitalName: "伯尔尼",
                anchors: [],
                rulerName: "雅各布·杜布斯", rulerTitle: "联邦主席", rulerMilitary: 72, rulerAdmin: 86, rulerDiplo: 88, rulerCharisma: 76
            ),
            HistoricalNationSpec(
                id: "sweden_1870", name: "瑞典-挪威联合王国", shortName: "瑞典", color: "#416B8E",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "union",
                capitalLon: 18.07, capitalLat: 59.33, capitalName: "斯德哥尔摩",
                anchors: [
                    HistoricalAnchor(lon: 10.75, lat: 59.91, provinceName: "克里斯蒂安尼亚", weight: 1.1),
                ],
                rulerName: "卡尔十五世", rulerTitle: "国王", rulerMilitary: 74, rulerAdmin: 80, rulerDiplo: 78, rulerCharisma: 78
            ),
            HistoricalNationSpec(
                id: "denmark_1870", name: "丹麦王国", shortName: "丹麦", color: "#A65353",
                culture: "norse", religion: "protestant", polity: "Kingdom", style: "constitutional",
                capitalLon: 12.56553, capitalLat: 55.67594, capitalName: "哥本哈根",
                anchors: [],
                rulerName: "克里斯蒂安九世", rulerTitle: "国王", rulerMilitary: 70, rulerAdmin: 78, rulerDiplo: 82, rulerCharisma: 76
            ),
        ],
        openingWars: [
            HistoricalWarSpec(attackerId: "france_1870", defenderId: "prussia_1870", casusBelli: "埃姆斯密电与莱茵霸权争夺"),
            HistoricalWarSpec(attackerId: "france_1870", defenderId: "bavaria_1870", casusBelli: "南德诸邦履行攻守同盟"),
        ],
        openingAlliances: [
            HistoricalAllianceSpec(name: "全德攻守同盟", memberIds: ["prussia_1870", "bavaria_1870"]),
        ],
        tags: ["近代", "欧洲", "普法战争", "工业铁路", "M3资料片"],
        rebelMode: "historical",
        eraOverride: "ww1"
    )

    // MARK: - 3. 四部 M3 资料片剧本专属 24 条战局实控与因果链事件

    public static let expansionScenarioEvents: [HistoricalEvents.EventSpec] = [
        // --- 第二次布匿战争（6 条）---
        HistoricalEvents.EventSpec(
            id: "punic_alps_crossing_218bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -218, triggerMonth: 10, minDay: 12,
            title: "汉尼拔翻越阿尔卑斯",
            headline: "迦太基战象奇兵天降波河平原，意大利北疆震动",
            dateLabel: "公元前218年秋",
            body: "汉尼拔率三万精锐步骑与战象顶风冒雪越过阿尔卑斯险隘，直插高卢山南与波河流域。元老院紧急召回西庇阿军团，罗马迎来建城以来最严峻外患。",
            effectSummary: "迦太基获奇袭机动与士气激励；罗马紧急动员守军",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "carthage", targetSpecId: "rome",
            choices: [
                HistoricalEvents.Choice(title: "星夜南下奇袭罗马", subtitle: "史实 · 强化闪电机动", isHistorical: true, effectCode: "buff:carthage:90:18:16:汉尼拔越岭奇袭|morale:carthage:12"),
                HistoricalEvents.Choice(title: "稳固高卢后勤再图南进", subtitle: "稳健 · 补充军费与兵源", isHistorical: false, effectCode: "gold:carthage:600|manpower:carthage:20000"),
            ],
            conditions: [.atWar("carthage", "rome")]
        ),
        HistoricalEvents.EventSpec(
            id: "punic_cannae_encirclement_216bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -216, triggerMonth: 8, minDay: 90,
            title: "坎尼双翼合围",
            headline: "人类战争史经典钳形歼灭战震动地中海",
            dateLabel: "公元前216年8月",
            body: "迦太基大军在意大利南部依托新月阵型与优势骑兵实现经典双翼合围。若迦太基已实质攻入罗马腹地，费边拖延战略与元老院誓死不和的意志将决定战局走向。",
            effectSummary: "迦太基战力大振；罗马激发全民筑垒抵抗精神",
            illustration: "scroll_changping_260bce",
            actorSpecId: "carthage", targetSpecId: "rome",
            choices: [
                HistoricalEvents.Choice(title: "席卷意大利南部城邦", subtitle: "史实 · 动摇罗马同盟体系", isHistorical: true, effectCode: "buff:carthage:120:22:12:坎尼威震欧陆|spirit:rome:spirit_fortress_homeland:180"),
                HistoricalEvents.Choice(title: "直扑罗马城下决战", subtitle: "豪赌 · 破釜沉舟强攻都城", isHistorical: false, effectCode: "assault_city:carthage:rome:罗马|morale:carthage:15"),
            ],
            requiresEvent: "punic_alps_crossing_218bce",
            conditions: [.atWar("carthage", "rome"), .anyOf([.occupiedRatio(attackerSpec: "carthage", victimSpec: "rome", minRatio: 0.15), .armyNearCity(specId: "carthage", keywords: ["罗马", "卡普阿", "塔兰托"], maxHops: 2)])]
        ),
        HistoricalEvents.EventSpec(
            id: "punic_macedon_pact_215bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -215, triggerMonth: 5, minDay: 140,
            title: "腓力五世—汉尼拔密约",
            headline: "马其顿王室遣使西结迦太基，东地中海战火燃起",
            dateLabel: "公元前215年夏",
            body: "马其顿国王腓力五世见罗马深陷意大利苦战，派使臣与汉尼拔缔结攻守密约，企图趁机驱逐罗马在伊利里亚与希腊的势力。",
            effectSummary: "马其顿可选择结盟迦太基对罗马宣战，或保持观望",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "macedon", targetSpecId: "rome",
            choices: [
                HistoricalEvents.Choice(title: "缔结密约夹击罗马", subtitle: "史实 · 第一次马其顿战争", isHistorical: true, effectCode: "ally:macedon:carthage|war:macedon:rome"),
                HistoricalEvents.Choice(title: "专心经略希腊诸邦", subtitle: "架空 · 暂避罗马锋芒", isHistorical: false, effectCode: "gold:macedon:500|stability:macedon:8"),
            ],
            requiresEvent: "punic_alps_crossing_218bce",
            conditions: [.nationAlive("macedon"), .atWar("carthage", "rome")]
        ),
        HistoricalEvents.EventSpec(
            id: "punic_scipio_iberia_209bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -209, triggerMonth: 4, minDay: 240,
            title: "小西庇阿奇袭新迦太基",
            headline: "罗马青年统帅远征伊比利亚，斩断汉尼拔后勤银矿命脉",
            dateLabel: "公元前209年春",
            body: "年轻的普布利乌斯·西庇阿越海登陆伊比利亚，趁涨落潮奇袭迦太基银库与军械重镇新迦太基，迫使巴卡家族陷入两线奔命。",
            effectSummary: "罗马远征军气势如虹并获得重金补给",
            illustration: "scroll_normandy_1944",
            actorSpecId: "rome", targetSpecId: "carthage",
            choices: [
                HistoricalEvents.Choice(title: "奇袭伊比利亚断敌粮道", subtitle: "史实 · 罗马反客为主", isHistorical: true, effectCode: "buff:rome:120:20:14:西庇阿远征铁军|gold:rome:700"),
                HistoricalEvents.Choice(title: "抽调重兵固守意大利本土", subtitle: "保守 · 强化本土防御", isHistorical: false, effectCode: "fortify:rome:3|manpower:rome:25000"),
            ],
            conditions: [.atWar("rome", "carthage")]
        ),
        HistoricalEvents.EventSpec(
            id: "punic_zama_showdown_202bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -202, triggerMonth: 10, minDay: 360,
            title: "扎马平原终局决战",
            headline: "罗马军团跨海登陆北非，西庇阿与汉尼拔展开宿命对决",
            dateLabel: "公元前202年秋",
            body: "罗马携手努米底亚骑兵跨海直逼迦太基城下，元老院下令召回汉尼拔回援本土。扎马一战的胜负将永久决定谁是地中海唯一霸主。",
            effectSummary: "罗马与努米底亚协同作战，士气与攻城效率大幅提升",
            illustration: "scroll_el_alamein_1942",
            actorSpecId: "rome", targetSpecId: "carthage",
            choices: [
                HistoricalEvents.Choice(title: "联手努米底亚决战北非", subtitle: "史实 · 彻底击溃迦太基", isHistorical: true, effectCode: "ally:rome:numidia|buff:rome:150:24:16:非洲征服者"),
                HistoricalEvents.Choice(title: "迫签苛刻停战赔款条约", subtitle: "外交 · 巨额赔款休兵", isHistorical: false, effectCode: "peace:rome:carthage|gold:rome:1200"),
            ],
            requiresEvent: "punic_scipio_iberia_209bce",
            conditions: [.atWar("rome", "carthage"), .anyOf([.occupiedRatio(attackerSpec: "rome", victimSpec: "carthage", minRatio: 0.20), .armyNearCity(specId: "rome", keywords: ["迦太基", "新迦太基", "希波"], maxHops: 2)])]
        ),
        HistoricalEvents.EventSpec(
            id: "punic_antiochus_east_205bce",
            scenarioIds: ["rome_218bce"],
            triggerYear: -205, triggerMonth: 6, minDay: 280,
            title: "安条克大帝东征归来",
            headline: "塞琉古帝国重整叙利亚与两河，觊觎托勒密埃及柯里叙利亚",
            dateLabel: "公元前205年夏",
            body: "安条克三世平定东方诸省携大胜威势返抵安条克，趁托勒密朝廷虚弱集结重兵南窥大马士革与耶路撒冷。",
            effectSummary: "塞琉古可对托勒密埃及宣战争夺东地中海门户",
            illustration: "scroll_guandu_200",
            actorSpecId: "seleucid", targetSpecId: "ptolemy",
            choices: [
                HistoricalEvents.Choice(title: "挥师南下争夺柯里叙利亚", subtitle: "史实 · 第五次叙利亚战争", isHistorical: true, effectCode: "war:seleucid:ptolemy|buff:seleucid:100:16:10:安条克大帝威势"),
                HistoricalEvents.Choice(title: "休养生息整顿巴比伦财赋", subtitle: "内政 · 充盈国库与稳定", isHistorical: false, effectCode: "gold:seleucid:900|stability:seleucid:10"),
            ],
            conditions: [.nationAlive("seleucid"), .nationAlive("ptolemy")]
        ),

        // --- 第三次十字军东征（6 条）---
        HistoricalEvents.EventSpec(
            id: "crusade_jerusalem_liberation_1187",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1187, triggerMonth: 10, minDay: 20,
            title: "耶路撒冷的归属",
            headline: "萨拉丁与守城一方的交涉牵动各地局势",
            dateLabel: "1187年10月2日",
            body: "史实上，赫丁一役后萨拉丁围攻耶路撒冷，守城一方于十月二日交城。消息传到欧洲后，教廷号召东征。本局的城市归属仍看实际战况，欧洲各国是否出兵将另行决定。",
            effectSummary: "阿尤布一方可安抚居民、恢复秩序，或继续沿海行动。",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "ayyubid", targetSpecId: "jerusalem",
            choices: [
                HistoricalEvents.Choice(title: "仁义治城招抚黎民", subtitle: "史实 · 威望稳定双增", isHistorical: true, effectCode: "stability:ayyubid:12|morale:ayyubid:15|gold:ayyubid:600"),
                HistoricalEvents.Choice(title: "乘胜追击肃清沿海堡垒", subtitle: "激进 · 强攻阿卡与的黎波里", isHistorical: false, effectCode: "buff:ayyubid:110:20:14:赫丁大胜余威"),
            ],
            conditions: [.anyOf([.controlsCity(specId: "ayyubid", keywords: ["耶路撒冷"], minMatches: 1), .occupiedRatio(attackerSpec: "ayyubid", victimSpec: "jerusalem", minRatio: 0.45)])],
            maxYear: 1187, triggerDay: 2
        ),
        HistoricalEvents.EventSpec(
            id: "crusade_barbarossa_march_1189",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1189, triggerMonth: 5, minDay: 75,
            title: "红胡子巴巴罗萨陆路东征",
            headline: "神圣罗马皇帝亲率十万德意志铁骑取道巴尔干与安纳托利亚",
            dateLabel: "1189年5月",
            body: "年逾花甲的腓特烈·巴巴罗萨统率帝国诸侯陆路东进，穿过匈牙利与拜占庭直逼罗姆苏丹国，令穆斯林世界大为震动。",
            effectSummary: "神圣罗马帝国加入十字军战线并对阿尤布宣战",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "hre", targetSpecId: "ayyubid",
            choices: [
                HistoricalEvents.Choice(title: "率领帝国重骑强渡小亚细亚", subtitle: "史实 · 参战东征", isHistorical: true, effectCode: "war:hre:ayyubid|buff:hre:120:18:12:红胡子帝国铁骑"),
                HistoricalEvents.Choice(title: "先稳固德意皇权暂缓远征", subtitle: "架空 · 专攻欧陆内政", isHistorical: false, effectCode: "gold:hre:800|stability:hre:10"),
            ],
            conditions: [.nationAlive("hre"), .nationAlive("ayyubid")]
        ),
        HistoricalEvents.EventSpec(
            id: "crusade_siege_of_acre_1191",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1191, triggerMonth: 6, minDay: 140,
            title: "理查一世抵达阿卡",
            headline: "围城仍在继续，理查一世率军抵达海岸",
            dateLabel: "1191年6月8日",
            body: "阿卡围城始于1189年。法王腓力二世已于1191年四月抵达，英王理查一世于六月八日赶到。史实上，守军到七月十二日才投降。",
            effectSummary: "英军可参与围城，或转往埃及沿海。",
            illustration: "scroll_normandy_1944",
            actorSpecId: "england_crusade", targetSpecId: "ayyubid",
            choices: [
                HistoricalEvents.Choice(title: "狮心王亲率骑士猛攻阿卡", subtitle: "史实 · 强攻黎凡特海港", isHistorical: true, effectCode: "war:england_crusade:ayyubid|assault_city:england_crusade:ayyubid:阿卡|buff:england_crusade:110:22:14:狮心王锐锋"),
                HistoricalEvents.Choice(title: "以舰队封锁亚历山大港", subtitle: "海权 · 打击埃及财源", isHistorical: false, effectCode: "war:england_crusade:ayyubid|gold:england_crusade:600"),
            ],
            requiresEvent: "v3879_crusade_richard_coronation_1189",
            requireAtWar: ("england_crusade", "ayyubid"),
            conditions: [.nationAlive("england_crusade"), .nationAlive("ayyubid")],
            maxYear: 1191, triggerDay: 8, requiresHistoricalChoice: true
        ),
        HistoricalEvents.EventSpec(
            id: "crusade_venice_maritime_1190",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1190, triggerMonth: 3, minDay: 110,
            title: "威尼斯地中海转运商贸",
            headline: "亚得里亚海共和国独占十字军海运与东方香料航路",
            dateLabel: "1190年春",
            body: "随着欧陆十字军大批雇船东渡，威尼斯总督丹多洛借机扩建阿森纳船厂，赚取巨额运费并觊觎拜占庭在爱琴海的商权。",
            effectSummary: "威尼斯国库暴增并强化海军实力",
            illustration: "scroll_jutland_1916",
            actorSpecId: "venice", targetSpecId: "byzantium",
            choices: [
                HistoricalEvents.Choice(title: "承揽东征海运扩建船队", subtitle: "史实 · 暴富兴海", isHistorical: true, effectCode: "gold:venice:1000|buff:venice:120:12:14:亚得里亚商船霸权"),
                HistoricalEvents.Choice(title: "趁虚而入向拜占庭索取商港", subtitle: "激进 · 提前掀起威拜冲突", isHistorical: false, effectCode: "war:venice:byzantium|gold:venice:500"),
            ],
            conditions: [.nationAlive("venice")]
        ),
        HistoricalEvents.EventSpec(
            id: "crusade_rum_anatolia_1190",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1190, triggerMonth: 8, minDay: 125,
            title: "安纳托利亚高原截击",
            headline: "罗姆苏丹国在科尼亚隘口迎击过境十字军并窥伺拜占庭边城",
            dateLabel: "1190年夏",
            body: "罗姆突厥轻骑依托安纳托利亚高原山谷频繁袭扰东征大军，同时见君士坦丁堡内乱频仍，意欲西进爱琴海沿岸。",
            effectSummary: "罗姆获得机动与骑兵加成，可选择西击拜占庭或协防叙利亚",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "rum", targetSpecId: "byzantium",
            choices: [
                HistoricalEvents.Choice(title: "协防阿尤布并巩固科尼亚", subtitle: "史实 · 守险休兵", isHistorical: true, effectCode: "fortify:rum:2|morale:rum:12"),
                HistoricalEvents.Choice(title: "趁机西征拜占庭尼西亚", subtitle: "架空 · 提前挺进爱琴海", isHistorical: false, effectCode: "war:rum:byzantium|buff:rum:100:16:14:安纳托利亚突厥铁骑"),
            ],
            conditions: [.nationAlive("rum"), .nationAlive("byzantium")]
        ),
        HistoricalEvents.EventSpec(
            id: "crusade_treaty_of_jaffa_1192",
            scenarioIds: ["crusades_1187"],
            triggerYear: 1192, triggerMonth: 9, minDay: 240,
            title: "雅法和约",
            headline: "理查一世与萨拉丁商议休战及朝圣通行",
            dateLabel: "1192年9月2日",
            body: "战事久拖，双方就沿海城镇和前往耶路撒冷朝圣的条件反复交涉。史实上的停战安排让耶路撒冷仍由萨拉丁统治，基督徒得以前往朝圣。本局是否休战由双方决定。",
            effectSummary: "双方可以结束交战、恢复安定，或拒绝休战。",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "ayyubid", targetSpecId: "england_crusade",
            choices: [
                HistoricalEvents.Choice(title: "签署雅法和约体面休兵", subtitle: "史实 · 停战并恢复国力", isHistorical: true, effectCode: "peace:ayyubid:england_crusade|stability:ayyubid:10|stability:england_crusade:10"),
                HistoricalEvents.Choice(title: "拒绝妥协誓死决出胜负", subtitle: "架空 · 延续总体圣战", isHistorical: false, effectCode: "morale:ayyubid:12|morale:england_crusade:12"),
            ],
            requiresEvent: "crusade_siege_of_acre_1191",
            conditions: [.atWar("england_crusade", "ayyubid")],
            maxYear: 1192, triggerDay: 2
        ),

        // --- 甲申鼎革 · 明清易代（6 条）---
        HistoricalEvents.EventSpec(
            id: "mingqing_shanhaiguan_1644",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1644, triggerMonth: 5, minDay: 15,
            title: "一片石山海关决战",
            headline: "关宁铁骑与八旗精锐合击大顺主力，天下大势骤然改写",
            dateLabel: "1644年5月",
            body: "大顺军与清军决战于山海关外一片石，狂风骤起沙尘蔽日，多尔衮亲率精锐铁骑自侧翼席卷。此战成败决定清军能否直驱燕京入主中原。",
            effectSummary: "大清八旗获得猛烈攻城与野战突击加成",
            illustration: "scroll_changping_260bce",
            actorSpecId: "qing", targetSpecId: "dashun",
            choices: [
                HistoricalEvents.Choice(title: "八旗全军破关直取燕京", subtitle: "史实 · 席卷华北", isHistorical: true, effectCode: "buff:qing:140:24:16:八旗入关锐气|assault_city:qing:dashun:北京"),
                HistoricalEvents.Choice(title: "稳步招降关内汉军再进", subtitle: "稳健 · 提升稳定与兵源", isHistorical: false, effectCode: "stability:qing:12|manpower:qing:35000"),
            ],
            conditions: [.atWar("qing", "dashun")]
        ),
        HistoricalEvents.EventSpec(
            id: "mingqing_yangzhou_defense_1645",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1645, triggerMonth: 4, minDay: 90,
            title: "督师江北 · 扬州保卫战",
            headline: "清军携破大顺之威挥师南下，史可法誓死据守扬州江防",
            dateLabel: "1645年春",
            body: "当清军占领北京并南下中原逼近江淮之际，南明弘光朝廷面临生死考验。史可法孤守扬州督率江北四镇，决意以江淮为盾护卫江南半壁。",
            effectSummary: "清军对南明宣战；南明强化扬州与南京防线",
            illustration: "scroll_yancheng_1140",
            actorSpecId: "qing", targetSpecId: "nanming",
            choices: [
                HistoricalEvents.Choice(title: "铁骑南下饮马长江", subtitle: "史实 · 清军南伐南明", isHistorical: true, effectCode: "war:qing:nanming|fortify:nanming:3|spirit:nanming:spirit_fortress_homeland:150"),
                HistoricalEvents.Choice(title: "先清剿关中大顺再图江南", subtitle: "架空 · 暂缓南下", isHistorical: false, effectCode: "gold:qing:700|morale:nanming:12"),
            ],
            requiresEvent: "mingqing_shanhaiguan_1644",
            conditions: [.nationAlive("nanming"), .anyOf([.controlsCity(specId: "qing", keywords: ["北京", "开封", "太原"], minMatches: 1), .occupiedRatio(attackerSpec: "qing", victimSpec: "dashun", minRatio: 0.40)])]
        ),
        HistoricalEvents.EventSpec(
            id: "mingqing_zheng_maritime_1646",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1646, triggerMonth: 8, minDay: 180,
            title: "延平郡王 · 闽海抗清誓师",
            headline: "郑成功以厦门金门为根基整编水师，纵横东南海疆",
            dateLabel: "1646年秋",
            body: "郑成功焚青衣誓师抗清，依托闽海巨舰与南洋商贸财源编练铁人军，成为东南沿海牵制清军南下的最强海权支柱。",
            effectSummary: "闽海郑氏获得海战与商贸军费大幅加成",
            illustration: "scroll_jutland_1916",
            actorSpecId: "zheng_fleet", targetSpecId: "qing",
            choices: [
                HistoricalEvents.Choice(title: "整编铁人军北上牵制清军", subtitle: "史实 · 海陆协同抗清", isHistorical: true, effectCode: "war:zheng_fleet:qing|buff:zheng_fleet:150:20:14:延平铁人水师|gold:zheng_fleet:800"),
                HistoricalEvents.Choice(title: "先专力经略台湾海贸", subtitle: "稳健 · 积蓄财赋船队", isHistorical: false, effectCode: "gold:zheng_fleet:1200|stability:zheng_fleet:10"),
            ],
            conditions: [.nationAlive("zheng_fleet"), .nationAlive("qing")]
        ),
        HistoricalEvents.EventSpec(
            id: "mingqing_bashu_campaign_1646",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1646, triggerMonth: 11, minDay: 210,
            title: "西充风云 · 巴蜀逐鹿",
            headline: "豪格率清军越秦岭入川，大西政权与南明残部展开西南博弈",
            dateLabel: "1646年冬",
            body: "清廷命肃亲王豪格统兵越过汉中直趋巴蜀，同时大西余部李定国、孙可望面临联明抗清的历史抉择。",
            effectSummary: "大清与大西开战，或大西与南明结成西南抗清阵线",
            illustration: "scroll_guandu_200",
            actorSpecId: "daxi", targetSpecId: "nanming",
            choices: [
                HistoricalEvents.Choice(title: "联明抗清共保西南", subtitle: "史实 · 永历大西合流", isHistorical: true, effectCode: "ally:daxi:nanming|war:qing:daxi|morale:daxi:14"),
                HistoricalEvents.Choice(title: "据险巴蜀独守西川", subtitle: "架空 · 固守天府之国", isHistorical: false, effectCode: "fortify:daxi:3|manpower:daxi:25000"),
            ],
            conditions: [.nationAlive("daxi"), .nationAlive("qing")]
        ),
        HistoricalEvents.EventSpec(
            id: "mingqing_dzungar_rise_1648",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1648, triggerMonth: 5, minDay: 280,
            title: "卫拉特草原会盟",
            headline: "准噶尔汗国整饬漠西铁骑与火绳枪阵，西域风云再起",
            dateLabel: "1648年夏",
            body: "巴图尔浑台吉在伊犁兴建城郭、推行法典并引进火器，使准噶尔迅速崛起为草原第一强权，开始角逐漠北与青藏影响力。",
            effectSummary: "准噶尔国力与军威大增",
            illustration: "scroll_silkroad_peace",
            actorSpecId: "dzungar", targetSpecId: "khalkha",
            choices: [
                HistoricalEvents.Choice(title: "东进漠北问鼎草原霸权", subtitle: "激进 · 争夺喀尔喀", isHistorical: true, effectCode: "war:dzungar:khalkha|buff:dzungar:120:18:14:卫拉特铁骑"),
                HistoricalEvents.Choice(title: "兴修伊犁农牧休养生息", subtitle: "内政 · 强盛国库兵源", isHistorical: false, effectCode: "gold:dzungar:800|manpower:dzungar:20000"),
            ],
            conditions: [.nationAlive("dzungar"), .nationAlive("khalkha")]
        ),
        HistoricalEvents.EventSpec(
            id: "mingqing_nanjing_north_expedition_1659",
            scenarioIds: ["ming_qing_1644"],
            triggerYear: 1650, triggerMonth: 6, minDay: 360,
            title: "铁舟入江 · 北伐南京",
            headline: "东南抗清舰队沿长江逆流西进，兵临金陵城下",
            dateLabel: "江南反攻之役",
            body: "若闽海郑氏依然稳固并同清军处于交战状态，数万精锐水陆联军可乘东风驶入长江直指瓜洲、镇江与南京，上演改写鼎革命运的惊天豪赌。",
            effectSummary: "郑氏获得强攻南京与大幅士气加成",
            illustration: "event_chibi_208",
            actorSpecId: "zheng_fleet", targetSpecId: "qing",
            choices: [
                HistoricalEvents.Choice(title: "水陆并进围攻南京", subtitle: "史实 · 孤注一掷光复旧都", isHistorical: true, effectCode: "assault_city:zheng_fleet:qing:南京|buff:zheng_fleet:120:22:16:克复神州之志"),
                HistoricalEvents.Choice(title: "稳扎江口步步蚕食", subtitle: "稳健 · 补充军粮士气", isHistorical: false, effectCode: "morale:zheng_fleet:15|gold:zheng_fleet:600"),
            ],
            requiresEvent: "mingqing_zheng_maritime_1646",
            conditions: [.atWar("zheng_fleet", "qing")]
        ),

        // --- 铁血宰相 · 普法战争（6 条）---
        HistoricalEvents.EventSpec(
            id: "fp1870_moltke_rail_mobilization",
            scenarioIds: ["europe_1870"],
            triggerYear: 1870, triggerMonth: 8, minDay: 10,
            title: "老毛奇铁路总动员",
            headline: "北德意志联邦六条战略铁路精准运兵五十万，克虏伯后装炮震撼欧陆",
            dateLabel: "1870年8月",
            body: "总参谋长老毛奇以精确到分钟的铁路时刻表在两周内将德意志大军投送至莱茵前线，后装钢炮射程与射速全面压倒法军铜炮。",
            effectSummary: "北德意志联邦获铁路机动与炮火优势精神",
            illustration: "event_schlieffen_1914",
            actorSpecId: "prussia_1870", targetSpecId: "france_1870",
            choices: [
                HistoricalEvents.Choice(title: "全力推进阿尔萨斯—洛林", subtitle: "史实 · 铁血参谋部闪电机动", isHistorical: true, effectCode: "spirit:prussia_1870:spirit_imperial_staff_corps:180|buff:prussia_1870:120:20:16:铁路总动员"),
                HistoricalEvents.Choice(title: "重点稳固莱茵要塞消耗法军", subtitle: "稳健 · 加强防线与军费", isHistorical: false, effectCode: "fortify:prussia_1870:3|gold:prussia_1870:700"),
            ],
            conditions: [.atWar("prussia_1870", "france_1870")]
        ),
        HistoricalEvents.EventSpec(
            id: "fp1870_battle_of_sedan",
            scenarioIds: ["europe_1870"],
            triggerYear: 1870, triggerMonth: 9, minDay: 45,
            title: "色当合围 · 皇帝蒙尘",
            headline: "德军钳形合围法军主力于默兹河谷，法兰西第二帝国风雨飘摇",
            dateLabel: "1870年9月2日",
            body: "法国军队在色当陷入包围。九月二日，法军投降，拿破仑三世被俘。此后巴黎政局发生变化，首都是否会被围仍取决于战线。",
            effectSummary: "北德士气大振直扑巴黎；法兰西面临士气冲击与改制抉择",
            illustration: "scroll_verdun_1916",
            actorSpecId: "prussia_1870", targetSpecId: "france_1870",
            choices: [
                HistoricalEvents.Choice(title: "合围色当并长驱直扑巴黎", subtitle: "史实 · 决战锁定胜局", isHistorical: true, effectCode: "assault_city:prussia_1870:france_1870:巴黎|morale:prussia_1870:15|morale:france_1870:-12"),
                HistoricalEvents.Choice(title: "迫令割让阿尔萨斯议和", subtitle: "克制 · 尽早见好就收", isHistorical: false, effectCode: "cede:france_1870:prussia_1870:12|peace:prussia_1870:france_1870"),
            ],
            requiresEvent: "fp1870_moltke_rail_mobilization",
            conditions: [.atWar("prussia_1870", "france_1870"), .anyOf([.occupiedRatio(attackerSpec: "prussia_1870", victimSpec: "france_1870", minRatio: 0.16), .controlsCity(specId: "prussia_1870", keywords: ["梅斯", "斯特拉斯堡"], minMatches: 1)])],
            triggerDay: 2, requiresHistoricalChoice: true
        ),
        HistoricalEvents.EventSpec(
            id: "fp1870_rome_unification",
            scenarioIds: ["europe_1870"],
            triggerYear: 1870, triggerMonth: 9, minDay: 55,
            title: "进军罗马 · 意大利完成统一",
            headline: "法军撤离罗马防务，意大利王国定都永恒之城",
            dateLabel: "1870年9月",
            body: "因法军主力深陷普法战局无暇顾及意大利半岛，撒丁—意大利王国迎来将首都迁入罗马、完成复兴运动（Risorgimento）的千载良机。",
            effectSummary: "意大利稳定度、国库与工业实力同步跃升",
            illustration: "scroll_austerlitz_1805",
            actorSpecId: "italy_1870", targetSpecId: "france_1870",
            choices: [
                HistoricalEvents.Choice(title: "定都罗马完成统一大业", subtitle: "史实 · 民族复兴跃升", isHistorical: true, effectCode: "stability:italy_1870:15|gold:italy_1870:800|ic:italy_1870:18"),
                HistoricalEvents.Choice(title: "趁机西向阿尔卑斯索取尼斯萨伏依", subtitle: "架空 · 背刺法兰西", isHistorical: false, effectCode: "war:italy_1870:france_1870|buff:italy_1870:100:16:12:复兴远征"),
            ],
            conditions: [.nationAlive("italy_1870"), .atWar("prussia_1870", "france_1870")]
        ),
        HistoricalEvents.EventSpec(
            id: "fp1870_versailles_german_empire",
            scenarioIds: ["europe_1870"],
            triggerYear: 1871, triggerMonth: 1, minDay: 110,
            title: "凡尔赛镜厅 · 德意志帝国加冕",
            headline: "南北德意志诸邦合为一体，威廉一世在巴黎近郊加冕德意志皇帝",
            dateLabel: "1871年1月18日",
            body: "当德意志大军已占领巴黎或重创法军主力时，俾斯麦力促巴伐利亚等南德诸邦并入新帝国，德意志第二帝国正式屹立于欧洲心脏！",
            effectSummary: "北德与巴伐利亚合邦改号「德意志帝国」，工业与国力腾飞",
            illustration: "event_anschluss_1938",
            actorSpecId: "prussia_1870", targetSpecId: "bavaria_1870",
            choices: [
                HistoricalEvents.Choice(title: "合邦加冕成立德意志帝国", subtitle: "史实 · 南北统一重塑欧陆", isHistorical: true, effectCode: "form_union:prussia_1870:bavaria_1870|rename:prussia_1870:德意志帝国|ic:prussia_1870:35|stability:prussia_1870:15"),
                HistoricalEvents.Choice(title: "维持南北联邦自治同盟", subtitle: "架空 · 保留巴伐利亚自治", isHistorical: false, effectCode: "rename:prussia_1870:德意志联邦帝国|gold:prussia_1870:1000"),
            ],
            requiresEvent: "fp1870_battle_of_sedan",
            conditions: [.anyOf([.controlsCity(specId: "prussia_1870", keywords: ["巴黎"], minMatches: 1), .occupiedRatio(attackerSpec: "prussia_1870", victimSpec: "france_1870", minRatio: 0.32)])],
            triggerDay: 18, requiresHistoricalChoice: true
        ),
        HistoricalEvents.EventSpec(
            id: "fp1870_black_sea_clauses",
            scenarioIds: ["europe_1870"],
            triggerYear: 1870, triggerMonth: 11, minDay: 85,
            title: "俄国废除黑海非军事化条款",
            headline: "沙皇亚历山大二世趁西欧激战单方面重开塞瓦斯托波尔舰队基地",
            dateLabel: "1870年11月",
            body: "克里米亚战败后受制于《巴黎条约》的俄罗斯帝国，趁普法激战无暇东顾果断废除黑海禁令，重振黑海舰队并再度施压奥斯曼帝国。",
            effectSummary: "沙俄获得海军、军费与国威加成，或提前开启俄土争锋",
            illustration: "scroll_tannenberg_1914",
            actorSpecId: "russia_1870", targetSpecId: "ottoman_1870",
            choices: [
                HistoricalEvents.Choice(title: "重整黑海舰队静待良机", subtitle: "史实 · 外交破局强军", isHistorical: true, effectCode: "gold:russia_1870:900|stability:russia_1870:10|buff:russia_1870:100:14:10:黑海舰队复兴"),
                HistoricalEvents.Choice(title: "挥师巴尔干直逼君士坦丁堡", subtitle: "架空 · 提前引爆俄土战争", isHistorical: false, effectCode: "war:russia_1870:ottoman_1870|morale:russia_1870:12"),
            ],
            conditions: [.nationAlive("russia_1870"), .nationAlive("ottoman_1870")]
        ),
        HistoricalEvents.EventSpec(
            id: "fp1870_austria_revenge_choice",
            scenarioIds: ["europe_1870"],
            triggerYear: 1870, triggerMonth: 10, minDay: 70,
            title: "维也纳的抉择 · 萨多瓦复仇还是中立",
            headline: "奥匈宫廷激辩是否趁普军深陷西线挥师北伐西里西亚",
            dateLabel: "1870年秋",
            body: "1866年普奥战争的耻辱仍历历在目。奥匈帝国面临历史十字路口：若与法联手背刺普鲁士，或可阻止德意志统一；若严守中立，则转而经营巴尔干与三皇同盟。",
            effectSummary: "奥匈选择严守中立发展国力，或架空出兵背刺北德",
            illustration: "scroll_marne_1914",
            actorSpecId: "austria_1870", targetSpecId: "prussia_1870",
            choices: [
                HistoricalEvents.Choice(title: "严守中立专注二元帝国改革", subtitle: "史实 · 避战兴邦", isHistorical: true, effectCode: "stability:austria_1870:12|gold:austria_1870:800|ic:austria_1870:16"),
                HistoricalEvents.Choice(title: "联法复仇北伐普鲁士！", subtitle: "架空 · 欧陆全面大战", isHistorical: false, effectCode: "ally:austria_1870:france_1870|war:austria_1870:prussia_1870|buff:austria_1870:120:16:10:萨多瓦复仇之师"),
            ],
            conditions: [.nationAlive("austria_1870"), .atWar("prussia_1870", "france_1870")]
        ),
    ]

    public static var allExpansionScenarioEvents: [HistoricalEvents.EventSpec] {
        expansionScenarioEvents + expansionScenarioEventsV23
    }

    public static let expansionEventsByScenario: [String: [HistoricalEvents.EventSpec]] = {
        var map = [String: [HistoricalEvents.EventSpec]]()
        for ev in allExpansionScenarioEvents {
            for sid in ev.scenarioIds {
                map[sid, default: []].append(ev)
            }
        }
        return map
    }()
}
