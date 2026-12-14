import SwiftUI
import UIKit
import MetalKit
import LieguojiCore

/// Map display options kept between launches. v3 resets older saves once so the province borders
/// (now smoothed ink lines) start on.
struct DisplaySettings: Codable, Equatable {
    var borders = true
    /// Province borders: smoothed translucent ink lines, on by default (provinces read as clearly as the original's).
    var provinceLines = true
    var cityNames = true
    var cityIcons = true
    var vegetation = true
    /// State colours over the terrain: high political clarity while preserving rivers, coasts and hillshade relief.
    var colorDensity = 0.86
    /// 政区底图与界面主题、海色及专题图分开保存。旧设置缺省保持彩色势力。
    var landscapeBase: Bool? = nil
    var tabletop: Bool? = nil
    var palaceNight: Bool? = nil
    /// Sea routes between harbours. Default on.
    var seaRoutes = true
    /// Scroll-edge darkening. Default on (IsEnableDarkBorder).
    var darkEdges = true
    /// 舆图细边。保留旧偏好字段，未设置时沿用 darkEdges。
    var scrollMount: Bool? = nil
    /// 舆图细节 (nil in older settings: on).
    var mapDetail: Bool? = nil
    /// Parchment multiply. Preset 0 has it on; the serialized toggle's runtime winner is unresolved,
    /// so this build follows preset 0 and labels the switch 网页适配.
    var parchment = true
    /// State-name scale. Default 1. The 0.5–2 range matches the web display slider, not a measured original limit.
    var nationNameScale = 1.0
    /// Full state titles. Off, a known polity suffix is dropped from the map label.
    var fullNationNames = true
    /// v17.7.0 默认回归宋韵暖宣碧海（`warm` = `MapPalette.Ocean.warmPaper`），另支持 `qinglv`/`parchment`/`inkSea`/`original`（#177）。
    var ocean = "warm"
    /// v17.7.0 三档图例密度：`minimal`（极简赏图）/ `standard`（标准舆图）/ `detailed`（详尽战略）（#198）。
    var legendDensity: String? = nil
    /// 经纬线 (the original's GridLines). Optional so settings saved before it still load.
    var gridLines: Bool? = nil
    /// 战争晕染：军队在敌境走过、驻留、围城处洇开进攻方颜色（nil：旧设置，默认开）。
    var battleGround: Bool? = nil
    /// 光影氛围：统一西北日照立体明暗、柔和浮云投影、海面波光与军团城池落影（nil：默认开）。
    var lighting: Bool? = nil
    /// v19.0.0 / v38.9.6 精简地图动效（默认关闭以保留经典刀刃交叉、攻城烽火与天象动效；开启可一键省电高帧）。
    var reducedMapFX: Bool? = nil
    /// v38.9.6 经典战场刀兵与攻城动画开关（40 帧刀刃交叉、攻城烽火、海战炮火、两栖登陆与占城王旗，nil 默认开启）。
    var battleAnimations: Bool? = nil
    /// v38.9.6 海浪与四季天象动效开关（GPU 四季天象与海面动态波浪，nil 默认开启）。
    var ambientMapFX: Bool? = nil
    /// v38.5.1 国名排布方式（curved 领土弯曲 / horizontal 水平腹地 / dual_line 直线双行 / arch 腹地弧形；nil 默认 curved）。
    var nationLabelLayout: String? = nil
    /// v38.9.7 战场代差提示样式（chevron 仅微标 / zoom 近景无底小字 / off 关闭；nil 默认 zoom）。
    var gapBadgeStyle: String? = nil
    /// v38.9.8 山体浮雕深度（0.0...1.6；nil 默认 1.0）。
    var hillshadeDepth: Double? = nil
    /// v38.9.8 海图五道等深线（nil 默认 true）。
    var bathymetryLines: Bool? = nil
    /// v38.9.8 流云投影（nil 默认 true）。
    var cloudShadows: Bool? = nil
    /// v38.9.8 国界线粗细倍率（0.6...1.6；nil 默认 1.0）。
    var borderWidthScale: Double? = nil
    /// v38.9.8 国界内晕强度（0.0...1.6；nil 默认 1.0）。
    var borderHaloStrength: Double? = nil
    /// v38.9.8 战争墨晕显色强度（0.3...1.4；nil 默认 1.0）。
    var inkWashIntensity: Double? = nil
    /// v38.9.8 天象粒子视觉强度（0.2...1.5；nil 默认 1.0）。
    var weatherIntensity: Double? = nil
    /// v38.9.8 雨雪炎热天象粒子开关（nil 默认 true）。
    var showRainSnowHeat: Bool? = nil
    /// v38.9.8 战火与硝烟动效（nil 默认 true）。
    var showWarSmoke: Bool? = nil
    /// v38.9.8 攻城与烧城动效（nil 默认 true）。
    var showSiegeBurn: Bool? = nil
    /// v38.9.8 港口封锁与占港动效（nil 默认 true）。
    var showPortBlockadeFX: Bool? = nil
    /// v38.9.8 军团阵亡与沉船动效（nil 默认 true）。
    var showDeathFX: Bool? = nil
    /// v38.9.8 空军航线模式（off 关闭 / contrail 仅尾迹 / full 完整航圈；nil 默认 contrail）。
    var airRouteMode: String? = nil
    /// v39.1.9 AI 战术调试视图开关（地图直显部队 FSM 状态、将领才能与目标连线；nil 默认关闭）。
    var aiDebugOverlay: Bool? = nil

    static func detectVisualPreset(display d: DisplaySettings, play p: PlaySettings) -> String {
        let reduced = d.reducedMapFX ?? false
        let hill = d.hillshadeDepth ?? 1.0
        let wInt = d.weatherIntensity ?? 1.0
        let ambient = d.ambientMapFX ?? true
        let battle = d.battleAnimations ?? true
        let cloud = d.cloudShadows ?? true
        let bathy = d.bathymetryLines ?? true
        let legend = d.legendDensity ?? "standard"
        if reduced && !battle && !ambient && p.preset == "cool" { return "saver" }
        if !reduced && !d.provinceLines && legend == "minimal" && !cloud && abs(d.colorDensity - 0.78) < 0.03 { return "minimal" }
        if !reduced && battle && ambient && cloud && bathy && abs(hill - 1.3) < 0.06 && abs(wInt - 1.2) < 0.06 && (d.airRouteMode ?? "contrail") == "full" { return "epic" }
        if !reduced && battle && ambient && cloud && bathy && abs(hill - 1.0) < 0.06 && abs(wInt - 1.0) < 0.06 && legend == "standard" && d.provinceLines && abs(d.colorDensity - 0.86) < 0.03 { return "balanced" }
        return "custom"
    }

    static func applyVisualPreset(_ preset: String, to d: inout DisplaySettings, play p: inout PlaySettings) {
        switch preset {
        case "minimal":
            d.reducedMapFX = false
            d.borders = true
            d.provinceLines = false
            d.seaRoutes = false
            d.gridLines = false
            d.cityIcons = true
            d.vegetation = true
            d.parchment = true
            d.scrollMount = true
            d.darkEdges = true
            d.lighting = true
            d.hillshadeDepth = 0.8
            d.bathymetryLines = true
            d.cloudShadows = false
            d.borderWidthScale = 0.9
            d.borderHaloStrength = 0.7
            d.colorDensity = 0.78
            d.mapDetail = false
            d.battleGround = true
            d.inkWashIntensity = 0.8
            d.battleAnimations = true
            d.ambientMapFX = false
            d.showRainSnowHeat = false
            d.showWarSmoke = false
            d.showSiegeBurn = true
            d.showPortBlockadeFX = true
            d.showDeathFX = true
            d.airRouteMode = "off"
            d.gapBadgeStyle = "chevron"
            d.legendDensity = "minimal"
        case "epic":
            d.reducedMapFX = false
            d.borders = true
            d.provinceLines = true
            d.seaRoutes = true
            d.cityIcons = true
            d.cityNames = true
            d.vegetation = true
            d.parchment = true
            d.scrollMount = true
            d.darkEdges = true
            d.lighting = true
            d.hillshadeDepth = 1.3
            d.bathymetryLines = true
            d.cloudShadows = true
            d.borderWidthScale = 1.1
            d.borderHaloStrength = 1.2
            d.colorDensity = 0.86
            d.mapDetail = true
            d.battleGround = true
            d.inkWashIntensity = 1.1
            d.battleAnimations = true
            d.ambientMapFX = true
            d.showRainSnowHeat = true
            d.weatherIntensity = 1.2
            d.showWarSmoke = true
            d.showSiegeBurn = true
            d.showPortBlockadeFX = true
            d.showDeathFX = true
            d.airRouteMode = "full"
            d.gapBadgeStyle = "zoom"
            d.legendDensity = "detailed"
            p.preset = "smooth"
        case "saver":
            d.reducedMapFX = true
            d.battleAnimations = false
            d.ambientMapFX = false
            d.showRainSnowHeat = false
            d.cloudShadows = false
            d.showWarSmoke = false
            d.showSiegeBurn = false
            d.showPortBlockadeFX = false
            d.showDeathFX = false
            d.airRouteMode = "off"
            d.lighting = false
            d.mapDetail = false
            p.preset = "cool"
        default: // "balanced"
            d.reducedMapFX = false
            d.borders = true
            d.provinceLines = true
            d.seaRoutes = true
            d.gridLines = false
            d.cityIcons = true
            d.cityNames = true
            d.vegetation = true
            d.parchment = true
            d.scrollMount = true
            d.darkEdges = true
            d.lighting = true
            d.hillshadeDepth = 1.0
            d.bathymetryLines = true
            d.cloudShadows = true
            d.borderWidthScale = 1.0
            d.borderHaloStrength = 1.0
            d.colorDensity = 0.86
            d.mapDetail = true
            d.battleGround = true
            d.inkWashIntensity = 1.0
            d.battleAnimations = true
            d.ambientMapFX = true
            d.showRainSnowHeat = true
            d.weatherIntensity = 1.0
            d.showWarSmoke = true
            d.showSiegeBurn = true
            d.showPortBlockadeFX = true
            d.showDeathFX = true
            d.airRouteMode = "contrail"
            d.gapBadgeStyle = "zoom"
            d.legendDensity = "standard"
            p.preset = "balanced"
        }
    }
    static let key = "displaySettings.v4"
    static func load() -> DisplaySettings {
        if let data = UserDefaults.standard.data(forKey: key), var v = try? JSONDecoder().decode(DisplaySettings.self, from: data) {
            var migrated = false
            if !UserDefaults.standard.bool(forKey: "displaySettings.colorDensity3870") {
                UserDefaults.standard.set(true, forKey: "displaySettings.colorDensity3870")
                if abs(v.colorDensity - 0.66) < 0.03 {
                    v.colorDensity = 0.86
                    migrated = true
                }
            }
            if !UserDefaults.standard.bool(forKey: "displaySettings.restoreFX3896") {
                UserDefaults.standard.set(true, forKey: "displaySettings.restoreFX3896")
                if v.battleAnimations == nil { v.battleAnimations = true; migrated = true }
                if v.ambientMapFX == nil { v.ambientMapFX = true; migrated = true }
                if v.reducedMapFX == nil { v.reducedMapFX = false; migrated = true }
            }
            if migrated { v.save() }
            return v
        }
        // 平滑迁移旧版 v3 偏好并自动升级刺眼默认海蓝至宋韵暖宣海色
        if let oldData = UserDefaults.standard.data(forKey: "displaySettings.v3"),
           var v = try? JSONDecoder().decode(DisplaySettings.self, from: oldData) {
            if v.ocean == "original" { v.ocean = "warm" }
            v.save()
            return v
        }
        return DisplaySettings()
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) } }
}

/// 推演与画面 (the original's IsDisplayArmy and the like), kept between launches.
struct PlaySettings: Codable, Equatable {
    var showArmies = true
    var showTroopBars = true
    var warArrows = true
    var iconScale = 1.0
    /// Frames a second while the map is dragged or zoomed, while armies march, and for
    /// looping effects (v39.2.4: default 120fps on ProMotion displays, auto-capping to 60fps on 60Hz hardware).
    var mapFPS = 120
    var marchFPS = 120
    var effectFPS = 60
    /// Pixels per point the map is drawn at (capped at the screen's own; the names stay sharp).
    var renderScale = 2.0
    /// The share of real time the simulation may keep a core busy, in percent.
    var simLoad = 80
    /// Lower the frames and rest the simulation when the phone runs hot or in Low Power Mode.
    var autoCool = true
    /// 可回退: the entry camera (eases out to the whole world) and the reveal's ease (else linear, as before).
    var introCamera = true
    var easeReveal = true
    /// Autosave while playing, seconds (0: off; pausing and leaving still save).
    var autosave = 120
    /// 大事暂停: a declaration of war, a rising or a state's end stops the clock.
    var pauseOnNews = false
    /// 界面与看海偏好（保留旧版字段名以兼容已存设置；已移除冗余悬浮小笺，统一交由顶栏与底栏操作）。
    var showTacticalPill = false
    var showScrollPlacard = false
    var showReplayPlacard = true
    var directorCruise = false
    var showHeralds = true
    /// v38.9.8 双轨顶部事件样式：dual（32pt简报+重大御卷）/ ticker（仅简报）/ major（仅重大御卷）/ off（关闭）。
    var heraldStyle = "dual"
    var showBattleFloats = true
    var seaWaves = false
    /// v24.0.0：默认关闭「打开面板自动暂停」，避免查看州郡/军队/国家或地图微操时反复意外停表。
    var pauseOnSheet = false
    static let key = "playSettings.v1"
    init() {}
    private enum Keys: String, CodingKey { case showArmies, showTroopBars, warArrows, iconScale, highFrameRate, mapFPS, marchFPS, effectFPS, renderScale, simLoad, autoCool, introCamera, easeReveal, autosave, pauseOnNews, showTacticalPill, showScrollPlacard, showReplayPlacard, directorCruise, showHeralds, heraldStyle, showBattleFloats, seaWaves, pauseOnSheet }
    // Every field is optional in a stored setting: older versions saved fewer (and a 高帧率 switch).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        showArmies = try c.decodeIfPresent(Bool.self, forKey: .showArmies) ?? true
        showTroopBars = try c.decodeIfPresent(Bool.self, forKey: .showTroopBars) ?? true
        warArrows = try c.decodeIfPresent(Bool.self, forKey: .warArrows) ?? true
        iconScale = try c.decodeIfPresent(Double.self, forKey: .iconScale) ?? 1
        mapFPS = try c.decodeIfPresent(Int.self, forKey: .mapFPS) ?? ((try c.decodeIfPresent(Bool.self, forKey: .highFrameRate)) == true ? 120 : 60)
        marchFPS = try c.decodeIfPresent(Int.self, forKey: .marchFPS) ?? 60
        effectFPS = try c.decodeIfPresent(Int.self, forKey: .effectFPS) ?? 60
        renderScale = try c.decodeIfPresent(Double.self, forKey: .renderScale) ?? 2
        simLoad = try c.decodeIfPresent(Int.self, forKey: .simLoad) ?? 60
        autoCool = try c.decodeIfPresent(Bool.self, forKey: .autoCool) ?? true
        introCamera = try c.decodeIfPresent(Bool.self, forKey: .introCamera) ?? true
        easeReveal = try c.decodeIfPresent(Bool.self, forKey: .easeReveal) ?? true
        autosave = try c.decodeIfPresent(Int.self, forKey: .autosave) ?? 120
        pauseOnNews = try c.decodeIfPresent(Bool.self, forKey: .pauseOnNews) ?? false
        showTacticalPill = false
        showScrollPlacard = false
        showReplayPlacard = try c.decodeIfPresent(Bool.self, forKey: .showReplayPlacard) ?? true
        directorCruise = try c.decodeIfPresent(Bool.self, forKey: .directorCruise) ?? false
        showHeralds = try c.decodeIfPresent(Bool.self, forKey: .showHeralds) ?? true
        heraldStyle = try c.decodeIfPresent(String.self, forKey: .heraldStyle) ?? "dual"
        showBattleFloats = try c.decodeIfPresent(Bool.self, forKey: .showBattleFloats) ?? true
        seaWaves = try c.decodeIfPresent(Bool.self, forKey: .seaWaves) ?? false
        pauseOnSheet = try c.decodeIfPresent(Bool.self, forKey: .pauseOnSheet) ?? false
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(showArmies, forKey: .showArmies); try c.encode(showTroopBars, forKey: .showTroopBars); try c.encode(warArrows, forKey: .warArrows); try c.encode(iconScale, forKey: .iconScale)
        try c.encode(mapFPS, forKey: .mapFPS); try c.encode(marchFPS, forKey: .marchFPS); try c.encode(effectFPS, forKey: .effectFPS)
        try c.encode(renderScale, forKey: .renderScale); try c.encode(simLoad, forKey: .simLoad); try c.encode(autoCool, forKey: .autoCool)
        try c.encode(introCamera, forKey: .introCamera); try c.encode(easeReveal, forKey: .easeReveal)
        try c.encode(autosave, forKey: .autosave); try c.encode(pauseOnNews, forKey: .pauseOnNews)
        try c.encode(showTacticalPill, forKey: .showTacticalPill); try c.encode(showScrollPlacard, forKey: .showScrollPlacard)
        try c.encode(showReplayPlacard, forKey: .showReplayPlacard); try c.encode(directorCruise, forKey: .directorCruise)
        try c.encode(showHeralds, forKey: .showHeralds); try c.encode(heraldStyle, forKey: .heraldStyle)
        try c.encode(showBattleFloats, forKey: .showBattleFloats); try c.encode(seaWaves, forKey: .seaWaves)
        try c.encode(pauseOnSheet, forKey: .pauseOnSheet)
    }
    /// 画面档位: 极省电, 省电, 均衡, 流畅 (nil: the values were set one by one).
    static let presets: [(key: String, name: String, mapFPS: Int, marchFPS: Int, effectFPS: Int, renderScale: Double, simLoad: Int)] = [
        ("cool", "极省电", 30, 30, 15, 1.5, 45),
        ("saver", "省电", 60, 40, 30, 1.5, 55),
        ("balanced", "均衡", 120, 80, 60, 2, 75),
        ("smooth", "丝滑 120", 120, 120, 60, 2.5, 90),
    ]
    var preset: String {
        get { Self.presets.first { $0.mapFPS == mapFPS && $0.marchFPS == marchFPS && $0.effectFPS == effectFPS && $0.renderScale == renderScale && $0.simLoad == simLoad }?.key ?? "custom" }
        set {
            guard let p = Self.presets.first(where: { $0.key == newValue }) else { return }
            mapFPS = p.mapFPS; marchFPS = p.marchFPS; effectFPS = p.effectFPS; renderScale = p.renderScale; simLoad = p.simLoad
        }
    }
    static func load() -> PlaySettings {
        guard let data = UserDefaults.standard.data(forKey: key), var v = try? JSONDecoder().decode(PlaySettings.self, from: data) else { return PlaySettings() }
        // v38.9.8 一次性迁移：解除旧版强制关闭硬编码，恢复双轨顶部事件传报（此后完全尊重玩家手动开关）。
        if !UserDefaults.standard.bool(forKey: "playSettings.restoreHeralds3898") {
            UserDefaults.standard.set(true, forKey: "playSettings.restoreHeralds3898")
            v.showHeralds = true
            v.heraldStyle = "dual"
            v.save()
        }
        // v39.2.4 一次性迁移：将原默认 60/60 或旧流畅 120/60 档升级至 ProMotion 120Hz 行军并提升推演算力占比（省电档玩家维持原选）。
        if !UserDefaults.standard.bool(forKey: "playSettings.unlock120Hz3924") {
            UserDefaults.standard.set(true, forKey: "playSettings.unlock120Hz3924")
            if v.mapFPS >= 60 && v.marchFPS >= 60 {
                v.mapFPS = 120
                v.marchFPS = 120
                if v.simLoad < 80 { v.simLoad = 80 }
                v.save()
            }
        }
        return v
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) } }
}
