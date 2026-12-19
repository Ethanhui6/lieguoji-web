import SwiftUI
import UIKit
import LieguojiCore

// MARK: - Paper and memorial language
//
// Panels read like an imperial memorial (奏折) on aged paper: the original parchment texture under
// a warm wash, faint vermilion column rules, a double border, brush (TW-Kai) headings with a
// vermilion seal, Chinese numerals for ranks, and ink that unfolds rather than pops.

/// Gilt Frontispiece 素净书页底面（浅色纯白 `#FFFFFF` / 深色青岩 `#141516` + 顶部极淡冷雾），零厚重杂纹。
struct MemorialPaper: View {
    var rules = true
    var fullBleed = true
    @Environment(\.colorScheme) private var colorScheme
    static func prewarm() {}
    var body: some View {
        let paper = Theme.folioSurface
            .overlay {
                if colorScheme == .dark {
                    RadialGradient(
                        colors: [Theme.obsidianMistEdge, Color.clear],
                        center: UnitPoint(x: 0.5, y: 0.0),
                        startRadius: 16,
                        endRadius: 560
                    )
                    .allowsHitTesting(false)
                }
            }
            .clipped()
            .contentShape(Rectangle())
        if fullBleed { paper.ignoresSafeArea() } else { paper }
    }
}

/// 全站动效兼容层：全部曲线统一收口至 Stringers 60fps 动效库实采物理弹簧 `GiltMotion`，消除多代曲线割裂。
enum Motion {
    static let tap = GiltMotion.pressSpring
    static let panel = GiltMotion.cardOpen
    static let sheetSwap = GiltMotion.pagePush
    static let drift = GiltMotion.breathe
    static let fade = GiltMotion.fade
    static let reveal = Animation.easeOut(duration: 0.34)
    static let stamp = GiltMotion.primarySpring
    static let popupOpen = GiltMotion.popoverOpen
    static let popupClose = GiltMotion.popoverClose
    static let categoryOpen = GiltMotion.cardOpen
    static let categoryClose = GiltMotion.cardClose
    static let metadataSpring = GiltMotion.stepperSettle
    static let tooltipGlide = GiltMotion.segmentSlide
    static let statusBubble = GiltMotion.popoverOpen
    static let radialStaggerStep: Double = 0.014
    static let snappyPress = GiltMotion.pressSpring
    static let fluidSegment = GiltMotion.segmentSlide
    static let cardExpand = GiltMotion.cardOpen
    static let sheetPresent = GiltMotion.sheetSnap
    static let radialBloom = GiltMotion.radialBloom
    static let cameraBreathe = GiltMotion.breathe
    static let springSheet = GiltMotion.sheetSnap
    static let springSegment = GiltMotion.segmentSlide
    static let springCard = GiltMotion.cardOpen
    static let springPress = GiltMotion.pressSpring
    static let springWheel = GiltMotion.radialBloom
    static let springBreathe = GiltMotion.breathe
    static func stagger(_ index: Int, step: Double = 0.024) -> Double {
        GiltMotion.stagger(index, step: step)
    }
}

/// v38.6.3 克制墨点矩阵呼吸加载器（纯矢量 Canvas 绘制，零 `.blur()` 离屏开销，自动响应减少动态效果）。
struct InkDotMatrixLoader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var gridSize: Int = 10
    var side: CGFloat = 56
    var tint: Color = Theme.ink

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.6 : 1.0 / 120.0, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0.0 : ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, sz in
                let n = max(4, gridSize)
                let step = min(sz.width, sz.height) / CGFloat(n)
                let maxR = step * 0.34
                let minScale: Double = 0.34
                let f1x = 0.5 + 0.31 * cos(t * 1.15)
                let f1y = 0.5 + 0.29 * sin(t * 0.87)
                let f2x = 0.5 - 0.30 * sin(t * 0.94 + 1.1)
                let f2y = 0.5 + 0.32 * cos(t * 1.28 + 0.6)
                for row in 0..<n {
                    let ny = (Double(row) + 0.5) / Double(n)
                    for col in 0..<n {
                        let nx = (Double(col) + 0.5) / Double(n)
                        let d1 = (nx - f1x) * (nx - f1x) + (ny - f1y) * (ny - f1y)
                        let d2 = (nx - f2x) * (nx - f2x) + (ny - f2y) * (ny - f2y)
                        let pulse = max(exp(-d1 * 11.5), exp(-d2 * 11.5) * 0.86)
                        let scale = minScale + (1.0 - minScale) * pulse
                        let r = maxR * CGFloat(scale)
                        let cx = (CGFloat(col) + 0.5) * step
                        let cy = (CGFloat(row) + 0.5) * step
                        let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                        let alpha = 0.14 + 0.58 * pulse
                        g.fill(Path(ellipseIn: rect), with: .color(tint.opacity(alpha)))
                    }
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// 徽章印面：现代暗金圆角斜边徽牌（淘汰旧版锯齿线框方印与杂斑点，全站视觉严丝合缝）。
struct SealFace: View {
    let text: String
    var size: CGFloat = 40
    var color: Color = GiltTokens.Palette.goldDeep
    var filled = false
    var body: some View {
        let isDefaultSeal = (color == Theme.seal && !filled)
        let tone: Color = isDefaultSeal ? GiltTokens.Palette.goldDeep : color
        let chars = Array(text.prefix(4)).map(String.init)
        let ink = filled ? Theme.onAccent : tone
        let shape = RoundedRectangle(cornerRadius: max(7, size * 0.27), style: .continuous)
        ZStack {
            if filled {
                shape.fill(LinearGradient(colors: [tone, tone.opacity(0.82)], startPoint: .topLeading, endPoint: .bottomTrailing))
            } else {
                shape.fill(LinearGradient(colors: [tone.opacity(0.18), tone.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            shape.strokeBorder(
                LinearGradient(
                    colors: [tone.opacity(filled ? 0.92 : 0.72), tone.opacity(filled ? 0.45 : 0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: max(0.9, size * 0.03)
            )
            Group {
                switch chars.count {
                case 0: EmptyView()
                case 1: Text(chars[0]).font(Theme.serif(size * 0.50))
                case 2: Text(chars.joined()).font(GiltTokens.Typography.numeral(max(9.5, size * 0.34))).lineLimit(1).minimumScaleFactor(0.68).padding(.horizontal, 2)
                default:
                    let half = (chars.count + 1) / 2
                    VStack(spacing: 0) {
                        Text(chars[0..<half].joined()).font(GiltTokens.Typography.numeral(max(9, size * 0.28))).lineLimit(1)
                        Text(chars[half..<chars.count].joined()).font(GiltTokens.Typography.numeral(max(9, size * 0.28))).lineLimit(1)
                    }
                }
            }
            .foregroundStyle(ink)
        }
        .frame(width: size, height: size)
    }
}

/// 印面斑驳：由印文定出的几处小圆点（同一方印每次都一样）。
private struct SealSpecks: Shape {
    let seed: String
    func path(in r: CGRect) -> Path {
        var h: UInt32 = 2166136261
        for u in seed.utf8 { h = (h ^ UInt32(u)) &* 16777619 }
        var p = Path()
        for _ in 0..<7 {
            h = (h ^ (h >> 13)) &* 2246822519
            let x = CGFloat(h & 0xff) / 255, y = CGFloat((h >> 8) & 0xff) / 255, s = 0.02 + CGFloat((h >> 16) & 0x0f) / 15 * 0.035
            p.addEllipse(in: CGRect(x: r.minX + x * r.width, y: r.minY + y * r.height, width: s * r.width, height: s * r.width * 0.7))
        }
        return p
    }
}

/// 真实朱砂篆刻印章透明素材（龙 / 史 / 溯 / 权 / 议），彻底取代代码绘制的红色圆角方框假印。
struct Seal: View {
    let text: String
    var size: CGFloat = 40
    @State private var pressed = false
    var body: some View {
        Group {
            if let img = BundleArt.carvedSeal(for: text) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else {
                SealFace(text: text, size: size)
            }
        }
        .rotationEffect(.degrees(-2.5))
        .scaleEffect(pressed ? 1 : 1.08).opacity(pressed ? 0.94 : 0)
        .onAppear { withAnimation(Motion.fade) { pressed = true } }
        .accessibilityLabel(text)
    }
}

/// Gilt Frontispiece 统一典籍页头（委托 `GiltNavBar`，彻底清除左盾右印双标叠加）。
struct MemorialHeader: View {
    let title: String
    var subtitle: String?
    var seal: String = "御览"
    var showGrabber = true
    var body: some View {
        GiltNavBar(
            title: title,
            subtitle: subtitle,
            accentBar: nil,
            showEmblem: true,
            courtMark: CourtMark(rawValue: seal),
            showGrabber: showGrabber
        )
    }
}

enum ChineseNumeral {
    static let digits = ["〇", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    /// 1 → 一, 10 → 十, 12 → 十二, 21 → 二十一 (ranks up to 99).
    static func of(_ n: Int) -> String {
        if n < 10 { return digits[max(0, n)] }
        if n >= 100 { return "\(n)" }
        let t = n / 10, u = n % 10
        return (t == 1 ? "" : digits[t]) + "十" + (u == 0 ? "" : digits[u])
    }
}

// MARK: - Map views

/// The original's colour views (keys 1–6 of ViewManager) plus the terrain map.
enum MapViewMode: String, CaseIterable, Identifiable {
    case state, maritime, alliance, culture, family, religion, polity, economy, goods, region, terrain
    var id: String { rawValue }
    var title: String { ["state": "国家", "maritime": "海疆", "alliance": "联盟", "culture": "文化", "family": "家族", "religion": "宗教", "polity": "政体", "economy": "经济", "goods": "特产", "region": "区域", "terrain": "地形"][rawValue]! }
    var symbol: String { ["state": "flag.fill", "maritime": "water.waves", "alliance": "person.3.fill", "culture": "character.book.closed.fill", "family": "house.fill", "religion": "sun.max.fill", "polity": "building.columns.fill", "economy": "chart.bar.fill", "goods": "shippingbox.fill", "region": "square.grid.3x3.fill", "terrain": "mountain.2.fill"][rawValue]! }
    var glyph: InkGlyph {
        switch self {
        case .state: return .nation
        case .maritime: return .anchor
        case .alliance: return .alliance
        case .culture: return .culture
        case .family: return .house
        case .religion: return .religion
        case .polity: return .polity
        case .economy: return .economy
        case .goods: return .goods
        case .region: return .region
        case .terrain: return .views
        }
    }
}

/// v38.6.9 紧凑宣纸图层弹出盘（3×4 扁平网格 + 快捷叠层开关，历史剧本附带事件节拍一键切换，不遮挡半屏地图）。
struct MapViewSwitcher: View {
    @Binding var mode: MapViewMode
    @Binding var open: Bool
    var controller: MapController? = nil
    var model: GameModel? = nil
    @Namespace private var marker
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rows: [[MapViewMode]] = [
        [.state, .alliance, .polity],
        [.maritime, .region, .terrain],
        [.economy, .goods, .culture],
        [.family, .religion],
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerCard + 2, style: .continuous)
        let compact = vertical == .compact
        VStack(alignment: .leading, spacing: compact ? 5 : 6) {
            if compact {
                let all: [MapViewMode] = [.state, .alliance, .polity, .maritime, .region, .terrain, .economy, .goods, .culture, .family, .religion]
                VStack(spacing: 4) {
                    HStack(spacing: 4) { ForEach(all.prefix(6)) { m in cell(m, compact: true) } }
                    HStack(spacing: 4) { ForEach(all.dropFirst(6)) { m in cell(m, compact: true) } }
                }
            } else {
                VStack(spacing: 4) {
                    ForEach(0..<Self.rows.count, id: \.self) { rIdx in
                        let row = Self.rows[rIdx]
                        HStack(spacing: 4) {
                            ForEach(row) { m in
                                cell(m, compact: false, wide: row.count == 2)
                            }
                        }
                    }
                }
            }
            if let ctrl = controller {
                Capsule(style: .continuous)
                    .fill(Theme.hairline.opacity(0.62))
                    .frame(height: 0.65)
                    .padding(.horizontal, 4)
                MapOverlayQuickToggles(controller: ctrl, model: model, compact: compact)
            }
        }
        .padding(compact ? 7 : 8)
        .glass(shape)
        .fixedSize()
        .offset(y: open ? 0 : -4)
        .scaleEffect(open ? 1 : 0.96, anchor: .topTrailing)
        .opacity(open ? 1 : 0)
        .animation(reduceMotion ? nil : (open ? Motion.popupOpen : Motion.popupClose), value: open)
    }

    @ViewBuilder private func cell(_ m: MapViewMode, compact: Bool, wide: Bool = false) -> some View {
        let on = (mode == m)
        let baseW: CGFloat = compact ? 48 : 56
        let w: CGFloat = wide ? (baseW * 1.5 + 2) : baseW
        Button {
            GameFeel.shared.tap()
            withAnimation(reduceMotion ? nil : Motion.tap) { mode = m }
        } label: {
            VStack(spacing: 2) {
                InkIcon(glyph: m.glyph, size: compact ? 14 : 15.5, weight: on ? 1.9 : 1.5, filled: on,
                        accent: on ? Theme.teal.opacity(0.22) : Theme.ink2.opacity(0.16))
                Text(m.title)
                    .font(Theme.kai(compact ? 10.2 : 11.0))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? Theme.tealInk : Theme.ink)
            .frame(width: w, height: compact ? 34 : 38)
            .background {
                // Exact Apple concentricity inside 20pt popover with 8pt outer padding (20 - 8 = 12pt).
                if on {
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .fill(Theme.mark)
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                                .strokeBorder(Theme.goldRim, lineWidth: 0.9)
                        )
                        .matchedGeometryEffect(id: "seal", in: marker)
                } else {
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .fill(Theme.folioSurface.opacity(0.65))
                }
            }
            .overlay {
                if !on {
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.65)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// 宣纸图层盘底部的快捷战场叠层开关（箭头 / 商路 / 兵牌 + 历史剧本事件模式）。
private struct MapOverlayQuickToggles: View {
    @ObservedObject var controller: MapController
    var model: GameModel? = nil
    let compact: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                toggleChip(title: "箭头", active: controller.play.warArrows) {
                    controller.play.warArrows.toggle()
                }
                if let model {
                    toggleChip(title: "商路", active: model.mapOverlay.showStrategicFlows) {
                        model.mapOverlay.showStrategicFlows.toggle()
                        model.refreshStrategicFlows(force: true)
                    }
                }
                toggleChip(title: "兵牌", active: controller.play.showTroopBars) {
                    controller.play.showTroopBars.toggle()
                }
                toggleChip(title: "观海", active: controller.play.directorCruise) {
                    controller.play.directorCruise.toggle()
                }
            }
            if let model, !controller.activeHistoricalRegion.isEmpty {
                let cur = model.activeEventControl
                let modeLabel = cur == "decide" ? "亲手抉择" : (cur == "random" ? "自由演义" : "史实自动")
                Button {
                    GameFeel.shared.tap()
                    let next = cur == "decide" ? "historical" : (cur == "historical" ? "random" : "decide")
                    Task { await model.setEventControl(next) }
                } label: {
                    HStack(spacing: 4) {
                        Text("剧本事件").font(Theme.sans(11.5)).foregroundStyle(Theme.ink2)
                        Spacer(minLength: 4)
                        Text(modeLabel).font(Theme.sans(11.5)).foregroundStyle(Theme.tealInk)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, compact ? 6 : 7)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(Theme.wash.opacity(0.48), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.65))
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.giltSubtle)
            }
        }
    }

    private func toggleChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            GameFeel.shared.tap()
            withAnimation(Motion.tap) { action() }
        } label: {
            Text(title)
                .font(Theme.sans(compact ? 11 : 11.5))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(active ? Theme.tealInk : Theme.ink2)
                .padding(.vertical, compact ? 6 : 7)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(
                    active ? Theme.tealWash : Theme.folioSurface.opacity(0.55),
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(active ? Theme.teal.opacity(0.55) : Theme.hairline, lineWidth: 0.75)
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.giltSubtle)
    }
}

/// The legend of a colour view: a paper slip listing the largest groups with their colours.
/// 2.8.4 新增「点图例聚光高亮」：轻点任意图例行即可在舆图上单独聚光高亮该阵营/文化/宗教/世家（其余疆域退为淡纸灰），同盟行右侧可点开成员表。
struct MapViewLegend: View {
    let mode: MapViewMode
    let legend: [MapViewData.Entry]
    var spotlightColor: String? = nil
    var onSpotlight: ((String) -> Void)? = nil
    /// 点一行（带成员的同盟）：查看成员。
    var open: ((MapViewData.Entry) -> Void)? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(mode.title + "图").font(Theme.body).foregroundStyle(Theme.ink)
                if spotlightColor != nil {
                    Text("· 聚光中").font(Theme.caption).foregroundStyle(Theme.tealInk)
                }
                Spacer(minLength: 4)
                if spotlightColor != nil {
                    Button {
                        GameFeel.shared.tap()
                        if let c = spotlightColor { onSpotlight?(c) }
                    } label: {
                        Text("还原").font(Theme.caption).foregroundStyle(Theme.tealInk)
                    }
                    .buttonStyle(.giltRow)
                } else {
                    Text("\(legend.count)").font(Theme.caption).foregroundStyle(Theme.ink2).monospacedDigit()
                }
            }
            Capsule(style: .continuous).fill(Theme.hairline.opacity(0.7)).frame(height: 0.65)
            ForEach(Array(legend.prefix(6).enumerated()), id: \.element.stableId) { _, e in
                let active = spotlightColor?.uppercased() == e.color.uppercased()
                let dimmed = spotlightColor != nil && !active
                HStack(spacing: 4) {
                    Button {
                        GameFeel.shared.tap()
                        if let onSpotlight {
                            onSpotlight(e.color)
                        } else if e.members != nil {
                            open?(e)
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Circle().fill(Names.color(e.color)).frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(active ? Theme.tealInk : Theme.ink.opacity(0.22), lineWidth: active ? 1.5 : 0.55))
                            Text(e.name.isEmpty ? "—" : e.name)
                                .font(Theme.label)
                                .foregroundStyle(active ? Theme.tealInk : Theme.ink.opacity(dimmed ? 0.5 : 1))
                                .lineLimit(1).minimumScaleFactor(0.82)
                            Spacer(minLength: 4)
                            Text("\(e.count)州").font(Theme.caption).foregroundStyle(Theme.ink2.opacity(dimmed ? 0.5 : 1)).monospacedDigit().lineLimit(1).fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    if e.members != nil, let open {
                        Button {
                            GameFeel.shared.tap()
                            open(e)
                        } label: {
                            InkIcon(glyph: .chevronRight, size: 11, weight: 1.8)
                                .foregroundStyle(Theme.tealInk)
                                .padding(7)
                                .background(Theme.tealInk.opacity(0.10), in: Circle())
                                .frame(minWidth: 34, minHeight: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.giltRow)
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(active ? Theme.tealInk.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .frame(minHeight: 34)
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .padding(11).frame(width: 228)
        .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.card + 2, style: .continuous))
    }
}

struct MapViewData: Decodable {
    /// key：「alliance:ID」「none」等；members：同盟成员的国家序号（同盟图）。
    struct Entry: Decodable, Equatable {
        let name: String; let color: String; let count: Int; var key: String? = nil; var members: [Int]? = nil
        var stableId: String { "\(key ?? "")|\(name)|\(color)" }
    }
    let fills: [String]
    let legend: [Entry]
    /// Group name boxes (culture, family, religion views); nil keeps the state names.
    let labels: [GroupLabel]?
}

/// A map name box for a group of a colour view: LabelUtility box with the group's name.
struct GroupLabel: Decodable, Equatable {
    let name: String
    let box: WorldMeta.LabelBox
    enum K: String, CodingKey { case name }
    init(from decoder: Decoder) throws {
        name = try decoder.container(keyedBy: K.self).decode(String.self, forKey: .name)
        box = try WorldMeta.LabelBox(from: decoder)
    }
}

// MARK: - Rankings (StatisticsInfoUI)

/// 搜索框始终保留同一个输入控件。收起键盘后仍能查看命中数，不丢掉输入法的组合文字。
struct LedgerSearch: View {
    let prompt: String
    @Binding var query: String
    let count: Int
    var deferInput = false
    @State private var requestedInput = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 8) {
                PhosphorIcon(glyph: .search, size: 15, weight: .light)
                    .foregroundStyle(focused ? Theme.tealInk : Theme.ink2)
                if deferInput && !requestedInput && !focused && query.isEmpty && !voiceOver {
                    // Keep the same capsule, prompt and touch target. Do not
                    // set up a keyboard or editing session just to read a board.
                    Button {
                        requestedInput = true
                    } label: {
                        Text(prompt).font(Theme.body).foregroundStyle(Theme.ink2)
                            .lineLimit(1).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .keyboardShortcut("f", modifiers: .command)
                } else {
                    TextField(prompt, text: $query)
                        .font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.tealInk)
                        .focused($focused).submitLabel(.search)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onAppear {
                            if requestedInput { focused = true }
                        }
                        .onChange(of: focused) { _, active in
                            if active { requestedInput = false }
                        }
                        .onSubmit { focused = false }
                }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        PhosphorIcon(glyph: .close, size: 13, weight: .light)
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle)
                    .accessibilityLabel("清空搜索")
                }
            }
            .padding(.leading, 14).padding(.trailing, query.isEmpty ? 12 : 0)
            .frame(minHeight: 44)
            .background(Theme.folioSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(focused ? Theme.tealInk : Theme.hairline, lineWidth: focused ? 1 : 0.75))
            if focused {
                Button { focused = false } label: {
                    Text("完成").font(Theme.body).foregroundStyle(Theme.tealInk)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.giltSubtle)
                .transition(reduced ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                Text("\(count) 条").font(Theme.label).foregroundStyle(Theme.ink2)
                    .lineLimit(1).fixedSize().padding(.horizontal, 6)
                    .contentTransition(reduced ? .identity : .numericText())
                    .transition(.opacity)
            }
        }
        .animation(reduced ? nil : GiltMotion.segmentSlide, value: focused)
        .padding(.horizontal, Theme.Layout.pageInset)
    }
}

struct StatisticsRow: Decodable, Identifiable, Equatable, Sendable {
    var metrics: (primary: String, detail: String?) {
        guard let split = text.range(of: " · ") else { return (text, nil) }
        return (String(text[..<split.lowerBound]), String(text[split.upperBound...]))
    }

    /// 搜索保留原始名次。当前战争、战役始终从第一条显示，其他榜单前三单列。
    static func podiumCount(category: String, count: Int, searching: Bool) -> Int {
        !searching && count >= 3 && category != "wars" && category != "campaigns" ? 3 : 0
    }
    /// 保留总榜下标，搜出同名战役时也不会合并、重排名次或跳错国。
    static func matches(_ rows: [StatisticsRow], query: String) -> [Int]? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return rows.indices.filter { i in
            rows[i].name.localizedCaseInsensitiveContains(needle) || rows[i].text.localizedCaseInsensitiveContains(needle)
        }
    }
    var id: String { name }
    let name: String; let nation: Int; let value: Double; let text: String; let color: String?
}

/// The statistics panel as a memorial: five folds (国力、人口、经济、战争、宗教), ranks in Chinese
/// numerals, ink bars that brush in one after another.
struct StatisticsSheet: View {
    // Only the four fields in a published ranking key invalidate this screen.
    // Button actions and async replies still check the live world and nation.
    let model: GameModel
    let openNation: (Int) -> Void
    static let categoryIcon = ["power": "chart.bar.fill", "population": "person.3", "economy": "banknote", "wars": "flag.2.crossed", "campaigns": "scope", "war": "chart.xyaxis.line", "religion": "book.closed"]
    static let categories: [(id: String, title: String)] = [("power", "国力排行"), ("population", "人口排名"), ("economy", "经济排行"), ("wars", "当前战争"), ("campaigns", "战役"), ("war", "战争统计"), ("religion", "宗教信息")]
    /// 当前战争: attacker against defender, the cause and how long it has lasted (longest first).
    nonisolated static func currentWars(_ state: GameState?, _ map: WorldMap?) -> [StatisticsRow] {
        guard let state else { return [] }
        // 读档时静态图例可能还保留开局国号。优先使用同一战况快照的国名和国色。
        func meta(_ n: Int) -> WorldMeta.Nation? {
            guard let map, map.meta.nations.indices.contains(n) else { return nil }
            return map.meta.nations[n]
        }
        func name(_ n: Int) -> String {
            let current = state.nations.indices.contains(n) ? state.nations[n].name : nil
            return current ?? meta(n)?.name ?? "?"
        }
        func color(_ n: Int) -> String? {
            let current = state.nations.indices.contains(n) ? state.nations[n].color : nil
            return current ?? meta(n)?.color
        }
        return state.wars.map { w in
            let days = max(0, state.day - w.startDay), y = days / 360, m = days % 360 / 30
            let span = y > 0 ? "\(y)年\(m)个月" : "\(m)个月"
            return StatisticsRow(name: "\(name(w.attacker)) 攻 \(name(w.defender))", nation: w.attacker, value: Double(days), text: "\(w.casusBelli) · \(span)",
                                 color: color(w.attacker))
        }
        .sorted { $0.value > $1.value }
    }
    @State private var category = "power"
    @State private var search = ""
    private struct RankSearch: Equatable {
        let query: String
        let resultID: UUID?
    }
    @State private var filtered = PanelReading<RankSearch, [Int]?>()
    struct Result: Sendable {
        let id = UUID()
        let scope: StatisticsRead.Scope
        let origin: [GameState.Nation]
        let preview: Bool
        let date: String?
        let alive: Int
        let wars: Int
        let armies: Int
        let positions: [Int]
        let chart: [GiltBarChartItem]
        let rows: [StatisticsRow]
        let top: Double
    }
    @State private var result: Result?
    @State private var opening = PanelReading<StatisticsRead, Result?>()
    @State private var preparedOverview: StatisticsRead?
    @State private var failedRead: StatisticsRead?
    @State private var retry: UInt64 = 0

    private var request: StatisticsRead {
        model.statisticsPublication.request(category: category, retry: retry)
    }

    private func displayedBoard(for pending: StatisticsRead) -> Result? {
        if let result, result.scope == pending.scope { return result }
        if let recent = model.recentBoards[pending.scope.category],
           pending.canReuseCachedBoard(from: recent.request, revision: recent.revision, current: model.stateRevision) { return recent.board }
        guard let state = model.state, pending.canPreviewInline(nations: state.nations.count) else { return nil }
        return opening.read(pending) { Self.powerPreview(pending.scope, state: state) }
    }

    private func select(_ row: StatisticsRow, in source: Result?) {
        guard let source, source.scope == request.scope, source.id == displayedBoard(for: request)?.id,
              let nations = model.state?.nations,
              StatisticsInstantProjection.canOpen(row, from: source.origin, now: nations) else { return }
        GameFeel.shared.tap()
        openNation(row.nation)
    }

    @Namespace private var catPill
    @Environment(\.drawerSettled) private var drawerSettled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let publication = model.statisticsSheetVM.published ?? model.statisticsPublication
        let pending = publication.request(category: category, retry: retry)
        let load = StatisticsRead.Load(pending, settled: drawerSettled || reduceMotion, searching: !search.isEmpty)
        let current = displayedBoard(for: pending)
        let detail = load.detailRequest(prepared: preparedOverview, visible: current?.scope)
        let failed = failedRead == pending
        let rows = current?.rows ?? []
        let top = current?.top ?? 1
        let matches = search.isEmpty ? nil : filtered.read(RankSearch(query: search, resultID: current?.id)) {
            StatisticsRow.matches(rows, query: search)
        }
        let positions = matches ?? current?.positions ?? []
        let podiumCount = StatisticsRow.podiumCount(category: category, count: rows.count, searching: matches != nil)
        let shownRows = positions.dropFirst(podiumCount)
        let cap = StatisticsRead.OpeningBudget.openingRowCap(settled: drawerSettled, reducedMotion: reduceMotion,
                                                            searching: !search.isEmpty, total: shownRows.count)
        let mountedRows = shownRows.prefix(cap)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MemorialHeader(title: Self.categories.first { $0.id == category }?.title ?? "",
                               subtitle: current?.date ?? model.state?.dateText, seal: current?.preview == true ? "总分" : "奏折")
                    .padding(.bottom, 14)
                categoryPicker
                    .padding(.bottom, 14)
                if let st = model.state {
                    let aliveNations = current?.alive ?? st.nations.lazy.filter(\.alive).count
                    let wars = current?.wars ?? st.wars.count
                    let armies = current?.armies ?? st.armies.count
                    GiltStatTrio(items: [
                        .init(id: "alive", value: "\(aliveNations)国", caption: "存世列国"),
                        .init(id: "wars", value: "\(wars)战", caption: "当世战火", warn: wars > 0),
                        .init(id: "armies", value: "\(armies)军", caption: "在编军团")
                    ])
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.bottom, 14)
                }
                LedgerSearch(prompt: "搜国名、战役或条目", query: $search, count: positions.count, deferInput: true)
                    .padding(.bottom, 14)
                if failed {
                    Button { retry &+= 1 } label: {
                        Text(current == nil ? "排行读取失败，点此重试" : "明细读取失败，保留上次结果。点此重试")
                            .font(Theme.caption).foregroundStyle(Theme.tealInk)
                            .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow).padding(.horizontal, Theme.Layout.pageInset)
                } else if current == nil {
                    Group2 {
                        InkBusy(text: "正在汇总各国排行…")
                            .padding(16)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.bottom, 12)
                }
                if podiumCount > 0 {
                    let pick: (GiltBarChartItem) -> Void = { picked in
                        guard let rank = Int(picked.id.prefix { $0 != "-" }), rows.indices.contains(rank) else { return }
                        select(rows[rank], in: current)
                    }
                    Group {
                        // Keep the same chart and hit areas when details arrive.
                        if category == "power" {
                            StatisticsOpeningChart(items: current?.chart ?? [], entering: load.overviewOnly, onSelect: pick)
                        } else {
                            GiltBarChart(items: current?.chart ?? [], chartHeight: 84, onSelect: pick)
                        }
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                    .padding(.bottom, 14)
                    podiumStrip(rows: rows, top: top, source: current)
                        .padding(.horizontal, Theme.Layout.pageInset)
                        .padding(.bottom, 14)
                        .transition(.opacity)
                }
                // 让滚动容器直接管理每一行，避免把整榜当成一个需要一次测量、裁切和入场的卡片。
                ForEach(mountedRows, id: \.self) { i in
                    rankEntry(rows[i], source: current, rank: i, top: top, first: i == mountedRows.first, last: i == mountedRows.last)
                }
                if current != nil && positions.isEmpty {
                    Group2 {
                        let empty = category == "war" || category == "wars" || category == "campaigns" ? "天下无战事" : "暂无记录"
                        Text(matches == nil ? empty : "未找到相关条目，试试更短的关键词")
                            .font(Theme.section).foregroundStyle(Theme.ink2)
                            .frame(maxWidth: .infinity).padding(30)
                    }
                    .padding(.horizontal, Theme.Layout.pageInset)
                }
            }
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: publication.world) { _, _ in search = "" }
        .onChange(of: publication.epoch) { _, _ in search = "" }
        .task(id: pending) {
            await prepareOverview(pending)
        }
        .task(id: detail) {
            if let detail { await readBoard(detail) }
        }
    }

    @MainActor
    private func prepareOverview(_ pending: StatisticsRead) async {
        guard pending.accepts(request, cancelled: Task.isCancelled) else { return }
        guard pending.scope.category == "power", pending.retry == 0 else {
            preparedOverview = nil
            return
        }
        if let board = displayedBoard(for: pending) {
            if result?.id != board.id { result = board }
        } else if let state = model.state, !pending.canPreviewInline(nations: state.nations.count) {
            let first = await Self.initialPower(pending.scope, state: state)
            guard pending.accepts(request, cancelled: Task.isCancelled) else { return }
            if let first { result = first }
        }
        // A missing or invalid preview lets the engine through immediately.
        preparedOverview = pending
    }

    @MainActor
    private func readBoard(_ pending: StatisticsRead) async {
        guard pending.accepts(request, cancelled: Task.isCancelled) else { return }
        let scope = pending.scope
        let state = model.state
        let revision = model.stateRevision
        let localWars = scope.category == "wars"
        let map = localWars ? model.map : nil
        if let previous = model.recentBoards[scope.category],
           pending.canReuseCachedBoard(from: previous.request, revision: previous.revision, current: revision) {
            if result?.id != previous.board.id { result = previous.board }
            if failedRead != nil { failedRead = nil }
            return
        }
        let reply: [StatisticsRow]? = localWars ? [] : await model.statistics(scope.category)
        guard pending.accepts(request, cancelled: Task.isCancelled) else { return }
        guard let rows = reply,
              scope.category != "power" || !rows.isEmpty || state?.nations.contains(where: { $0.alive }) != true else {
            failedRead = pending
            return
        }
        let end = localWars ? state?.dateText : model.state?.dateText
        let updated = await Self.prepare(scope, state: state, map: map, rows: rows,
                                         date: StatisticsRead.period(start: state?.dateText, end: end))
        guard pending.accepts(request, cancelled: Task.isCancelled) else { return }
        failedRead = nil
        if pending.retry == 0, revision == model.stateRevision {
            model.recentBoards[scope.category] = (pending, revision, updated)
        }
        result = updated
    }

    nonisolated private static func initialPower(_ scope: StatisticsRead.Scope, state: GameState) async -> Result? {
        guard !Task.isCancelled else { return nil }
        return powerPreview(scope, state: state)
    }

    nonisolated private static func powerPreview(_ scope: StatisticsRead.Scope, state: GameState) -> Result? {
        guard let rows = StatisticsInstantProjection.power(state.nations) else { return nil }
        return board(scope, state: state, map: nil, rows: rows, date: state.dateText, preview: true)
    }

    nonisolated private static func prepare(_ scope: StatisticsRead.Scope, state: GameState?,
                                             map: WorldMap?, rows: [StatisticsRow], date: String?) async -> Result {
        board(scope, state: state, map: map, rows: rows, date: date, preview: false)
    }

    /// 汇总、排名和图表一次发布，搜索只访问当前这份榜。
    nonisolated private static func board(_ scope: StatisticsRead.Scope, state: GameState?,
                                          map: WorldMap?, rows: [StatisticsRow], date: String?,
                                          preview: Bool) -> Result {
        let requested = scope.category
        let next = requested == "wars" ? currentWars(state, map) : rows
        let displayed = StatisticsRow.podiumCount(category: requested, count: next.count, searching: false)
        let chart = next.prefix(displayed == 0 ? 0 : 7).enumerated().map { idx, row in
            let metric = row.metrics.primary
            let compact = metric.split(separator: " ").last.map(String.init) ?? metric
            return GiltBarChartItem(id: "\(idx)-\(row.nation)", label: String(row.name.prefix(3)),
                                    value: abs(row.value), displayValue: String(compact.prefix(6)), highlighted: idx == 0)
        }
        return Result(scope: scope, origin: state?.nations ?? [], preview: preview, date: date,
                      alive: state?.nations.lazy.filter(\.alive).count ?? 0,
                      wars: state?.wars.count ?? 0, armies: state?.armies.count ?? 0,
                      positions: Array(next.indices), chart: chart, rows: next,
                      top: max(1, next.lazy.map { abs($0.value) }.max() ?? 1))
    }

    private var categoryPicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.categories, id: \.id) { c in
                        let on = category == c.id
                        Button {
                            GameFeel.shared.tap()
                            withAnimation(reduceMotion ? nil : Motion.tap) { category = c.id }
                        } label: {
                            HStack(spacing: 4) {
                                InkIcon(glyph: GameActionLabel.glyph(for: Self.categoryIcon[c.id] ?? "") ?? .ranking, size: 14, weight: on ? 1.85 : 1.5, filled: on)
                                    .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                Text(c.title).font(Theme.body).foregroundStyle(on ? Theme.tealInk : Theme.ink2).lineLimit(1)
                            }
                            .padding(.horizontal, 10).frame(height: 36)
                            .background {
                                let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                if on {
                                    shape.fill(Theme.mark)
                                        .overlay(shape.stroke(Theme.goldRim, lineWidth: 0.95))
                                        .matchedGeometryEffect(id: "stat-cat", in: catPill)
                                } else {
                                    shape.fill(Theme.folioSurface)
                                        .overlay(shape.stroke(Theme.hairline, lineWidth: 0.75))
                                }
                            }
                        }
                        .buttonStyle(PressStyle())
                        .id(c.id)
                    }
                }
                .padding(.leading, Theme.Layout.pageInset)
                .padding(.trailing, Theme.Layout.pageInset + 18)
            }
            .mask(
                HStack(spacing: 0) {
                    Theme.ink
                    LinearGradient(colors: [Theme.ink, Theme.ink.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 24)
                }
            )
            .onChange(of: category) { _, next in withAnimation(reduceMotion ? nil : Motion.tap) { proxy.scrollTo(next, anchor: .center) } }
        }
    }

    // Cache only the visual value. The outer buttons keep the latest
    // source identity even when the rendered text and score are identical.
    private struct RankLine: View, Equatable {
        let row: StatisticsRow
        let i: Int
        let frac: Double
        let reserveDetail: Bool

        var body: some View {
            HStack(spacing: 12) {
                Text(ChineseNumeral.of(i + 1))
                    .font(Theme.kai(i < 3 ? 20 : 16))
                    .foregroundStyle(i < 3 ? Theme.goldDeep : Theme.ink2)
                    .lineLimit(1).minimumScaleFactor(0.7).frame(width: 42)
                let metrics = row.metrics
                let primaryMetric = metrics.primary
                let subMetric = metrics.detail
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if let c = row.color {
                            Circle()
                                .fill(Names.color(c))
                                .frame(width: 10, height: 10)
                        }
                        Text(row.name).font(Theme.section).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.82)
                        Spacer(minLength: 6)
                        Text(primaryMetric)
                            .font(Theme.label)
                            .foregroundStyle(row.value < 0 ? Theme.seal : Theme.ink)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    // Keep the score preview and full board at the same row height.
                    if subMetric != nil || reserveDetail {
                        Text(subMetric ?? " ")
                            .accessibilityHidden(subMetric == nil)
                            .font(Theme.sans(10.5))
                            .foregroundStyle(Theme.ink2)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    InkBar(fraction: frac, color: row.color.map { Names.color($0) } ?? Theme.tealInk, height: 5, gradient: true)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
        }
    }

    private struct PodiumLabel: View, Equatable {
        let row: StatisticsRow
        let rank: Int
        let label: String
        let color: Color
        let lift: CGFloat
        let share: Double
        let reserveDetail: Bool
        let reduceMotion: Bool

        var body: some View {
            let tint = row.color.map { Names.color($0) } ?? color
            let card = RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
            VStack(spacing: 6) {
                Text(label)
                    .font(GiltTokens.Typography.numeral(10.5))
                    .tracking(1.0)
                    .foregroundStyle(rank == 0 ? GiltTokens.Palette.amberInk : color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background {
                        if rank == 0 {
                            Capsule().fill(GiltTokens.Palette.goldMetallicGradient)
                        } else {
                            Capsule().fill(color.opacity(0.14))
                        }
                    }
                    .overlay(
                        Capsule().strokeBorder(rank == 0 ? Color.clear : color.opacity(0.38), lineWidth: 0.75)
                    )
                let metrics = row.metrics
                let pPrimary = metrics.primary
                let pDetail = metrics.detail?.replacingOccurrences(of: " · ", with: " ")
                HStack(spacing: 4) {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Text(row.name)
                        .font(rank == 0 ? Theme.section : Theme.body)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.76)
                }
                Text(pPrimary)
                    .font(Theme.caption)
                    .foregroundStyle(rank == 0 ? Theme.goldDeep : Theme.ink)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                    .contentTransition(.numericText())
                if pDetail != nil || reserveDetail {
                    Text(pDetail ?? " ")
                        .accessibilityHidden(pDetail == nil)
                        .font(Theme.sans(9.5))
                        .foregroundStyle(Theme.ink2)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
                }
                InkBar(fraction: share, color: tint, height: 2.0, gradient: false)
                    .padding(.top, 2)
                    .animation(reduceMotion ? nil : Motion.panel, value: share)
            }
            .padding(.horizontal, 10).padding(.vertical, rank == 0 ? 13 : 11)
            .frame(maxWidth: .infinity)
            .background(GiltTokens.Palette.surfaceRaised, in: card)
            .overlay(card.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.95).allowsHitTesting(false))
            .padding(.bottom, lift)
        }
    }

    private func rankEntry(_ row: StatisticsRow, source: Result?, rank i: Int, top: Double, first: Bool, last: Bool) -> some View {
        let frac = abs(row.value) / top
        let radius = GiltTokens.Radius.card
        let shape = UnevenRoundedRectangle(topLeadingRadius: first ? radius : 0, bottomLeadingRadius: last ? radius : 0,
                                           bottomTrailingRadius: last ? radius : 0, topTrailingRadius: first ? radius : 0,
                                           style: .continuous)
        return Button {
            select(row, in: source)
        } label: {
            RankLine(row: row, i: i, frac: frac, reserveDetail: source?.scope.category == "power").equatable()
        }
        .buttonStyle(PressStyle())
        .padding(.bottom, last ? 0 : 0.75)
        .overlay(alignment: .bottom) {
            if !last { Divider2() }
        }
        .background(GiltTokens.Palette.surfaceRaised, in: shape)
        .overlay {
            shape.strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.95)
                .padding(.top, first ? 0 : -1)
                .padding(.bottom, last ? 0 : -1)
                .clipped()
                .allowsHitTesting(false)
        }
        .padding(.horizontal, Theme.Layout.pageInset)
    }

    @ViewBuilder
    private func podiumStrip(rows: [StatisticsRow], top: Double, source: Result?) -> some View {
        let medals: [(rank: Int, label: String, color: Color, lift: CGFloat)] = [
            (1, "榜眼", Theme.tealInk, 0),
            (0, "魁首", Theme.goldDeep, 10),
            (2, "探花", Theme.ink2, 0),
        ]
        HStack(alignment: .bottom, spacing: 9) {
            ForEach(medals, id: \.rank) { m in
                let row = rows[m.rank]
                let share = min(1, max(0.08, abs(row.value) / max(1, top)))
                Button {
                    select(row, in: source)
                } label: {
                    PodiumLabel(row: row, rank: m.rank, label: m.label, color: m.color,
                                lift: m.lift, share: share, reserveDetail: source?.scope.category == "power",
                                reduceMotion: reduceMotion)
                        .equatable()
                }
                .buttonStyle(PressStyle())
            }
        }
    }
}

// MARK: - Edicts (天下诏令)

struct WorldSettings: Decodable {
    let worldAuto: Bool; let maximumMonths: Int; let alliances: Bool
    let rebellion: Bool?; let rebellionMonths: Int
    let families: Bool?; let familyMonths: Int; let civilWar: Bool?; let civilMonths: Int
    let vassals: Bool?
    var globalAutoGovern: Bool? = nil
    var rebelMode: String? = nil
    var abandon: Bool? = nil
    var noAssist: Bool? = nil
}

/// The original's world AI and rule settings as an imperial edict: each change is proclaimed.
struct EdictSheet: View {
    @ObservedObject var model: GameModel
    let say: (String) -> Void

    var body: some View {
        EdictContents(model: model, world: model.worldID, epoch: model.worldEpoch, say: say)
            .equatable()
            .id(model.worldEpoch)
            .id(model.worldID)
    }
}

/// Ordinary simulation ticks cannot edit the controls. Read a whole set
/// after the drawer settles and keep subsequent edits within that world.
private struct EdictContents: View, Equatable {
    let model: GameModel
    let world: UUID
    let epoch: Int
    let say: (String) -> Void
    @Environment(\.drawerSettled) private var drawerSettled
    @State private var readSerial: UInt64 = 0

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model === rhs.model && lhs.world == rhs.world && lhs.epoch == rhs.epoch
    }

    private var current: Bool { model.worldID == world && model.worldEpoch == epoch }
    @State private var s: WorldSettings?
    /// 天下规则: world rates in percent of normal.
    @State private var rules: [String: Int] = [:]
    @State private var writingRule = false
    @State private var loadFailed = false
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                MemorialHeader(title: "天下诏令", subtitle: "奉天承运，诏曰：", seal: "诏")
                    if let s {
                        section("治理与外交") {
                            toggle("全图列国统一自动治理", s.globalAutoGovern ?? true, "globalAutoGovern")
                            Divider2()
                            toggle("世界自动外交", s.worldAuto, "worldAuto")
                            Divider2()
                            stepper("最长战争期限", s.maximumMonths, 0...480, 6, "月", "maximumMonths", zero: "不限")
                        }
                        section("联盟") { toggle("各国自主结盟", s.alliances, "alliances") }
                        if let rebellion = s.rebellion {
                            section("行省叛乱") {
                                toggle("允许行省叛乱", rebellion, "rebellion")
                                Divider2()
                                stepper("叛乱最短间隔", s.rebellionMonths, 0...240, 6, "月", "rebellionMonths")
                            }
                        }
                        if let families = s.families, let civil = s.civilWar {
                            section("家族") {
                                toggle("允许家族叛乱", families, "families")
                                Divider2()
                                stepper("家族叛乱间隔", s.familyMonths, 0...240, 6, "月", "familyMonths")
                                Divider2()
                                toggle("允许内战", civil, "civilWar")
                                Divider2()
                                stepper("内战最短间隔", s.civilMonths, 0...240, 6, "月", "civilMonths")
                            }
                        }
                        if let vassals = s.vassals { section("附庸") { toggle("允许附庸叛变", vassals, "vassals") } }
                        section("天下") {
                            order("停止所有战争", "国与国的战争全部就地停战（内战与叛乱照旧）", "stopWars")
                            Divider2()
                            order("解除所有同盟", "现有联盟全部解散", "dissolveAlliances")
                        }
                        if !rules.isEmpty {
                            section("天下规则") {
                                WarRateRows(values: rules, change: setRule).disabled(writingRule)
                            }
                            Text("以常态为 100%。战争频率影响各国宣战意愿，战斗烈度影响交战伤亡，征兵规模影响新征军队的兵力，造舰速度影响舰队重建与扩编。")
                                .font(Theme.label).foregroundStyle(Theme.ink2).padding(.horizontal, Theme.Layout.sectionInset)
                        }
                        Text("钦此。").font(Theme.title).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, Theme.Layout.sectionInset)
                    } else {
                        PanelPending(failed: loadFailed, reason: "未能读取天下诏令设置，请检查连接后重试。", busy: !loadFailed) {
                            loadFailed = false
                            Task { await reload() }
                        }
                    }
                }
                .padding(.bottom, 28)
            }
        .task(id: drawerSettled) {
            guard drawerSettled, s == nil, !loadFailed else { return }
            await reload()
        }
    }
    private func reload() async {
        guard current, !Task.isCancelled else { return }
        readSerial &+= 1
        let serial = readSerial
        loadFailed = false
        async let nextSettings = model.worldSettings()
        async let nextRules = model.worldRules()
        let (settings, rates) = await (nextSettings, nextRules)
        guard current, !Task.isCancelled, serial == readSerial else { return }
        s = settings
        rules = rates
        loadFailed = settings == nil
    }
    @State private var confirming: (title: String, key: String)?
    /// A one-off world order (the original's world editor), confirmed first.
    private func order(_ title: String, _ note: String, _ key: String) -> some View {
        Button { confirming = (title, key) } label: {
            HStack(spacing: 10) {
                Glyph.icon(title, size: 15, fallback: .edict)
                    .frame(width: Theme.Layout.iconGutter, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.section).foregroundStyle(Theme.seal).lineLimit(1).minimumScaleFactor(0.82)
                    Text(note).font(Theme.caption).foregroundStyle(Theme.ink2)
                }
                Spacer()
                InkIcon(glyph: .chevronRight, size: 12, weight: 1.6).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .gameDialog(
            isPresented: Binding(get: { confirming?.key == key }, set: { if !$0 { confirming = nil } }),
            title: confirming?.title ?? title,
            message: note,
            seal: "诏",
            actions: {
                [
                    .destructive(title) {
                        confirming = nil
                        apply(key, 1)
                    }
                ]
            }
        )
    }
    private func setRule(_ key: String, _ value: Int) {
        guard current, !writingRule else { return }
        writingRule = true
        Task {
            defer { writingRule = false }
            guard current else { return }
            let error = await model.setWorldRule(key, Double(value))
            guard current else { return }
            if let error {
                say(error)
            } else {
                rules[key] = value
                say("诏令已颁行")
            }
        }
    }
    private func apply(_ key: String, _ value: Int) {
        Task {
            guard current else { return }
            let error = await model.setWorld(key, value)
            guard current else { return }
            say(error ?? "诏令已颁行")
            await reload()
        }
    }
    @ViewBuilder private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        SectionLabel(title)
        Group2 { content() }.padding(.horizontal, 16)
    }
    private func toggle(_ title: String, _ on: Bool, _ key: String) -> some View {
        PaperSwitch(title: title, on: Binding(get: { on }, set: { apply(key, $0 ? 1 : 0) }))
    }
    private func stepper(_ title: String, _ value: Int, _ range: ClosedRange<Int>, _ step: Int, _ unit: String, _ key: String, zero: String? = nil) -> some View {
        HStack(spacing: 10) {
            Glyph.icon(title, size: 15)
                .frame(width: Theme.Layout.iconGutter, alignment: .center)
            Text(title).font(Theme.section).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.8)
            Spacer()
            Button { apply(key, max(range.lowerBound, value - step)) } label: {
                InkIcon(glyph: .minus, size: 14, weight: 1.8)
                    .frame(width: 44, height: 44)
                    .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(GiltTokens.Palette.border, lineWidth: 0.8))
            }
            .buttonStyle(.giltStandard).foregroundStyle(GiltTokens.Palette.ink).disabled(value <= range.lowerBound)
            Text(value == 0 && zero != nil ? zero! : "\(value) \(unit)")
                .font(GiltTokens.Typography.section).foregroundStyle(GiltTokens.Palette.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: 64).contentTransition(.numericText(value: Double(value)))
            Button { apply(key, min(range.upperBound, value + step)) } label: {
                InkIcon(glyph: .plus, size: 14, weight: 1.8)
                    .frame(width: 44, height: 44)
                    .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous).strokeBorder(GiltTokens.Palette.border, lineWidth: 0.8))
            }
            .buttonStyle(.giltStandard).foregroundStyle(GiltTokens.Palette.ink).disabled(value >= range.upperBound)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}

// MARK: - Chronicle as a hand scroll (纪事卷)

/// A wooden scroll rod with brass caps, top and bottom of the chronicle.
struct ScrollRod: View {
    var body: some View {
        HStack(spacing: 0) {
            Capsule().fill(LinearGradient(colors: [Color(red: 0.72, green: 0.56, blue: 0.25), Color(red: 0.45, green: 0.32, blue: 0.12)], startPoint: .top, endPoint: .bottom)).frame(width: 14, height: 20)
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(LinearGradient(colors: [Color(red: 0.42, green: 0.22, blue: 0.12), Color(red: 0.22, green: 0.1, blue: 0.05), Color(red: 0.36, green: 0.18, blue: 0.09)], startPoint: .top, endPoint: .bottom)).frame(height: 14)
            Capsule().fill(LinearGradient(colors: [Color(red: 0.72, green: 0.56, blue: 0.25), Color(red: 0.45, green: 0.32, blue: 0.12)], startPoint: .top, endPoint: .bottom)).frame(width: 14, height: 20)
        }
        .shadow(color: Theme.shadowLift, radius: 3, y: 2)
    }
}

/// UI 3.0 极简编辑分节标题（去除竖彩条与渐变淡出线，回归疏朗纯楷与呼吸留白）。
struct SectionLabel: View {
    let title: String; var inset = true
    init(_ title: String, inset: Bool = true) { self.title = title; self.inset = inset }
    var body: some View {
        Text(title)
            .font(Theme.serif(14.2))
            .tracking(1.1)
            .foregroundStyle(Theme.ink2)
            .lineLimit(1)
            .frame(maxWidth: inset ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, inset ? Theme.Layout.sectionInset + 4 : 0)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }
}

// MARK: paper controls — every panel uses these instead of the system controls, so inputs,
// choices and confirmations look the same everywhere.

extension View {
    /// UI 2.0 宣纸精装输入框：亮宣卡面、柔润圆角边线与充足触控高度。
    func paperField(width: CGFloat? = nil) -> some View {
        self.font(Theme.body).foregroundStyle(Theme.ink).tint(Theme.tealInk)
            .padding(.horizontal, 14).frame(width: width).frame(minHeight: 44)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.folioBorder, lineWidth: 0.85))
    }
}

/// A labelled choice from a long list (cultures, provinces): the row shows the current value and
/// opens a parchment list, in place of the system menu.
struct PaperMenu<T: Hashable>: View {
    let title: String
    let items: [(T, String)]
    @Binding var selection: T
    @State private var open = false
    var body: some View {
        Button { GameFeel.shared.tap(); open = true } label: {
            HStack(spacing: 10) {
                Glyph.icon(title, size: 15, fallback: .edict)
                    .frame(width: Theme.Layout.iconGutter, alignment: .center)
                Text(title).font(Theme.body).foregroundStyle(Theme.ink2).lineLimit(1).minimumScaleFactor(0.82)
                Spacer(minLength: 12)
                HStack(spacing: 5) {
                    Text(items.first { $0.0 == selection }?.1 ?? "请选择")
                        .font(Theme.sans(13.5, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    PhosphorIcon(glyph: .chevronRight, size: 11, weight: .light).foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Theme.paperLight, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(Theme.line, lineWidth: 0.85))
                .shadow(color: Theme.shadowSoft, radius: 0, y: 1)
            }
            .padding(.horizontal, 4).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
        .sheet(isPresented: $open) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    SheetHeader(title: title, subtitle: "点一行选定", seal: "选")
                    Group2 {
                        if items.isEmpty { Row(label: title, value: "没有可选项") }
                        ForEach(items.indices, id: \.self) { i in
                            Button {
                                GameFeel.shared.tap()
                                selection = items[i].0
                                open = false
                            } label: {
                                HStack(spacing: 10) {
                                    Text(items[i].1).font(Theme.section).foregroundStyle(items[i].0 == selection ? Theme.tealInk : Theme.ink).lineLimit(1)
                                    Spacer()
                                    if items[i].0 == selection { InkIcon(glyph: .peace, size: 13, weight: 1.8).foregroundStyle(Theme.tealInk) }
                                }
                                .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if i < items.count - 1 { Divider2() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 24)
            }
            .presentationDetents([.medium, .fraction(0.89)])
            .presentationCornerRadius(Theme.Control.cornerSheet)
            .presentationBackground { MemorialPaper() }
            .presentationDragIndicator(.hidden)
            .font(Theme.section)
        }
    }
}

/// 严格像素对齐的宣纸信息行：固定 22pt 左图标槽、左对齐标签、monospacedDigit 右对齐数值、统一 16pt 尾槽，编辑行与只读行基线完全齐平。
struct AlignedMetaRow: View {
    let label: String
    let value: String
    var icon: InkGlyph? = nil
    var valueColor: Color = Theme.ink
    var trailingGlyph: InkGlyph = .brush
    var action: (() -> Void)? = nil

    private var resolvedGlyph: InkGlyph {
        if let icon { return icon }
        if let sym = Glyph.of(label), let g = GameActionLabel.glyph(for: sym) { return g }
        return .edict
    }

    var body: some View {
        if let action {
            Button {
                action()
            } label: {
                rowContent(editable: true)
            }
            .buttonStyle(.giltRow)
        } else {
            rowContent(editable: false)
        }
    }

    private func rowContent(editable: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            InkIcon(glyph: resolvedGlyph, size: 15, weight: 1.65)
                .foregroundStyle(editable ? Theme.tealInk.opacity(0.82) : Theme.ink.opacity(0.72))
                .frame(width: 22, height: 22, alignment: .center)
            Text(label)
                .font(Theme.body)
                .foregroundStyle(Theme.ink2)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 10)
            Text(value)
                .font(Theme.body)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .multilineTextAlignment(.trailing)
            Group {
                if editable {
                    InkIcon(glyph: trailingGlyph, size: 12, weight: 1.75)
                        .foregroundStyle(Theme.tealInk.opacity(0.78))
                } else {
                    Color.clear
                }
            }
            .frame(width: 16, height: 16, alignment: .center)
        }
        .frame(minHeight: 42)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 详情数据未到时的占位：载入中写「载入……」；载入失败写明原因并给「重试」（以前失败也一直停在载入中）。
struct PanelPending: View {
    let failed: Bool
    var reason = "未能载入：世界可能已切换，或此项已不存在。"
    var busy = false
    let retry: () -> Void
    var body: some View {
        if failed {
            VStack(spacing: 10) {
                Text(reason).font(Theme.label).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                Button(action: retry) {
                    Text("重试").font(GiltTokens.Typography.body).foregroundStyle(GiltTokens.Palette.tealInk)
                        .padding(.horizontal, 18).frame(minHeight: GiltTokens.Space.minTouch)
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.card, style: .continuous)
                                .strokeBorder(GiltTokens.Palette.gold, lineWidth: 1.0)
                        )
                }
                .buttonStyle(.giltStandard)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 12)
        } else if busy {
            InkBusy(text: "载入……").frame(maxWidth: 200).frame(maxWidth: .infinity).padding(40)
        } else {
            Text("载入……").font(Theme.body).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }
}

/// The founding progress bar when the fraction is not known yet: an ink track and a vermilion segment.
struct InkBusy: View {
    var text: String? = nil
    var tint: Color = Theme.tealInk
    var track: Color = Theme.ink.opacity(0.1)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slide = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let text { Text(text).font(Theme.label).foregroundStyle(Theme.ink2) }
            GeometryReader { g in
                let span = max(18, g.size.width * 0.35)
                ZStack(alignment: .leading) {
                    Capsule().fill(track)
                    Capsule().fill(tint).frame(width: span).offset(x: reduceMotion ? 0 : (slide ? max(0, g.size.width - span) : 0))
                }
            }
            .frame(height: 4)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(Motion.reveal.repeatForever(autoreverses: true)) { slide = true }
        }
        .onDisappear { slide = false }
    }
}

/// 核心主确认钮（锻打古金/碧金胶囊配 `#1A1205` 深墨字；破坏性朱锈底配 `Theme.onSemanticFill`；禁用态用中性凹槽底、次墨与发丝轮廓）。
struct SealButton: View {
    let title: String
    var busy = false
    var disabled = false
    var destructive = false
    let action: () -> Void
    var body: some View {
        let fg: Color = disabled ? GiltTokens.Palette.secondary : (destructive ? Theme.onSemanticFill : GiltTokens.Palette.amberInk)
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { InkBusy(tint: fg, track: fg.opacity(0.35)).frame(width: 44) }
                Text(title).font(GiltTokens.Typography.numeral(15.5)).tracking(1.4)
                    .lineLimit(nil).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 5)
            .foregroundStyle(fg).frame(maxWidth: .infinity, minHeight: 48)
            .background {
                if disabled {
                    Capsule().fill(GiltTokens.Palette.wash)
                } else if destructive {
                    Capsule().fill(Theme.cinnabarGradient)
                } else {
                    Capsule().fill(GiltTokens.Palette.goldMetallicGradient)
                }
            }
            .clipShape(Capsule())
            .brassGlareSweep(active: !disabled && !busy && !destructive)
            .overlay(
                Capsule().strokeBorder(
                    disabled ? GiltTokens.Palette.hairline : (destructive ? Theme.onSemanticFill.opacity(0.22) : GiltTokens.Palette.onAccent.opacity(0.38)),
                    lineWidth: 0.85
                )
            )
            .shadow(color: (disabled || destructive) ? Color.clear : GiltTokens.Palette.amber.opacity(0.20), radius: 12, y: 4)
        }
        .buttonStyle(.giltPrimary).disabled(disabled || busy)
    }
}

/// Label, seal-red track and value on one line. The thumb is vermilion on the same ink bar as founding.
struct PaperSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var minimumTrackWidth: CGFloat = 96
    var step: Double? = nil
    var onEditingChanged: ((Bool) -> Void)? = nil
    let format: (Double) -> String
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var caption: some View {
        HStack(spacing: 6) {
            Glyph.icon(title, size: 13).frame(width: 16, alignment: .center)
            Text(title).font(Theme.body).foregroundStyle(Theme.ink2)
        }
    }
    private var readout: some View {
        ZStack(alignment: .trailing) {
            // Reserve both endpoint widths. A new digit should never push the track under the finger.
            Text(verbatim: format(range.lowerBound)).hidden().accessibilityHidden(true)
            Text(verbatim: format(range.upperBound)).hidden().accessibilityHidden(true)
            Text(verbatim: format(value)).contentTransition(reduced ? .identity : .numericText(value: value))
        }
        .font(Theme.numeral(16)).foregroundStyle(Theme.ink)
        .lineLimit(1).minimumScaleFactor(0.78).fixedSize(horizontal: true, vertical: true)
    }
    private var track: some View {
        PaperTrack(value: $value, range: range, step: step, onEditingChanged: onEditingChanged)
    }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                caption.fixedSize(horizontal: true, vertical: false)
                track.frame(minWidth: minimumTrackWidth)
                readout
            }
            VStack(spacing: 0) {
                HStack(spacing: 8) { caption; Spacer(minLength: 2); readout }
                track
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { direction in
            let delta = step ?? max((range.upperBound - range.lowerBound) / 20, 0.0001)
            let next = value + (direction == .increment ? delta : -delta)
            let bounded = min(range.upperBound, max(range.lowerBound, next))
            guard bounded != value else { return }
            onEditingChanged?(true)
            value = bounded
            onEditingChanged?(false)
        }
    }
}

enum PaperScale {
    static func value(x: Double, width: Double, thumb: Double, range: ClosedRange<Double>, step: Double?) -> Double? {
        let span = range.upperBound - range.lowerBound
        guard x.isFinite, width.isFinite, thumb.isFinite, thumb >= 0, width > thumb, span > 0, span.isFinite else { return nil }
        let fraction = (x - thumb * 0.5) / (width - thumb)
        if fraction <= 0 { return range.lowerBound }
        if fraction >= 1 { return range.upperBound }
        let delta = fraction * span
        guard let step, step > 0, step.isFinite, (delta / step).isFinite else { return range.lowerBound + delta }
        let aligned = (delta / step).rounded() * step
        // An uneven final step still needs to reach the true upper bound.
        if span - delta < abs(aligned - delta) { return range.upperBound }
        return max(range.lowerBound, min(range.upperBound, range.lowerBound + aligned))
    }
}

/// A graduated scale shares the same endpoint geometry with the touch recognizer.
struct PaperTrack: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    var onEditingChanged: ((Bool) -> Void)?
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let thumb: CGFloat = 15
    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }
    var body: some View {
        GeometryReader { g in
            let width = max(g.size.width, 1)
            let x = max(0, width - thumb) * CGFloat(fraction)
            ZStack(alignment: .leading) {
                Canvas { context, size in
                    let length = max(0, size.width - thumb)
                    guard length > 30 else { return }
                    let span = range.upperBound - range.lowerBound
                    let count: Int
                    if let step, step > 0, (2...20).contains(span / step),
                       abs((span / step).rounded() - span / step) < 0.0001,
                       Double(length) / (span / step) >= 6 {
                        count = Int((span / step).rounded())
                    } else { count = length > 132 ? 10 : 4 }
                    for index in 0...count {
                        let px = thumb / 2 + length * CGFloat(index) / CGFloat(count)
                        let distance = abs(px - x - thumb / 2)
                        let focus = dragging && !reduced ? max(0, 1 - distance / 24) : 0
                        let height: CGFloat = (index == 0 || index == count || index * 2 == count ? 8 : 4) + 5 * focus
                        context.fill(Path(CGRect(x: px - 0.5, y: size.height/2 - height/2, width: 1, height: height)),
                                     with: .color(Theme.ink2.opacity(dragging ? 0.52 : 0.30)))
                    }
                }
                .allowsHitTesting(false)
                Rectangle().fill(Theme.hairline).frame(height: dragging ? 2.5 : 1.5)
                Rectangle().fill(Theme.teal).frame(width: x + thumb / 2, height: dragging ? 3.5 : 2.5)
                ZStack {
                    Circle()
                        .fill(Theme.teal.opacity(dragging ? 0.22 : 0))
                        .frame(width: dragging ? 26 : 15, height: dragging ? 26 : 15)
                    Circle()
                        .fill(Theme.teal)
                        .frame(width: thumb, height: thumb)
                        .overlay(Circle().stroke(Theme.folioSurface, lineWidth: 2))
                        .scaleEffect(dragging && !reduced ? 1.15 : 1.0)
                }
                .frame(width: thumb, height: thumb)
                .offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .animation(reduced ? nil : .spring(response: 0.28, dampingFraction: 0.84), value: dragging)
            .overlay {
                PaperTrackTouchOverlay(
                    onTap: { x in
                        onEditingChanged?(true)
                        write(x, width: width)
                        onEditingChanged?(false)
                    },
                    onDragChanged: { x in
                        if !dragging { dragging = true; onEditingChanged?(true) }
                        write(x, width: width)
                    },
                    onDragEnded: { x in
                        if let x { write(x, width: width) }
                        dragging = false
                        onEditingChanged?(false)
                    }
                )
            }
        }
        .frame(height: 44)
    }
    private func write(_ location: CGFloat, width: CGFloat) {
        guard let next = PaperScale.value(x: Double(location), width: Double(width), thumb: Double(thumb),
                                          range: range, step: step), next != value else { return }
        value = next
    }
}

/// UIKit 方向感知滑轨触控层：水平拖动与点击即时调值，竖向滑动彻底放行给外层 ScrollView，永不卡滞页面上下滚动。
private struct PaperTrackTouchOverlay: UIViewRepresentable {
    let onTap: (CGFloat) -> Void
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = true
        v.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)
        v.addGestureRecognizer(tap)
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PaperTrackTouchOverlay
        init(parent: PaperTrackTouchOverlay) { self.parent = parent }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let vel = pan.velocity(in: view)
            return abs(vel.x) >= abs(vel.y) * 0.9
        }

        @objc func handlePan(_ g: UIPanGestureRecognizer) {
            guard let view = g.view else { return }
            let x = g.location(in: view).x
            switch g.state {
            case .began, .changed:
                parent.onDragChanged(x)
            case .ended:
                parent.onDragEnded(x)
            case .cancelled, .failed:
                parent.onDragEnded(nil)
            default: break
            }
        }

        @objc func handleTap(_ g: UITapGestureRecognizer) {
            guard let view = g.view, g.state == .ended else { return }
            parent.onTap(g.location(in: view).x)
        }
    }
}

// MARK: 统一卡片、轻量进度条与标签

/// Gilt Frontispiece 刊印刻线进度条（1pt `#E3E2DD` 轨道 + 2pt 齐头深哑金/语义细线，零粗厚圆管与二次布局抖动）。
struct InkBar: View {
    let fraction: Double
    var color: Color = Theme.goldDeep
    var track: Color = Theme.hairline
    var height: CGFloat = 2.5
    var gradient = false
    var body: some View {
        let clamped = min(1, max(0, fraction.isFinite ? fraction : 0))
        let fillHeight = max(2.0, min(height, 3.0))
        ZStack(alignment: .leading) {
            Capsule(style: .continuous).fill(track).frame(height: max(2.0, fillHeight * 0.72))
            if clamped > 0.001 {
                Capsule(style: .continuous)
                    .fill(color)
                    .frame(height: fillHeight)
                    .scaleEffect(x: max(0.015, clamped), y: 1, anchor: .leading)
            }
        }
        .frame(height: max(fillHeight, 4))
    }
}

extension View {
    /// 极简古籍平铺分区：去除厚重灰底圆角盒与阴影，仅在宣纸面以 1px 淡墨上下细线界定留白。
    func paperCard(tint: Color? = nil) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(tint == Theme.seal ? Theme.seal.opacity(0.35) : Theme.hairline).frame(height: 0.75)
            self
            Rectangle().fill(Theme.hairline).frame(height: 0.75)
        }
    }
}

/// 苹果胶囊式三色轻量标签（统一 `Capsule(style: .continuous)` + 轻透底晕 + 细腻描边，全站所有页面共享）。
struct PaperTag: View {
    let text: String
    var color: Color = Theme.tealInk
    var size: CGFloat = 11.5
    var body: some View {
        let isAccent = (color == Theme.seal || color == Theme.danger)
        let fg = isAccent ? Theme.seal : (color == Theme.tealInk ? Theme.tealInk : Theme.ink2)
        let bg = isAccent ? Theme.seal.opacity(0.10) : (color == Theme.tealInk ? Theme.tealWash : Theme.wash.opacity(0.75))
        Text(text)
            .font(Theme.sans(size, weight: isAccent ? .medium : .regular))
            .foregroundStyle(fg)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 2.5)
            .background(bg, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isAccent ? Theme.seal.opacity(0.36) : Theme.hairline.opacity(0.85), lineWidth: 0.7)
            )
    }
}


// MARK: 长按菜单与页内提示

struct PressMenuItem: Identifiable { let id = UUID(); let title: String; let symbol: String; var destructive = false; let action: () -> Void }
struct PressMenu: Identifiable { let id = UUID(); let title: String; var subtitle: String? = nil; let items: [PressMenuItem] }
/// A long press also ends as a tap on the row's button: the button asks this first.
enum PressGuard {
    static var fired = false
    static func consume() -> Bool { defer { fired = false }; return fired }
}
/// 长按菜单：仅在手指静止长按超过 0.42 秒（允许微抖 8pt）时触发，绝不在落指瞬间拦截 ScrollView 上下滑动。
private struct LongPressLift: ViewModifier {
    let menu: () -> PressMenu?
    let present: (PressMenu) -> Void
    func body(content: Content) -> some View {
        content
            .onLongPressGesture(minimumDuration: 0.42, maximumDistance: 8) {
                guard let m = menu() else { return }
                PressGuard.fired = true
                GameFeel.shared.tap()
                present(m)
            }
    }
}
private struct PressMenuCard: View {
    let menu: PressMenu
    let close: () -> Void
    @Binding var dragProgress: CGFloat
    @State private var shown = false
    @State private var dragY: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(menu.title).font(Theme.section).foregroundStyle(Theme.ink).tracking(1).lineLimit(1)
                if let s = menu.subtitle { Text(s).font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(2) }
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)
            ForEach(Array(menu.items.enumerated()), id: \.element.id) { i, item in
                Divider2()
                Button { GameFeel.shared.tap(); close(); item.action() } label: {
                    HStack(spacing: 12) {
                        InkIcon(glyph: GameActionLabel.glyph(for: item.symbol) ?? .edict, size: 16, weight: 1.75)
                            .foregroundStyle(item.destructive ? Theme.seal : Theme.ink).frame(width: 22)
                        Text(item.title).font(Theme.section).foregroundStyle(item.destructive ? Theme.seal : Theme.ink)
                        Spacer()
                        InkIcon(glyph: .chevronRight, size: 11, weight: 1.7).foregroundStyle(Theme.ink2.opacity(0.5))
                    }
                    .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                // The rows settle in one after another with spring physics.
                .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 10)
                .animation(Motion.panel.delay(0.025 * Double(i)), value: shown)
            }
        }
        .background(MemorialPaper(rules: false, fullBleed: false).clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous).strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 0.95))
        .overlay(alignment: .top) { Capsule().fill(Theme.seal.opacity(0.7)).frame(width: 40, height: 4).padding(.top, 7) }
        .shadow(color: Theme.shadowLift, radius: 22, y: 10)
        .padding(.horizontal, 32)
        // 手势物理（Emil Kowalski /gestures）：下滑 1:1 跟手关闭，上拉橡皮筋阻尼回弹
        .offset(y: dragY)
        .scaleEffect(1 - min(0.06, max(0, dragY / 1400)))
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { v in
                    let dy = v.translation.height
                    if dy >= 0 {
                        dragY = dy
                        dragProgress = min(1, dy / 180)
                    } else {
                        // 上拉橡皮筋阻力：平方根阻尼，既有弹性又不跑飞
                        dragY = -sqrt(abs(dy)) * 3.4
                        dragProgress = 0
                    }
                }
                .onEnded { v in
                    let projected = v.predictedEndTranslation.height
                    if dragY > 85 || projected > 165 {
                        GameFeel.shared.tap()
                        withAnimation(Motion.tap) { dragY = 260; dragProgress = 1 }
                        close()
                    } else {
                        withAnimation(Motion.panel) { dragY = 0; dragProgress = 0 }
                    }
                }
        )
        .onAppear { shown = true; dragY = 0; dragProgress = 0 }
    }
}
private struct PressMenuHost: ViewModifier {
    @Binding var menu: PressMenu?
    @State private var dragProgress: CGFloat = 0
    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if let m = menu {
                    GiltTokens.Palette.mapScrim.opacity(max(0.04, 0.44 * (1 - Double(dragProgress) * 0.8))).ignoresSafeArea()
                        .onTapGesture { dismiss() }.transition(.opacity)
                    PressMenuCard(menu: m, close: dismiss, dragProgress: $dragProgress).id(m.id)
                        .transition(.scale(scale: 0.90).combined(with: .opacity))
                }
            }
            .animation(Motion.panel, value: menu?.id)
        }
    }
    private func dismiss() { menu = nil; dragProgress = 0; PressGuard.fired = false }
}

// MARK: 深度数据动效组件（双边好感仪、政局风险仪、四角物理吸附悬浮局势珠）

/// 双边外交好感仪（-100…+100）：中轴零点，亲善青玉向右伸展，敌视朱砂向左伸展，数值变动丝滑弹簧过渡。
struct OpinionGauge: View {
    let score: Int
    var height: CGFloat = 6
    var body: some View {
        let clamped = max(-100, min(100, score))
        let frac = CGFloat(abs(clamped)) / 100.0
        let positive = clamped >= 0
        GeometryReader { g in
            let half = g.size.width / 2
            ZStack(alignment: .center) {
                Capsule().fill(Theme.ink.opacity(0.09))
                if clamped != 0 {
                    let barW = max(3, half * frac)
                    RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                        .fill(positive ? Theme.jade : Theme.seal)
                        .frame(width: barW, height: height)
                        .offset(x: positive ? barW / 2 : -barW / 2)
                        .animation(Motion.panel, value: clamped)
                }
                Rectangle().fill(Theme.ink.opacity(0.35)).frame(width: 1.2, height: height + 3)
            }
        }
        .frame(height: height)
    }
}

/// 政局安定与政变风险双态仪：低风险青玉沉稳，高风险朱砂脉动示警。
struct StabilityRiskMeter: View {
    let stability: Int
    let risk: Int
    let level: String
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tone: Color {
        risk >= 68 ? Theme.seal : risk >= 44 ? Theme.gold : Theme.jade
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(tone).frame(width: 7, height: 7)
                        .scaleEffect(risk >= 44 && pulse && !reduceMotion ? 1.38 : 1)
                        .opacity(risk >= 44 && pulse && !reduceMotion ? 0.55 : 1)
                    Text("政局 · \(level)").font(Theme.body).foregroundStyle(Theme.ink)
                }
                Spacer()
                Text("安定 \(stability) · 变局风险 \(risk)%").font(Theme.caption).foregroundStyle(risk >= 44 ? tone : Theme.ink2).monospacedDigit()
            }
            InkBar(fraction: Double(max(0, min(100, risk))) / 100.0, color: tone, height: 5.5, gradient: true)
                .animation(Motion.panel, value: risk)
        }
        .onAppear {
            guard !reduceMotion, risk >= 44 else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onDisappear { pulse = false }
    }
}

/// 精致可隐藏的四角吸附局势浮印：收起时为一枚小巧朱墨印章（战事时亮出微徽），轻点展开战况/外交/回放/启停/倍速与一键隐藏。
struct FloatingTacticalPill: View {
    @ObservedObject var model: GameModel
    let openWars: () -> Void
    let openDiplomacy: () -> Void
    let openReplay: () -> Void
    let onHide: () -> Void
    let landscape: Bool

    private enum Corner: Int { case topLeading, topTrailing, bottomLeading, bottomTrailing }
    @State private var corner: Corner = .bottomTrailing
    @State private var expanded = false
    @State private var dragOffset: CGSize = .zero
    @State private var dragging = false

    private func anchor(in size: CGSize, safe: EdgeInsets) -> (CGPoint, Int) {
        let padX: CGFloat = landscape ? max(safe.leading + 76, 86) : Theme.Control.screenInset
        let trailPad: CGFloat = landscape ? max(safe.trailing + 16, 20) : Theme.Control.screenInset
        let topY: CGFloat = safe.top + (landscape ? 64 : 68)
        let botY: CGFloat = max(topY + 64, size.height - safe.bottom - (landscape ? 54 : 134))
        let available = size.width - padX - trailPad
        let columns = expanded ? (available >= 8 * GiltTokens.Space.minTouch + 12 ? 8 : 4) : 1
        let pillW = CGFloat(columns) * GiltTokens.Space.minTouch + 12
        let leftX = padX + pillW / 2
        let rightX = max(leftX, size.width - trailPad - pillW / 2)
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        let extra = columns == 4 ? GiltTokens.Space.minTouch / 2 : 0
        return (CGPoint(x: leading ? leftX : rightX, y: top ? topY + extra : botY - extra), columns)
    }

    var body: some View {
        GeometryReader { g in
            let wars = model.state?.wars.count ?? 0
            let (pos, columns) = anchor(in: g.size, safe: g.safeAreaInsets)
            pillContent(wars: wars, columns: columns)
                .gesture(dragGesture(pos: pos, size: g.size))
                .position(x: pos.x + dragOffset.width, y: pos.y + dragOffset.height)
                .animation(Motion.panel, value: expanded)
        }
        .coordinateSpace(name: "tacticalPillSpace")
        .ignoresSafeArea()
    }

    private func pillContent(wars: Int, columns: Int) -> some View {
        let strokeColor = wars > 0 ? Theme.seal.opacity(0.4) : Theme.ink.opacity(0.16)
        let shadowColor = GiltTokens.Palette.mapScrim.opacity(dragging ? 0.30 : 0.18)
        let shape = RoundedRectangle(cornerRadius: columns == 4 ? GiltTokens.Radius.hud : 28, style: .continuous)
        let cell = GridItem(.fixed(GiltTokens.Space.minTouch), spacing: 0)
        return LazyVGrid(columns: Array(repeating: cell, count: columns), spacing: 0) {
            toggleSealButton(wars: wars)
            if expanded {
                expandedTools(wars: wars)
            }
        }
        .frame(width: CGFloat(columns) * GiltTokens.Space.minTouch)
        .padding(6)
        .background(Theme.paper2.opacity(0.96), in: shape)
        .overlay(shape.strokeBorder(strokeColor, lineWidth: 0.9))
        .shadow(color: shadowColor, radius: dragging ? 12 : 7, y: dragging ? 5 : 2.5)
        .scaleEffect(dragging ? 1.05 : 1.0)
        .contentShape(Rectangle())
    }

    private func toggleSealButton(wars: Int) -> some View {
        let badgeText = "\(min(99, wars))"
        return Button {
            GameFeel.shared.tap()
            withAnimation(Motion.panel) { expanded.toggle() }
        } label: {
            ZStack(alignment: .topTrailing) {
                ArtEmblem(image: wars > 0 ? BundleArt.heraldWar : BundleArt.heraldEdict, size: 26, fallback: wars > 0 ? .war : .edict)
                    .rotationEffect(.degrees(expanded ? -12 : 0))
                if !expanded && wars > 0 {
                    Text(badgeText)
                        .font(Theme.kai(9)).foregroundStyle(Theme.onAccent).monospacedDigit()
                        .padding(.horizontal, 4).frame(minWidth: 15).frame(height: 14)
                        .background(Theme.commandSurface, in: Capsule())
                        .overlay(Capsule().stroke(Theme.paper2, lineWidth: 1))
                        .offset(x: 5, y: -4)
                }
            }
            .padding(6)
            .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.giltRow)
    }

    @ViewBuilder
    private func expandedTools(wars: Int) -> some View {
        pillButton(tint: Theme.seal) {
            if model.playing { model.pause() } else { model.play() }
        } content: {
            InkIcon(glyph: model.playing ? .pause : .play, size: 13, weight: 1.9)
        }
        pillButton(tint: model.speed > 1 ? Theme.seal : Theme.ink) {
            model.cycleSpeed()
        } content: {
            Text("\(model.speed)×").font(Theme.caption).monospacedDigit()
        }
        pillButton(tint: wars > 0 ? Theme.seal : Theme.ink) {
            withAnimation(Motion.tap) { expanded = false }
            openWars()
        } content: {
            InkIcon(glyph: .war, size: 14, weight: 1.75)
        }
        pillButton(tint: Theme.jade) {
            withAnimation(Motion.tap) { expanded = false }
            openDiplomacy()
        } content: {
            InkIcon(glyph: .diplomacy, size: 14, weight: 1.75)
        }
        pillButton(tint: Theme.ink) {
            withAnimation(Motion.tap) { expanded = false }
            openReplay()
        } content: {
            InkIcon(glyph: .replay, size: 14, weight: 1.75)
        }
        pillButton(tint: model.controller.play.directorCruise ? Theme.seal : Theme.ink2) {
            model.controller.play.directorCruise.toggle()
            model.notice = model.controller.play.directorCruise ? "已开启观战巡弋导演镜头（推演中自动巡礼大战前线）" : "已关闭观战巡弋导演镜头"
        } content: {
            InkIcon(glyph: .locate, size: 14, weight: 1.75)
        }
        .accessibilityLabel("观战巡弋导演镜头")
        pillButton(tint: Theme.ink2) {
            withAnimation(Motion.tap) { expanded = false }
            onHide()
        } content: {
            InkIcon(glyph: .eye, size: 13, weight: 1.65)
        }
        .accessibilityLabel("隐藏局势浮印")
    }

    private func dragGesture(pos: CGPoint, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("tacticalPillSpace"))
            .onChanged { v in
                dragging = true
                dragOffset = v.translation
            }
            .onEnded { v in
                let projectedX = pos.x + v.predictedEndTranslation.width
                let projectedY = pos.y + v.predictedEndTranslation.height
                let isRight = projectedX >= size.width / 2
                let isBottom = projectedY >= size.height / 2
                let next: Corner = isBottom ? (isRight ? .bottomTrailing : .bottomLeading) : (isRight ? .topTrailing : .topLeading)
                GameFeel.shared.tap()
                withAnimation(Motion.panel) {
                    corner = next
                    dragOffset = .zero
                    dragging = false
                }
            }
    }

    private func pillButton<C: View>(tint: Color, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button {
            GameFeel.shared.tap()
            action()
        } label: {
            content().foregroundStyle(tint)
                .padding(.horizontal, 6).padding(.vertical, 6)
                .frame(minWidth: GiltTokens.Space.minTouch, minHeight: GiltTokens.Space.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}
/// A message inside a page (the game's own toast sits under a full-height sheet, where nothing showed).
private struct PaperToastHost: ViewModifier {
    @Binding var text: String?
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                ZStack {
                    if let text {
                        HStack(spacing: 8) {
                            ArtEmblem(image: BundleArt.heraldEdict, size: 20, fallback: .edict)
                            Text(text).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous)
                                .strokeBorder(GiltTokens.Palette.cardTopRim, lineWidth: 1)
                        )
                        .shadow(color: Theme.shadowLift, radius: 10, y: 4)
                        .padding(.horizontal, 28).padding(.top, 10)
                        .id(text)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onTapGesture { self.text = nil }
                    }
                }
                .animation(Motion.tap, value: text)
            }
            .task(id: text) {
                guard text != nil else { return }
                try? await Task.sleep(nanoseconds: 2_400_000_000)
                if !Task.isCancelled { text = nil }
            }
    }
}
extension View {
    func pressMenu(_ menu: @escaping () -> PressMenu?, present: @escaping (PressMenu) -> Void) -> some View { modifier(LongPressLift(menu: menu, present: present)) }
    func pressMenuHost(_ menu: Binding<PressMenu?>) -> some View { modifier(PressMenuHost(menu: menu)) }
    func paperToast(_ text: Binding<String?>) -> some View { modifier(PaperToastHost(text: text)) }
}

/// 御案天下大势悬浮小笺（可在「设置 › 地图显示」自由开启/关闭）：
/// 展示当前列强版图占比色带、前三强州数（点击直飞都城）、头号战事及观战巡弋快捷开关。
struct ScrollPowerPlacard: View {
    @ObservedObject var model: GameModel
    let onOpenNation: (Int) -> Void
    let onHide: () -> Void

    private func standings(_ state: GameState, nationCount: Int) -> (alive: Int, powers: [Int]) {
        var alive = 0
        var powers = [Int]()
        powers.reserveCapacity(7)
        for n in state.nations.indices.prefix(nationCount) {
            let nation = state.nations[n]
            guard nation.alive, nation.provinces > 0 else { continue }
            alive += 1
            let place = powers.firstIndex { state.nations[$0].provinces < nation.provinces } ?? powers.endIndex
            guard place < 6 else { continue }
            powers.insert(n, at: place)
            if powers.count > 6 { powers.removeLast() }
        }
        return (alive, powers)
    }

    var body: some View {
        if let map = model.map, let state = model.state {
            let total = max(1, map.meta.provinces.count)
            let nations = map.meta.nations
            let standing = standings(state, nationCount: nations.count)
            // 战役在首领缺失时会用 -1 表示该国，且地图与推演快照可能短暂处于不同版本。
            let hotWar = state.wars.first { nations.indices.contains($0.attacker) && nations.indices.contains($0.defender) }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    ArtEmblem(image: BundleArt.compassRose, size: 20, fallback: .views)
                    Text("天下大势 · 存世 \(standing.alive) 国")
                        .font(Theme.caption).foregroundStyle(Theme.ink).monospacedDigit()
                    if let w = hotWar {
                        Text("· \(MapLayers.stateLabel(nations[w.attacker].name, full: false))⚔\(MapLayers.stateLabel(nations[w.defender].name, full: false))")
                            .font(Theme.caption).foregroundStyle(Theme.seal).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        GameFeel.shared.tap()
                        model.controller.play.directorCruise.toggle()
                        model.notice = model.controller.play.directorCruise ? "已开启观战巡弋导演镜头" : "已关闭观战巡弋导演镜头"
                    } label: {
                        HStack(spacing: 3) {
                            InkIcon(glyph: .locate, size: 11, weight: 1.8)
                            Text(model.controller.play.directorCruise ? "巡弋中" : "巡弋").font(Theme.caption)
                        }
                        .foregroundStyle(model.controller.play.directorCruise ? Theme.onSemanticFill : Theme.jade)
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(model.controller.play.directorCruise ? Theme.jade : Theme.jade.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.giltRow)

                    CardCloseButton(action: onHide)
                }

                // 列强版图占比色带
                GeometryReader { g in
                    let width = g.size.width.isFinite ? max(0, g.size.width) : 0
                    HStack(spacing: 1) {
                        ForEach(standing.powers, id: \.self) { n in
                            let share = CGFloat(min(total, state.nations[n].provinces)) / CGFloat(total)
                            Rectangle()
                                .fill(Names.color(nations[n].color))
                                .frame(width: min(width, max(4, width * share)))
                        }
                        Spacer(minLength: 0)
                    }
                    .background(Theme.ink.opacity(0.10))
                    .clipShape(Capsule())
                }
                .frame(height: 5)

                // 前三强可点击快捷题签
                HStack(spacing: 8) {
                    let safeTotal = max(1, total)
                    ForEach(standing.powers.prefix(3), id: \.self) { n in
                        let meta = nations[n]
                        let pct = Int((Double(min(safeTotal, state.nations[n].provinces)) / Double(safeTotal) * 100).rounded())
                        let capital = map.meta.cities.indices.contains(meta.capital) ? map.meta.cities[meta.capital] : nil
                        Button {
                            GameFeel.shared.tap()
                            if let c = capital, c.x.isFinite, c.y.isFinite {
                                model.controller.showPlace(x: Double(c.x), y: Double(c.y))
                            } else {
                                onOpenNation(n)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Circle().fill(Names.color(meta.color)).frame(width: 6.5, height: 6.5)
                                Text("\(MapLayers.stateLabel(meta.name, full: false)) \(state.nations[n].provinces)州(\(pct)%)")
                                    .font(Theme.caption).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1)
                            }
                        }
                        .buttonStyle(.giltRow)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: 360)
            .glass(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
        }
    }
}

/// Read the hosting window once at attachment and on actual inset changes.
/// Dragging a sheet must not search every scene for an unrelated key window.
private struct DrawerWindowInsets: UIViewRepresentable {
    @Binding var top: CGFloat

    final class Probe: UIView {
        var changed: ((CGFloat) -> Void)?
        private var last: CGFloat?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            last = nil
            measure()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        private func measure() {
            guard let window else { return }
            let inset = window.safeAreaInsets.top
            guard inset != last else { return }
            last = inset
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window, self.last == inset else { return }
                self.changed?(inset)
            }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.changed = { [binding = $top] value in binding.wrappedValue = value }
        return view
    }

    func updateUIView(_ uiView: Probe, context: Context) {
        uiView.changed = { [binding = $top] value in binding.wrappedValue = value }
    }
}

/// Half-height sheets need no extra space. Only update the spacer when the
/// snapped overlap with this window's status area changes by a visible point.
struct SheetTopSafeClearance: View {
    @State private var extraTop: CGFloat = 0
    @State private var top: CGFloat = 0

    var body: some View {
        Color.clear
            .frame(height: extraTop)
            .background { DrawerWindowInsets(top: $top) }
            .background {
                GeometryReader { geo in
                    let needed = DrawerPresentationPolicy.padding(top: top, minY: geo.frame(in: .global).minY)
                    Color.clear.onChange(of: needed, initial: true) { _, value in
                        if abs(value - extraTop) >= 1 || (value == 0 && extraTop != 0) { extraTop = value }
                    }
                }
            }
    }
}

// MARK: - 叛乱模式三段式宋韵选择器（关闭叛乱 / 历史拟真 / 经典乱世）

/// 统一叛乱设置控件：支持卡片模式（新世界向导）与紧凑三段条模式（历史剧本 / 世界编辑）。
struct RebelModeSelector: View {
    @Binding var selection: String
    var compact: Bool = false
    var disabled: Bool = false
    var onSelect: ((String) -> Void)? = nil

    private struct Option: Identifiable {
        let id: String
        let title: String
        let shortNote: String
    }

    private static let options: [Option] = [
        Option(id: "off", title: "关闭叛乱", shortNote: "零民变分裂 · 纯粹国战"),
        Option(id: "historical", title: "历史拟真", shortNote: "仅危亡起事 · 零开局内爆"),
        Option(id: "classic", title: "经典乱世", shortNote: "原作高发叛乱与割据"),
    ]

    var body: some View {
        if compact {
            HStack(spacing: 4) {
                ForEach(Self.options) { opt in
                    let on = selection == opt.id
                    Button {
                        guard !disabled else { return }
                        GameFeel.shared.tap()
                        if let onSelect {
                            onSelect(opt.id)
                        } else {
                            withAnimation(Motion.tap) { selection = opt.id }
                        }
                    } label: {
                        Text(opt.title)
                            .font(Theme.label)
                            .foregroundStyle(on ? Theme.tealInk : Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(on ? Theme.mark : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                    }
                    .buttonStyle(.giltRow)
                    .disabled(disabled)
                }
            }
            .padding(3)
            .background(Theme.wash.opacity(0.62), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
            .opacity(disabled ? 0.55 : 1.0)
        } else {
            HStack(spacing: 8) {
                ForEach(Self.options) { opt in
                    let on = selection == opt.id
                    Button {
                        guard !disabled else { return }
                        GameFeel.shared.tap()
                        if let onSelect {
                            onSelect(opt.id)
                        } else {
                            withAnimation(Motion.tap) { selection = opt.id }
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Text(opt.title)
                                .font(Theme.serif(14.5))
                                .foregroundStyle(on ? Theme.onAccent : Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(opt.shortNote)
                                .font(Theme.sans(10.5))
                                .foregroundStyle(on ? Theme.tealInk.opacity(0.84) : Theme.ink2)
                                .lineLimit(2)
                                .minimumScaleFactor(0.76)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 62)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 8)
                        .background(on ? Theme.mark : Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(on ? Color.clear : Theme.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(PressStyle())
                    .disabled(disabled)
                }
            }
            .opacity(disabled ? 0.55 : 1.0)
        }
    }
}

// MARK: - 时代军制 · 工业与战略核威慑（HOI4 战略与核武界面）

struct NuclearStrategicInfo: Decodable, Equatable {
    let eraId: String
    let eraTitle: String
    let eraWeapons: String
    let worldTension: Int
    let ic: Int
    let warSupport: Int
    let airPower: Int
    let mobilization: String
    let nuclearUnlocked: Bool
    let reactors: Int
    let nukeProgress: Int
    let nukes: Int
    let nukesHit: Int
    let reactorCost: Int

    private enum CodingKeys: String, CodingKey {
        case eraId, eraTitle, eraWeapons, worldTension, ic, warSupport, airPower
        case mobilization, nuclearUnlocked, reactors, nukeProgress, nukes, nukesHit, reactorCost
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func intVal(_ key: CodingKeys, default def: Int = 0) -> Int {
            if let i = try? c.decodeIfPresent(Int.self, forKey: key) { return i }
            if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(d.rounded()) }
            return def
        }
        eraId = (try? c.decodeIfPresent(String.self, forKey: .eraId)) ?? ""
        eraTitle = (try? c.decodeIfPresent(String.self, forKey: .eraTitle)) ?? "古典军制时代"
        eraWeapons = (try? c.decodeIfPresent(String.self, forKey: .eraWeapons)) ?? ""
        worldTension = intVal(.worldTension)
        ic = intVal(.ic)
        warSupport = intVal(.warSupport)
        airPower = intVal(.airPower)
        mobilization = (try? c.decodeIfPresent(String.self, forKey: .mobilization)) ?? "civilian"
        nuclearUnlocked = (try? c.decodeIfPresent(Bool.self, forKey: .nuclearUnlocked)) ?? false
        reactors = intVal(.reactors)
        nukeProgress = intVal(.nukeProgress)
        nukes = intVal(.nukes)
        nukesHit = intVal(.nukesHit)
        reactorCost = intVal(.reactorCost, default: 800)
    }

    static func decode(from data: Data?) -> NuclearStrategicInfo? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(NuclearStrategicInfo.self, from: data)
    }

    var normalizedMobilization: String {
        let lower = mobilization.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("total") || lower.contains("全面") { return "total" }
        if lower.contains("war") || lower.contains("战时") { return "war_economy" }
        if lower.contains("early") || lower.contains("早期") { return "early" }
        return "civilian"
    }
}

/// 宋韵「时代军制 · 工业与战略核威慑」指令卡（用于国家军事页与全局军情总览）。
struct StrategicNuclearCard: View {
    @ObservedObject var model: GameModel
    let map: WorldMap
    let state: GameState
    let nation: Int
    let alive: Bool
    var refreshNonce: Int = 0
    var onPickProvince: ((String, @escaping (Int) -> Void) -> Void)? = nil
    var onFocusProvince: ((Int) -> Void)? = nil
    let onToast: (String) -> Void
    var onDidMutate: (() async -> Void)? = nil

    private struct MobLevel: Identifiable {
        let id: String
        let label: String
    }

    private static let mobLevels: [MobLevel] = [
        MobLevel(id: "civilian", label: "民用经济"),
        MobLevel(id: "early", label: "早期动员"),
        MobLevel(id: "war_economy", label: "战时经济"),
        MobLevel(id: "total", label: "全面总动员"),
    ]

    @State private var info: NuclearStrategicInfo?
    @State private var busy = false
    @State private var localNonce = 0
    @State private var pickingTargetSheet = false
    @State private var confirmStrikeProvince: Int? = nil

    private var strikeCandidates: [Int] {
        let enemySet: Set<Int> = state.nations.indices.contains(nation) ? Set(state.nations[nation].enemies) : []
        return state.owners.indices
            .filter { p in
                guard p < map.meta.provinces.count else { return false }
                let owner = state.owners[p]
                return owner >= 0 && owner != nation
            }
            .sorted { a, b in
                let ea = enemySet.contains(state.owners[a]) ? 1 : 0
                let eb = enemySet.contains(state.owners[b]) ? 1 : 0
                if ea != eb { return ea > eb }
                return a < b
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let data = info {
                let natState = state.nations.indices.contains(nation) ? state.nations[nation] : nil
                let eraObj = HistoricalEra(rawValue: data.eraId) ?? .medieval
                let isCold = eraObj.isColdWeaponEra
                let isAir = eraObj.isModernAirEra
                let eraMobLevels: [MobLevel] = isCold ? [
                    MobLevel(id: "civilian", label: "休养生息"),
                    MobLevel(id: "early", label: "郡国征召"),
                    MobLevel(id: "war_economy", label: "战时厉兵"),
                    MobLevel(id: "total", label: "举国皆兵"),
                ] : Self.mobLevels
                SectionLabel(data.nuclearUnlocked ? "时代军制 · 工业与战略核威慑" : (isCold ? "时代军制 · 兵工与总动员" : "时代军制 · 工业与战时动员"))
                Group2 {
                    VStack(alignment: .leading, spacing: 12) {
                        // 1. 时代抬头与本国真实主力装备谱系（v12.0.0 按本国科技/工业/空优分列，告别全员同款航母原子弹）
                        let milTier = natState?.milTech ?? 2
                        let navTier = natState?.navTech ?? 2
                        let nationWeapons = UnitKinds.nationEquipmentSummary(
                            era: eraObj,
                            milTech: milTier,
                            navTech: navTier,
                            ic: data.ic,
                            airPower: data.airPower
                        )
                        HStack(alignment: .center, spacing: 10) {
                            SealFace(text: data.nuclearUnlocked ? "核" : "制", size: 32, color: data.nuclearUnlocked ? Theme.seal : Theme.ink)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(data.eraTitle)
                                        .font(Theme.serif(16))
                                        .foregroundStyle(Theme.ink)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    PaperTag(text: "T\(milTier)·\(WorldDepth.TechBranch.military.tierName(milTier, era: eraObj))", color: milTier >= 5 ? Theme.seal : Theme.jade, size: 10)
                                    if data.nuclearUnlocked {
                                        PaperTag(text: "战略核威慑", color: Theme.seal, size: 10)
                                    }
                                    Spacer(minLength: 4)
                                    if data.nukesHit > 0 {
                                        PaperTag(text: "受核击 \(data.nukesHit)", color: Theme.seal, size: 10)
                                    }
                                }
                                Text("本国现役：\(nationWeapons)")
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.ink2)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        // 2. 四列严格对齐战略 KPI（按历史时代呈现真实口径，中古时代不再硬塞「工业产能 IC / 制空权 0%」）
                        HStack(spacing: 0) {
                            kpiCell(label: isCold ? "兵工产能" : "工业产能 IC", value: "\(data.ic)", warn: false)
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 30)
                            kpiCell(label: "战争支持", value: "\(data.warSupport)%", warn: data.warSupport < 35)
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 30)
                            if isAir {
                                kpiCell(label: "制空权", value: "\(data.airPower)%", warn: false)
                            } else {
                                kpiCell(label: isCold ? "水师代阶" : "海军代阶", value: "T\(navTier)", warn: false)
                            }
                            Rectangle().fill(Theme.hairline).frame(width: 0.75, height: 30)
                            kpiCell(label: "世界紧张度", value: "\(data.worldTension)%", warn: data.worldTension >= 60)
                        }
                        .padding(.vertical, 9)
                        .background(Theme.paper.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))

                        Divider2()

                        // 3. 四档动员法令
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                InkIcon(glyph: .edict, size: 14, weight: 1.7)
                                    .foregroundStyle(Theme.ink2)
                                    .frame(width: Theme.Layout.iconGutter, alignment: .center)
                                Text(isCold ? "征发军制" : "动员法令")
                                    .font(Theme.body)
                                    .foregroundStyle(Theme.ink)
                                Spacer()
                                Text(eraMobLevels.first(where: { $0.id == data.normalizedMobilization })?.label ?? data.mobilization)
                                    .font(Theme.caption)
                                    .foregroundStyle(Theme.tealInk)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 4) {
                                ForEach(eraMobLevels) { lv in
                                    let on = data.normalizedMobilization == lv.id
                                    Button {
                                        guard alive, !busy, !on else { return }
                                        GameFeel.shared.tap()
                                        busy = true
                                        Task {
                                            let err = await model.mobilizeIndustry(nation: nation, level: lv.id)
                                            busy = false
                                            if let err {
                                                onToast(err)
                                                GameFeel.shared.notify(.error)
                                            } else {
                                                onToast("已颁行「\(lv.label)」动员法令")
                                                GameFeel.shared.notify(.success)
                                                localNonce &+= 1
                                                await onDidMutate?()
                                            }
                                        }
                                    } label: {
                                        Text(lv.label)
                                            .font(Theme.sans(11.5))
                                            .foregroundStyle(on ? Theme.tealInk : Theme.ink2)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.74)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 32)
                                            .background(on ? Theme.folioSurface : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: Theme.Control.cornerChip, style: .continuous)
                                                    .stroke(on ? Theme.goldRim : Color.clear, lineWidth: 0.95)
                                            )
                                    }
                                    .buttonStyle(.giltRow)
                                    .disabled(!alive || busy)
                                }
                            }
                            .padding(3)
                            .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.hairline, lineWidth: 0.75))
                        }

                        // 4. 战略核工程（核时代解锁后呈现）
                        if data.nuclearUnlocked {
                            Divider2()
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 6) {
                                    InkIcon(glyph: .fire, size: 15, weight: 1.85, filled: true)
                                        .foregroundStyle(Theme.seal)
                                        .frame(width: Theme.Layout.iconGutter, alignment: .center)
                                    Text("战略核工程")
                                        .font(Theme.serif(15))
                                        .foregroundStyle(Theme.ink)
                                    Spacer(minLength: 4)
                                    PaperTag(text: "库存 \(data.nukes) 枚", color: data.nukes > 0 ? Theme.seal : Theme.ink2, size: 11)
                                }

                                // 反应堆数量 + 浓缩进度
                                HStack(spacing: 10) {
                                    Text("核反应堆")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink2)
                                    HStack(spacing: 4) {
                                        ForEach(1...5, id: \.self) { idx in
                                            Circle()
                                                .fill(idx <= data.reactors ? Theme.seal : Theme.ink.opacity(0.14))
                                                .frame(width: 7, height: 7)
                                        }
                                    }
                                    Text("\(data.reactors) / 5")
                                        .font(Theme.caption)
                                        .foregroundStyle(Theme.ink)
                                        .monospacedDigit()
                                    Spacer(minLength: 6)
                                    Text("浓缩 \(data.nukeProgress)%")
                                        .font(Theme.caption)
                                        .foregroundStyle(data.reactors > 0 ? Theme.seal : Theme.ink2)
                                        .monospacedDigit()
                                }
                                InkBar(fraction: Double(max(0, min(100, data.nukeProgress))) / 100.0, color: Theme.seal, track: Theme.ink.opacity(0.09), height: 5, gradient: true)

                                HStack(spacing: 8) {
                                    Button {
                                        guard alive, !busy, data.reactors < 5 else { return }
                                        GameFeel.shared.tap()
                                        busy = true
                                        Task {
                                            let err = await model.buildReactor(nation: nation)
                                            busy = false
                                            if let err {
                                                onToast(err)
                                                GameFeel.shared.notify(.error)
                                            } else {
                                                onToast("核反应堆竣工并网，铀浓缩提速")
                                                GameFeel.shared.notify(.success)
                                                localNonce &+= 1
                                                await onDidMutate?()
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            InkIcon(glyph: .plus, size: 13, weight: 1.8)
                                            Text(data.reactors >= 5 ? "反应堆已满" : "兴建核反应堆 · \(data.reactorCost)金")
                                                .font(Theme.caption)
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                        }
                                        .foregroundStyle((alive && data.reactors < 5) ? Theme.ink : Theme.ink2)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .padding(.horizontal, 8)
                                        .background(Theme.paperLight, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).stroke(Theme.line, lineWidth: 0.8))
                                    }
                                    .buttonStyle(PressStyle())
                                    .disabled(!alive || busy || data.reactors >= 5)
                                    .opacity((!alive || data.reactors >= 5) ? 0.5 : 1)

                                    Button {
                                        guard alive, !busy, data.nukes > 0 else { return }
                                        GameFeel.shared.tap()
                                        if let pick = onPickProvince {
                                            pick("点选敌国州郡实施战略核打击") { targetProv in
                                                confirmStrikeProvince = targetProv
                                            }
                                        } else {
                                            pickingTargetSheet = true
                                        }
                                    } label: {
                                        let canStrike = alive && !busy && data.nukes > 0
                                        HStack(spacing: 5) {
                                            InkIcon(glyph: .fire, size: 13, weight: 1.85, filled: true)
                                            Text("选州实施核打击")
                                                .font(Theme.label)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.78)
                                        }
                                        .foregroundStyle(canStrike ? Theme.onSemanticFill : Theme.ink2)
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: 44)
                                        .padding(.horizontal, 8)
                                        .background(canStrike ? Theme.seal : Theme.wash, in: RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous).strokeBorder(canStrike ? Color.clear : Theme.hairline, lineWidth: 0.85))
                                        .contentShape(RoundedRectangle(cornerRadius: Theme.Control.cornerControl, style: .continuous))
                                    }
                                    .buttonStyle(PressStyle())
                                    .disabled(!alive || busy || data.nukes <= 0)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
        }
        .task(id: "\(nation)-\(state.day / 30)-\(refreshNonce)-\(localNonce)") {
            let raw = await model.nuclearInfo(nation: nation)
            if let decoded = NuclearStrategicInfo.decode(from: raw) {
                info = decoded
            }
        }
        .sheet(isPresented: $pickingTargetSheet) {
            targetPickerSheet
                .presentationDetents([.medium, .fraction(0.84)])
                .presentationCornerRadius(Theme.Control.cornerSheet)
                .presentationBackground { MemorialPaper() }
                .presentationDragIndicator(.hidden)
        }
        .gameDialog(
            item: $confirmStrikeProvince,
            title: { _ in "确认实施战略核打击？" },
            message: { targetProv in
                let pName = map.meta.provinces.indices.contains(targetProv) ? map.meta.provinces[targetProv].name : "该州"
                let oIdx = state.owners.indices.contains(targetProv) ? state.owners[targetProv] : -1
                let oName = (oIdx >= 0 && oIdx < map.meta.nations.count) ? map.meta.nations[oIdx].name : "无主之地"
                return "将消耗 1 枚战略核弹打击「\(oName) · \(pName)」，造成毁灭性兵力与城防损毁并推升世界紧张度。"
            },
            seal: "核",
            actions: { targetProv in
                let pName = map.meta.provinces.indices.contains(targetProv) ? map.meta.provinces[targetProv].name : "目标州郡"
                return [
                    .destructive("确认核打击：\(pName)") {
                        executeStrike(province: targetProv)
                    }
                ]
            }
        )
    }

    private func kpiCell(label: String, value: String, warn: Bool) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(Theme.serif(16))
                .foregroundStyle(warn ? Theme.seal : Theme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.76)
            Text(label)
                .font(Theme.sans(11))
                .foregroundStyle(Theme.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    private func executeStrike(province targetProv: Int) {
        guard !busy else { return }
        busy = true
        let pName = map.meta.provinces.indices.contains(targetProv) ? map.meta.provinces[targetProv].name : "目标州郡"
        Task {
            let err = await model.nuclearStrike(attacker: nation, province: targetProv)
            busy = false
            if let err {
                onToast(err)
                GameFeel.shared.notify(.error)
            } else {
                onFocusProvince?(targetProv)
                onToast("战略核打击已命中「\(pName)」！")
                GameFeel.shared.notify(.warning)
                localNonce &+= 1
                await onDidMutate?()
            }
        }
    }

    private var targetPickerSheet: some View {
        let candidates = Array(strikeCandidates.prefix(40))
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                SheetHeader(title: "选择核打击目标州郡", subtitle: "优先列出当前交战敌国州郡 · 轻点确认", seal: "核")
                Group2 {
                    if candidates.isEmpty {
                        Row(label: "打击目标", value: "暂无可打击的外国州郡")
                    } else {
                        ForEach(Array(candidates.enumerated()), id: \.element) { idx, pIdx in
                            let p = map.meta.provinces[pIdx]
                            let oIdx = state.owners.indices.contains(pIdx) ? state.owners[pIdx] : -1
                            let oMeta = (oIdx >= 0 && oIdx < map.meta.nations.count) ? map.meta.nations[oIdx] : nil
                            let isEnemy = state.nations.indices.contains(nation) && state.nations[nation].enemies.contains(oIdx)
                            Button {
                                GameFeel.shared.tap()
                                pickingTargetSheet = false
                                confirmStrikeProvince = pIdx
                            } label: {
                                HStack(spacing: 10) {
                                    Capsule(style: .continuous)
                                        .fill(oMeta.map { Names.color($0.color) } ?? Theme.ink2)
                                        .frame(width: 10, height: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(p.name).font(Theme.body).foregroundStyle(Theme.ink).lineLimit(1)
                                            if isEnemy { PaperTag(text: "敌国", color: Theme.seal, size: 10) }
                                        }
                                        Text(oMeta?.name ?? "外国").font(Theme.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                                    }
                                    Spacer(minLength: 6)
                                    Text("选定").font(Theme.caption).foregroundStyle(Theme.seal)
                                    InkIcon(glyph: .chevronRight, size: 12, weight: 1.7).foregroundStyle(Theme.seal)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.giltRow)
                            if idx < candidates.count - 1 { Divider2() }
                        }
                    }
                }
                .padding(.horizontal, Theme.Layout.pageInset)
            }
            .padding(.bottom, 24)
        }
    }
}
