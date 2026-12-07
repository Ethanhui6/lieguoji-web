import Foundation

/// v38.6.2（第四战役 M5）：轻量化 `.lgjmod` / `LGCP` v1 文化与命名规则包（含 B站/贴吧爆火「百家姓氏大乱斗」「诸侯春秋争霸」「欧陆奇幻纪元」一键预设）。
/// - 复用 `ContentPackRuntime` 统一 `LGCP` v1 二进制容器 + SHA-256 防篡改校验 + LZ4 压缩；
/// - 可选打包自定义 6 槽兵种（`CustomUnitTemplates.SlotTemplate`）、自定义国家精神（`NationalSpirits.Spec`）与意识形态覆写，实现真正单文件 MOD 分享闭环！
public struct CultureModPack: Codable, Sendable, Equatable, Identifiable {
    public let packId: String
    public var title: String
    public var author: String
    public var version: String
    public var description: String
    public var nationSuffixes: [String]
    public var nationNames: [String]
    public var cityNames: [String]
    public var surnames: [String]
    public var givenNames: [String]
    public var rulerTitles: [String]
    public var customUnits: [CustomUnitTemplates.SlotTemplate]
    public var customSpirits: [NationalSpirits.Spec]
    public var ideologyPool: [String]

    public var id: String { packId }

    public init(
        packId: String,
        title: String,
        author: String = "列国纪工坊",
        version: String = "1.0.0",
        description: String = "",
        nationSuffixes: [String] = [],
        nationNames: [String] = [],
        cityNames: [String] = [],
        surnames: [String] = [],
        givenNames: [String] = [],
        rulerTitles: [String] = [],
        customUnits: [CustomUnitTemplates.SlotTemplate] = [],
        customSpirits: [NationalSpirits.Spec] = [],
        ideologyPool: [String] = []
    ) {
        self.packId = packId
        self.title = title
        self.author = author
        self.version = version
        self.description = description
        self.nationSuffixes = nationSuffixes
        self.nationNames = nationNames
        self.cityNames = cityNames
        self.surnames = surnames
        self.givenNames = givenNames
        self.rulerTitles = rulerTitles
        self.customUnits = customUnits
        self.customSpirits = customSpirits
        self.ideologyPool = ideologyPool
    }

    public static let lgcpKind: String = "culture_pack"

    /// 编码为带 FIPS 180-4 SHA-256 防篡改校验的 `.lgjmod`（`LGCP` v1）单文件二进制数据。
    public func encodeLGJMod(compress: Bool = true) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let json = try enc.encode(self)
        return ContentPackRuntime.encodePack(kind: Self.lgcpKind, packId: packId, jsonData: json, compress: compress)
    }

    /// 解析并校验 `.lgjmod` 二进制包（任意 1 bit 篡改即抛 `ContentPackRuntime.LoadError.checksumMismatch`）。
    public static func decodeLGJMod(_ data: Data) throws -> CultureModPack {
        let decoded = try ContentPackRuntime.decodePack(data)
        guard decoded.header.kind == lgcpKind else {
            throw ContentPackRuntime.LoadError.decodeFailed("期望类型 \(lgcpKind)，实际为 \(decoded.header.kind)")
        }
        return try JSONDecoder().decode(CultureModPack.self, from: decoded.jsonData)
    }

    /// 确定性套用文化命名包至当前世界（按种子稳定洗牌，重命名全部现存政权、君主姓氏与可选城池/兵种/国家精神）。
    @discardableResult
    public static func applyToWorld(_ r: JS, pack: CultureModPack, seed: String = "mod") -> (renamedNations: Int, renamedCities: Int, installedSpirits: Int) {
        let nations = r.world.nations.asArray
        var renamedNations = 0
        var renamedCities = 0
        var installedSpirits = 0

        let poolNations = deterministicShuffle(pack.nationNames, seed: "\(seed)/nations/\(pack.packId)")
        let poolSurnames = deterministicShuffle(pack.surnames, seed: "\(seed)/surnames/\(pack.packId)")
        let poolSuffixes = pack.nationSuffixes.isEmpty ? ["朝", "国", "氏", "宗"] : pack.nationSuffixes
        let poolCities = deterministicShuffle(pack.cityNames, seed: "\(seed)/cities/\(pack.packId)")
        let validIdeologies = pack.ideologyPool.compactMap { IdeologySystem.Ideology(rawValue: $0) }

        if !r.regimes.isNull {
            r.regimes.activeCultureModId = JS(pack.packId)
            r.regimes.activeCultureModTitle = JS(pack.title)
            for sp in pack.customSpirits {
                NationalSpirits.registerCustomSpec(r, spec: sp)
                installedSpirits += 1
            }
        }

        for (i, n) in nations.enumerated() {
            let nid = n.fieldString("id")
            if !poolNations.isEmpty {
                let base = poolNations[i % poolNations.count]
                let finalName = i < poolNations.count ? base : "\(base)\(poolSuffixes[i % poolSuffixes.count])"
                n.name = JS(finalName)
                renamedNations += 1
            } else if !poolSurnames.isEmpty {
                let sur = poolSurnames[i % poolSurnames.count]
                let suf = poolSuffixes[(i / max(1, poolSurnames.count)) % poolSuffixes.count]
                n.name = JS("\(sur)\(suf)")
                renamedNations += 1
            }
            if !poolSurnames.isEmpty && !r.people.isNull && !r.people.nations[nid].isNull {
                let lid = r.people.nations[nid].leaderId.safeOptionalInt
                if let lid, !r.people.persons[String(lid)].isNull {
                    let person = r.people.persons[String(lid)]
                    let sur = poolSurnames[i % poolSurnames.count]
                    let giv = pack.givenNames.isEmpty ? "明" : pack.givenNames[(i * 7 + 3) % pack.givenNames.count]
                    person.surname = JS(sur)
                    person.name = JS("\(sur)\(giv)")
                }
            }
            if !validIdeologies.isEmpty && !r.regimes.isNull {
                IdeologySystem.set(r, nationId: nid, ideology: validIdeologies[i % validIdeologies.count])
            }
            if !pack.customUnits.isEmpty && !r.regimes.isNull {
                let scope = CustomUnitTemplates.nationScope(nid)
                for (si, u) in pack.customUnits.prefix(CustomUnitTemplates.maxSlotsPerScope).enumerated() {
                    let scoped = CustomUnitTemplates.SlotTemplate(
                        id: "\(nid)_\(u.id)",
                        slot: si,
                        name: u.name,
                        role: u.resolvedRole,
                        power: u.power,
                        speed: u.speed,
                        weight: u.weight,
                        colorHex: u.colorHex,
                        plainBonus: u.plainBonus,
                        mountainBonus: u.mountainBonus,
                        forestBonus: u.forestBonus,
                        siegeBonus: u.siegeBonus,
                        note: u.note
                    )
                    CustomUnitTemplates.upsert(r, scope: scope, template: scoped)
                }
            }
        }

        if !poolCities.isEmpty && !r.world.cities.isNull {
            for (ci, c) in r.world.cities.asArray.enumerated() where ci < poolCities.count {
                c.name = JS(poolCities[ci])
                renamedCities += 1
            }
        }
        return (renamedNations, renamedCities, installedSpirits)
    }

    private static func deterministicShuffle(_ items: [String], seed: String) -> [String] {
        guard items.count > 1 else { return items }
        var out = items
        var state: UInt64 = 14695981039346656037
        for b in seed.utf8 { state = (state ^ UInt64(b)) &* 1099511628211 }
        if state == 0 { state = 0x9E37_79B9_7F4A_7C15 }
        for i in stride(from: out.count - 1, through: 1, by: -1) {
            state ^= state >> 12
            state ^= state << 25
            state ^= state >> 27
            let r = state &* 2685821657736338717
            let j = Int(r % UInt64(i + 1))
            if i != j { out.swapAt(i, j) }
        }
        return out
    }

    /// 内置 3 套高人气一键文化命名包预设。
    public static let builtInPresets: [CultureModPack] = [
        CultureModPack(
            packId: "builtin_surname_brawl",
            title: "百家姓氏大乱斗",
            author: "列国纪官方工坊",
            version: "1.0.0",
            description: "B站/贴吧经典看海整活模板：60 大中华姓氏宗族同台逐鹿中原，支持最多 60 国史诗混战。",
            nationSuffixes: ["氏", "朝", "宗", "国"],
            nationNames: [],
            cityNames: [],
            surnames: [
                "李", "王", "张", "刘", "陈", "杨", "赵", "黄", "周", "吴",
                "徐", "孙", "胡", "朱", "高", "林", "何", "郭", "马", "罗",
                "梁", "宋", "郑", "谢", "韩", "唐", "冯", "于", "董", "萧",
                "程", "曹", "袁", "邓", "许", "傅", "沈", "曾", "彭", "吕",
                "苏", "卢", "蒋", "蔡", "贾", "丁", "魏", "薛", "叶", "阎",
                "余", "潘", "杜", "戴", "夏", "钟", "汪", "田", "任", "姜"
            ],
            givenNames: [
                "渊", "世民", "玄", "彻", "启", "光", "匡胤", "元璋", "安", "衡",
                "昭", "景", "靖", "远", "宣", "恒", "武", "文", "康", "泰"
            ],
            rulerTitles: ["族长", "宗主", "大宗正", "天子"],
            customSpirits: [
                NationalSpirits.Spec(
                    id: "mod_clan_honor",
                    name: "宗族荣耀",
                    badge: "宗",
                    category: .political,
                    description: "百家宗亲守望相助，本土抵抗与兵员征召小幅提升",
                    defensePct: 8,
                    manpowerMult: 1.12
                )
            ],
            ideologyPool: ["feudalism", "absolutism", "warlordism", "mercantile", "federation"]
        ),
        CultureModPack(
            packId: "builtin_spring_autumn",
            title: "诸侯春秋争霸",
            author: "列国纪官方工坊",
            version: "1.0.0",
            description: "礼崩乐坏、尊王攘夷：齐晋楚秦吴越燕韩赵魏等 36 古诸侯国名录。",
            nationSuffixes: ["国", "邦", "侯"],
            nationNames: [
                "大秦", "大齐", "大楚", "大晋", "大燕", "大吴", "大越", "大宋", "大卫", "大鲁",
                "大郑", "大陈", "大蔡", "大曹", "大许", "大滕", "大薛", "大莒", "大邾", "大杞",
                "大韩", "大赵", "大魏", "中山", "巴国", "蜀国", "义渠", "虢国", "虞国", "随国",
                "邓国", "徐国", "莱国", "滑国", "梁国", "沈国"
            ],
            surnames: ["嬴", "姜", "姬", "芈", "子", "妫", "姒", "田", "赵", "魏", "韩", "荀", "范", "智"],
            givenNames: ["小白", "重耳", "任好", "侣", "阖闾", "勾践", "渠梁", "雍", "无忌", "胜"],
            rulerTitles: ["公", "侯", "伯", "王"],
            ideologyPool: ["feudalism", "absolutism", "warlordism", "federation"]
        ),
        CultureModPack(
            packId: "builtin_high_fantasy",
            title: "星辉奇幻纪元",
            author: "列国纪官方工坊",
            version: "1.0.0",
            description: "架空魔幻大陆全套命名与森灵兵种：王国、银叶议会、铁炉堡与炽阳教廷同场争锋。",
            nationSuffixes: ["王国", "帝国", "议会", "领"],
            nationNames: [
                "晨曦帝国", "银叶议会", "铁炉氏族", "炽阳教廷", "霜狼大公国", "星辉联邦",
                "黑曜王庭", "碧潮商盟", "苍穹城邦", "赤铜堡垒", "暮影公国", "金穗王国",
                "翡翠森庭", "烈焰汗国", "风暴群岛", "白塔学院领", "远星自治邦", "龙脊帝国"
            ],
            surnames: ["瓦尔", "艾琳", "索林", "奥瑞", "卡尔", "维恩", "洛兰", "塞拉", "诺克", "菲尔"],
            givenNames: ["安", "莱恩", "瑟兰", "亚瑟", "伊芙", "梅林", "加雷斯", "莉亚", "雷恩", "奥丁"],
            rulerTitles: ["大帝", "大法师", "圣座", "高王"],
            customUnits: CustomUnitTemplates.builtInPresets.last?.slots ?? [],
            ideologyPool: ["absolutism", "theocracy", "mercantile", "federation", "neutralism"]
        )
    ]
}
