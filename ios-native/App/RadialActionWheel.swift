import SwiftUI

/// v38.6.5 宣纸六键环形微操盘（外圈顺时针 18ms 错峰轻弹收拢、关闭时同步外散，纯矢量零模糊）。
struct RadialWheelAction: Identifiable {
    let id: String
    let title: String
    let glyph: InkGlyph
    var accent: Bool = false
    let action: () -> Void
}

struct RadialActionWheel: View {
    let actions: [RadialWheelAction]
    @Binding var open: Bool
    var centerTitle: String = "收起"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let restRadius: CGFloat = 78
    private let outerRadius: CGFloat = 114

    var body: some View {
        ZStack {
            if open {
                Color.black.opacity(0.08)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture {
                        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                    }
            }

            ZStack {
                ForEach(Array(actions.prefix(6).enumerated()), id: \.element.id) { idx, item in
                    let total = max(1, min(6, actions.count))
                    let angle = -Double.pi / 2.0 + (Double(idx) / Double(total)) * Double.pi * 2.0
                    let r = open ? restRadius : outerRadius
                    let x = CGFloat(cos(angle)) * r
                    let y = CGFloat(sin(angle)) * r
                    let enterAnim = Animation.interpolatingSpring(mass: 1.0, stiffness: 340, damping: 23)
                        .delay(Double(idx) * Motion.radialStaggerStep)

                    Button {
                        GameFeel.shared.tap()
                        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                        item.action()
                    } label: {
                        VStack(spacing: 2) {
                            InkIcon(
                                glyph: item.glyph,
                                size: 17,
                                weight: item.accent ? 2.0 : 1.65,
                                filled: item.accent,
                                accent: item.accent ? Theme.paperLight.opacity(0.32) : Theme.seal.opacity(0.22)
                            )
                            Text(item.title)
                                .font(Theme.sans(10))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(item.accent ? Theme.paperLight : Theme.ink)
                        .frame(width: 50, height: 50)
                        .background(
                            item.accent ? Theme.seal : Theme.paperLight,
                            in: Circle()
                        )
                        .overlay(
                            Circle().strokeBorder(item.accent ? Theme.goldRim.opacity(0.55) : Theme.line, lineWidth: 0.85)
                        )
                        .shadow(color: Theme.ink.opacity(0.14), radius: 6, y: 2)
                    }
                    .buttonStyle(PressStyle())
                    .offset(x: x, y: y)
                    .scaleEffect(open ? 1.0 : 0.72)
                    .opacity(open ? 1.0 : 0.0)
                    .animation(reduceMotion ? nil : (open ? enterAnim : Motion.popupClose), value: open)
                    .accessibilityLabel(item.title)
                }

                if open {
                    Button {
                        GameFeel.shared.tap()
                        withAnimation(reduceMotion ? nil : Motion.popupClose) { open = false }
                    } label: {
                        InkIcon(glyph: .close, size: 16, weight: 1.9)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, height: 44)
                            .background(Theme.paper, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.line, lineWidth: 0.9))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(centerTitle)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .frame(width: 240, height: 240)
            .allowsHitTesting(open)
        }
        .animation(reduceMotion ? nil : Motion.fade, value: open)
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
