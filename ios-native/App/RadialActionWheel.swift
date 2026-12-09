import SwiftUI

/// UI 2.0 上下文八方位宣纸玉盘微操轮盘（外圈顺时针 14ms 弹簧绽放、屏幕边缘自动安全夹持、盘心直达州郡天命台，纯矢量零模糊）。
struct RadialWheelAction: Identifiable {
    let id: String
    let title: String
    let glyph: PhosphorGlyph
    var accent: Bool = false
    var tint: Color? = nil
    let action: () -> Void
}

struct RadialActionWheel: View {
    let actions: [RadialWheelAction]
    @Binding var open: Bool
    var centerTitle: String = "天命台"
    var subtitle: String = ""
    var colorAccent: Color = Theme.seal
    var onCenterAction: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let restRadius: CGFloat = 94
    private let outerRadius: CGFloat = 132

    var body: some View {
        let items = Array(actions.prefix(8))
        let total = max(1, items.count)
        ZStack {
            // 柔和云绢底环（让八方位浮岛清晰与地图剥离，视觉高级有秩序）
            Circle()
                .fill(Theme.cloudGlass.opacity(0.68))
                .frame(width: 244, height: 244)
                .overlay(
                    Circle()
                        .strokeBorder(Theme.goldRim.opacity(0.42), lineWidth: 0.9)
                )
                .overlay(
                    Circle()
                        .strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 0.75, dash: [4, 4]))
                        .padding(14)
                )
                .shadow(color: Theme.shadowLift, radius: 16, y: 6)
                .scaleEffect(open ? 1.0 : 0.72)
                .opacity(open ? 1.0 : 0.0)
                .animation(reduceMotion ? nil : Motion.springWheel, value: open)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let angle = -Double.pi / 2.0 + (Double(idx) / Double(total)) * Double.pi * 2.0
                let r = open ? restRadius : outerRadius
                let x = CGFloat(cos(angle)) * r
                let y = CGFloat(sin(angle)) * r
                let enterAnim = Motion.springWheel.delay(Double(idx) * Motion.radialStaggerStep)
                let iconTint = item.accent ? Theme.paperLight : (item.tint ?? Theme.ink)

                Button {
                    GameFeel.shared.tap()
                    withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                    item.action()
                } label: {
                    VStack(spacing: 2.5) {
                        PhosphorIcon(
                            glyph: item.glyph,
                            size: 17,
                            weight: item.accent ? .fill : .light
                        )
                        .foregroundStyle(iconTint)
                        Text(item.title)
                            .font(Theme.sans(10.5))
                            .foregroundStyle(item.accent ? Theme.paperLight : Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(width: 54, height: 54)
                    .background(
                        item.accent ? AnyShapeStyle(Theme.cinnabarGradient) : AnyShapeStyle(Theme.folioSurface),
                        in: Circle()
                    )
                    .overlay(
                        Circle().strokeBorder(
                            item.accent ? Theme.goldRim.opacity(0.62) : Theme.folioBorder,
                            lineWidth: 0.85
                        )
                    )
                    .shadow(color: Theme.shadowLift, radius: 6, y: 2.5)
                }
                .buttonStyle(PressStyle())
                .offset(x: x, y: y)
                .scaleEffect(open ? 1.0 : 0.58)
                .opacity(open ? 1.0 : 0.0)
                .animation(reduceMotion ? nil : (open ? enterAnim : Motion.popupClose), value: open)
                .accessibilityLabel(item.title)
            }

            if open {
                Button {
                    GameFeel.shared.tap()
                    withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                    onCenterAction?()
                } label: {
                    VStack(spacing: 2) {
                        Capsule()
                            .fill(colorAccent)
                            .frame(width: 14, height: 2.5)
                        Text(centerTitle)
                            .font(Theme.serif(13))
                            .foregroundStyle(Theme.paperLight)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(Theme.sans(9.5))
                                .foregroundStyle(Theme.paperLight.opacity(0.84))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                        }
                    }
                    .padding(.horizontal, 6)
                    .frame(width: 68, height: 68)
                    .background(Theme.cinnabarGradient, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.goldRim.opacity(0.68), lineWidth: 1.0))
                    .shadow(color: Theme.seal.opacity(0.32), radius: 8, y: 3)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(centerTitle)
                .transition(.scale(scale: 0.78).combined(with: .opacity))
            }
        }
        .frame(width: 268, height: 268)
        .allowsHitTesting(open)
    }
}

/// 地图全屏安全夹持的上下文八方位长按微操浮层。
struct MapRadialQuickOverlay: View {
    @ObservedObject var model: GameModel
    @ObservedObject var controller: MapController
    let province: Int
    let anchor: CGPoint
    let canvasSize: CGSize
    let onOpenQuickSheet: (Int) -> Void
    let onOpenProvince: (Int) -> Void
    let onOpenNation: (Int) -> Void
    let say: (String) -> Void
    let onDismiss: () -> Void

    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedCenter: CGPoint {
        let margin: CGFloat = 148
        let topMargin: CGFloat = 174
        let bottomMargin: CGFloat = 180
        let x = min(max(margin, anchor.x), max(margin, canvasSize.width - margin))
        let y = min(max(topMargin, anchor.y), max(topMargin, canvasSize.height - bottomMargin))
        return CGPoint(x: x, y: y)
    }

    var body: some View {
        if let map = model.map, let state = model.state, map.meta.provinces.indices.contains(province) {
            let p = map.meta.provinces[province]
            let owner = state.owners.indices.contains(province) ? state.owners[province] : p.nation
            let nation = map.meta.nations.indices.contains(owner) ? map.meta.nations[owner] : nil
            let ownerColor = nation.map { Names.color($0.color) } ?? Theme.seal
            let ownArmies = state.armies.indices.filter { state.armies[$0].nation == owner }
            let hereCount = state.armies.filter { $0.province == province }.count

            let actions: [RadialWheelAction] = [
                RadialWheelAction(id: "rally", title: "全军来援", glyph: .march, accent: false, tint: Theme.seal) {
                    onDismiss()
                    Task {
                        let out = await model.rts(armies: ownArmies, to: province, defend: false)
                        say(out.ok ? "\(ownArmies.count) 支军队开赴\(p.name)" : out.reason)
                    }
                },
                RadialWheelAction(id: "defend", title: "全军固守", glyph: .fortress, accent: false, tint: Theme.jade) {
                    onDismiss()
                    Task {
                        let out = await model.rts(armies: ownArmies, to: province, defend: true)
                        say(out.ok ? "\(ownArmies.count) 支军队固守\(p.name)" : out.reason)
                    }
                },
                RadialWheelAction(id: "muster", title: "速募三军", glyph: .military, accent: false, tint: Theme.seal) {
                    onDismiss()
                    guard owner >= 0 else { say("无主之地，请先在天命台立国或划界"); return }
                    Task {
                        let e = await model.addArmy(owner, province: province, count: 3)
                        if e == nil { model.playMuster(nation: owner, province: province, count: 3) }
                        say(e ?? "已在\(p.name)集结 3 支新军")
                    }
                },
                RadialWheelAction(id: "fort", title: "筑修要塞", glyph: .shieldStar, accent: false, tint: Theme.gold) {
                    onDismiss()
                    Task {
                        let e = await model.editProvince(province, population: nil, fortress: true)
                        say(e ?? "\(p.name)要塞已加筑完备")
                    }
                },
                RadialWheelAction(id: "paint", title: "涂地划界", glyph: .brush, accent: false, tint: Theme.jade) {
                    onDismiss()
                    if owner >= 0 {
                        controller.placingArmy = false
                        controller.paintNation = owner
                        say("已开启「\(nation?.name ?? "")」疆域涂地画笔")
                    } else {
                        onOpenQuickSheet(province)
                    }
                },
                RadialWheelAction(id: "prov", title: "州郡详览", glyph: .region, accent: false, tint: Theme.ink) {
                    onDismiss()
                    onOpenProvince(province)
                },
                RadialWheelAction(id: "nation", title: owner >= 0 ? "所属国政" : "和平立国", glyph: owner >= 0 ? .nation : .flag, accent: false, tint: Theme.gold) {
                    onDismiss()
                    if owner >= 0 {
                        onOpenNation(owner)
                    } else {
                        Task {
                            let e = await model.foundNation(province, war: false)
                            say(e ?? "已在\(p.name)建立新国")
                        }
                    }
                },
                RadialWheelAction(id: "more", title: "全部天命", glyph: .magicWand, accent: true) {
                    onDismiss()
                    onOpenQuickSheet(province)
                },
            ]

            ZStack {
                Theme.ink.opacity(open ? 0.16 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 140_000_000)
                            onDismiss()
                        }
                    }

                RadialActionWheel(
                    actions: actions,
                    open: $open,
                    centerTitle: "天命台",
                    subtitle: "\(p.name)·\(hereCount)军",
                    colorAccent: ownerColor,
                    onCenterAction: {
                        onDismiss()
                        onOpenQuickSheet(province)
                    }
                )
                .position(clampedCenter)
            }
            .onAppear {
                withAnimation(reduceMotion ? nil : Motion.springWheel) { open = true }
            }
        }
    }
}

/// v38.6.5 编年史「古舟航道」滚动目录：一叶微型墨舟沿弯曲虚线海道随选定年份平滑航行，点击年份即刻跳转。
struct SailingChronicleTOC: View {
    let years: [Int]
    @Binding var selectedYear: Int?
    let formatYear: (Int) -> String
    let onSelect: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeIndex: Int {
        guard !years.isEmpty else { return 0 }
        if let sel = selectedYear, let idx = years.firstIndex(of: sel) { return idx }
        return 0
    }

    var body: some View {
        if years.count >= 2 {
            let shown = Array(years.prefix(12))
            let denom = max(1, shown.count - 1)
            let clampedIdx = min(shown.count - 1, max(0, activeIndex))
            let progress = CGFloat(clampedIdx) / CGFloat(denom)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("岁纪航道")
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.ink2)
                        .tracking(0.8)
                    Spacer()
                    Text(formatYear(shown[clampedIdx]))
                        .font(Theme.numeral(11.5))
                        .foregroundStyle(Theme.seal)
                }

                GeometryReader { geo in
                    let w = max(40, geo.size.width - 20)
                    let startX: CGFloat = 10
                    let midY: CGFloat = 14
                    let boatX = startX + w * progress
                    let waveY = midY - CGFloat(sin(Double(progress) * Double.pi * 2.0) * 3.5)

                    ZStack(alignment: .topLeading) {
                        // 弯曲虚线海道
                        SeaRouteCurve()
                            .stroke(Theme.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [3.5, 3.5]))
                            .frame(width: w, height: 18)
                            .offset(x: startX, y: 5)

                        // 年份锚点
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, yr in
                            let frac = CGFloat(idx) / CGFloat(denom)
                            let px = startX + w * frac
                            let py = midY - CGFloat(sin(Double(frac) * Double.pi * 2.0) * 3.5)
                            let isCur = idx == clampedIdx
                            Circle()
                                .fill(isCur ? Theme.seal : Theme.ink2.opacity(0.35))
                                .frame(width: isCur ? 6 : 4, height: isCur ? 6 : 4)
                                .position(x: px, y: py)
                                .onTapGesture {
                                    jump(to: yr, idx: idx)
                                }
                        }

                        // 微型古帆船（随年份距离自适应航行时长）
                        InkSailboatGlyph()
                            .fill(Theme.seal)
                            .frame(width: 14, height: 13)
                            .position(x: boatX, y: waveY - 7)
                    }
                }
                .frame(height: 26)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { idx, yr in
                            let on = (idx == clampedIdx)
                            Button {
                                jump(to: yr, idx: idx)
                            } label: {
                                Text(formatYear(yr))
                                    .font(Theme.numeral(10.8))
                                    .foregroundStyle(on ? Theme.seal : Theme.ink2)
                                    .padding(.horizontal, 7.5)
                                    .frame(height: 24)
                                    .background(
                                        on ? Theme.seal.opacity(0.10) : Theme.wash.opacity(0.48),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(on ? Theme.seal.opacity(0.45) : Theme.hairline, lineWidth: 0.6)
                                    )
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.paperLight.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
        }
    }

    private func jump(to year: Int, idx: Int) {
        GameFeel.shared.tap()
        let dist = abs(idx - activeIndex)
        let dur = min(0.72, max(0.28, 0.28 + Double(dist) * 0.045))
        withAnimation(reduceMotion ? nil : .timingCurve(0.65, 0, 0.35, 1, duration: dur)) {
            selectedYear = year
        }
        onSelect(year)
    }
}

private struct SeaRouteCurve: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let steps = 28
        for i in 0...steps {
            let frac = CGFloat(i) / CGFloat(steps)
            let x = rect.minX + rect.width * frac
            let y = rect.midY - CGFloat(sin(Double(frac) * Double.pi * 2.0) * 3.5)
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
            else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

private struct InkSailboatGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // 主帆
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 1.5, y: rect.maxY * 0.68),
            control: CGPoint(x: rect.maxX, y: rect.midY * 0.55)
        )
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY * 0.68))
        p.closeSubpath()
        // 前帆
        p.move(to: CGPoint(x: rect.midX - 1.2, y: rect.maxY * 0.16))
        p.addLine(to: CGPoint(x: rect.minX + 2.0, y: rect.maxY * 0.68))
        p.addLine(to: CGPoint(x: rect.midX - 1.2, y: rect.maxY * 0.68))
        p.closeSubpath()
        // 船身
        p.move(to: CGPoint(x: rect.minX + 0.5, y: rect.maxY * 0.76))
        p.addLine(to: CGPoint(x: rect.maxX - 0.5, y: rect.maxY * 0.76))
        p.addLine(to: CGPoint(x: rect.maxX - 2.6, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + 2.6, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
