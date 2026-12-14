import SwiftUI

// MARK: - v38.6.7 原创宣纸动效组件（零模糊、全量支持减弱动态效果）

/// 弹性曲线双层对比视窗：
/// 拖动中轴时分界线沿 `QuadCurve` 随拖速反向微弯，近边界阻尼回弹，快甩自动滑向 0% / 100%。
struct ElasticImageCompare<Leading: View, Trailing: View>: View {
    let leadingLabel: String
    let trailingLabel: String
    var height: CGFloat = 152
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ratio: CGFloat = 0.5
    @State private var dragStartRatio: CGFloat? = nil
    @State private var bend: CGFloat = 0
    @State private var lastDragX: CGFloat? = nil

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let splitX = w * ratio
            let activeBend = reduceMotion ? 0 : bend

            ZStack(alignment: .topLeading) {
                trailing()
                    .frame(width: w, height: geo.size.height)

                leading()
                    .frame(width: w, height: geo.size.height)
                    .clipShape(ElasticSplitClipShape(ratio: ratio, bend: activeBend))

                // 弹性中轴墨金细线
                ElasticDividerCurve(ratio: ratio, bend: activeBend)
                    .stroke(Theme.seal.opacity(0.86), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .allowsHitTesting(false)

                // 首尾纪年角签
                HStack {
                    if ratio > 0.16 {
                        cornerTag(leadingLabel, tint: Theme.gold)
                            .transition(.opacity)
                    }
                    Spacer(minLength: 8)
                    if ratio < 0.84 {
                        cornerTag(trailingLabel, tint: Theme.seal)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.top, 8)
                .allowsHitTesting(false)

                // 中央朱砂微印拉柄（≥44pt 触控热区）
                ZStack {
                    Circle()
                        .fill(Theme.paperLight)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Theme.seal, lineWidth: 1.35))
                        .shadow(color: Theme.shadowLift, radius: 4, y: 1.5)
                    HStack(spacing: 3) {
                        Capsule().fill(Theme.seal).frame(width: 1.5, height: 9)
                        Capsule().fill(Theme.seal).frame(width: 1.5, height: 9)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .position(x: min(w - 14, max(14, splitX + activeBend * 0.42)), y: geo.size.height * 0.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 0.75)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        if dragStartRatio == nil {
                            dragStartRatio = ratio
                            lastDragX = value.location.x
                        }
                        let base = dragStartRatio ?? 0.5
                        let raw = base + value.translation.width / w
                        let clamped: CGFloat
                        if raw < 0 {
                            clamped = max(-0.04, raw * 0.25)
                        } else if raw > 1 {
                            clamped = min(1.04, 1 + (raw - 1) * 0.25)
                        } else {
                            clamped = raw
                        }
                        let dx = value.location.x - (lastDragX ?? value.location.x)
                        lastDragX = value.location.x
                        ratio = min(1, max(0, clamped))
                        let targetBend = max(-22, min(22, -dx * 1.15))
                        bend = bend * 0.55 + targetBend * 0.45
                    }
                    .onEnded { value in
                        let velocityX = value.predictedEndTranslation.width - value.translation.width
                        var target = ratio
                        if velocityX < -160 {
                            target = 0.08
                        } else if velocityX > 160 {
                            target = 0.92
                        } else if abs(ratio - 0.5) < 0.035 {
                            target = 0.5
                        } else {
                            target = min(0.94, max(0.06, ratio))
                        }
                        dragStartRatio = nil
                        lastDragX = nil
                        withAnimation(reduceMotion ? nil : Motion.metadataSpring) {
                            ratio = target
                            bend = 0
                        }
                    }
            )
            .onTapGesture(count: 2) {
                GameFeel.shared.tap()
                withAnimation(reduceMotion ? nil : Motion.metadataSpring) {
                    ratio = 0.5
                    bend = 0
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(leadingLabel)与\(trailingLabel)左右滑动对比")
    }

    private func cornerTag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(Theme.sans(10))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Theme.paperLight.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.38), lineWidth: 0.65))
    }
}

private struct ElasticSplitClipShape: Shape {
    var ratio: CGFloat
    var bend: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ratio, bend) }
        set {
            ratio = newValue.first
            bend = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + rect.width * ratio
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: x, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: x, y: rect.maxY),
            control: CGPoint(x: x + bend, y: rect.midY)
        )
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ElasticDividerCurve: Shape {
    var ratio: CGFloat
    var bend: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ratio, bend) }
        set {
            ratio = newValue.first
            bend = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let x = rect.minX + rect.width * ratio
        var p = Path()
        p.move(to: CGPoint(x: x, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: x, y: rect.maxY),
            control: CGPoint(x: x + bend, y: rect.midY)
        )
        return p
    }
}

/// 长按灼纸防误触确认键（适用于吞并/重置等高危操作）：
/// 原生 `onLongPressGesture` 不抢夺 `ScrollView` 纵向滑动；按住时朱砂金烬火线推进，中途松手平滑回退，零离屏模糊。
struct HoldToBurnConfirmButton: View {
    let title: String
    let note: String
    var holdSeconds: Double = 0.72
    var disabled: Bool = false
    let onConfirm: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressing = false
    @State private var startedAt: Date = .distantPast
    @State private var holdProgress: CGFloat = 0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Control.cornerCard, style: .continuous)
        ZStack(alignment: .leading) {
            Theme.seal.opacity(0.055)

            if reduceMotion {
                GeometryReader { geo in
                    Theme.seal.opacity(0.18)
                        .frame(width: geo.size.width * holdProgress)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 120.0, paused: !pressing)) { ctx in
                    let p: CGFloat = pressing
                        ? min(1, max(0, CGFloat(ctx.date.timeIntervalSince(startedAt) / max(0.15, holdSeconds))))
                        : holdProgress
                    Canvas { gc, size in
                        guard p > 0.004 else { return }
                        let frontX = size.width * p
                        var fillPath = Path()
                        fillPath.move(to: .zero)
                        let steps = 10
                        for i in 0...steps {
                            let frac = CGFloat(i) / CGFloat(steps)
                            let y = size.height * frac
                            let ripple = p < 0.99
                                ? CGFloat(sin(Double(frac) * 9.0 + Double(p) * 14.0) * 3.0)
                                : 0
                            fillPath.addLine(to: CGPoint(x: max(0, frontX + ripple), y: y))
                        }
                        fillPath.addLine(to: CGPoint(x: 0, y: size.height))
                        fillPath.closeSubpath()

                        gc.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [Theme.seal.opacity(0.24), Theme.seal.opacity(0.14)]),
                                startPoint: .zero,
                                endPoint: CGPoint(x: max(1, frontX), y: 0)
                            )
                        )

                        // 细金朱砂灼纸火线与微小火星点（无 blur）
                        if p > 0.02 && p < 0.995 {
                            var edge = Path()
                            for i in 0...steps {
                                let frac = CGFloat(i) / CGFloat(steps)
                                let y = size.height * frac
                                let ripple = CGFloat(sin(Double(frac) * 9.0 + Double(p) * 14.0) * 3.0)
                                let pt = CGPoint(x: frontX + ripple, y: y)
                                if i == 0 { edge.move(to: pt) } else { edge.addLine(to: pt) }
                            }
                            gc.stroke(edge, with: .color(Theme.gold.opacity(0.85)), lineWidth: 1.8)
                            gc.stroke(edge, with: .color(Theme.seal.opacity(0.95)), lineWidth: 0.9)

                            for k in 0..<6 {
                                let seed = Double(k) * 1.73
                                let cy = size.height * CGFloat((Double(k) + 0.5) / 6.0)
                                let driftX = CGFloat(cos(seed + Double(p) * 12.0) * 4.5 + 2.5)
                                let driftY = CGFloat(sin(seed * 2.1 + Double(p) * 16.0) * 3.0)
                                let r: CGFloat = (k % 2 == 0) ? 1.5 : 1.0
                                let spark = CGRect(x: frontX + driftX - r, y: cy + driftY - r, width: r * 2, height: r * 2)
                                gc.fill(Path(ellipseIn: spark), with: .color(k % 2 == 0 ? Theme.seal.opacity(0.72) : Theme.gold.opacity(0.75)))
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
            }

            HStack(spacing: 10) {
                InkIcon(glyph: .fire, size: 15, weight: 1.75)
                    .foregroundStyle(Theme.seal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pressing ? "继续按住以执行…" : title)
                        .font(Theme.serif(14.5))
                        .foregroundStyle(Theme.seal)
                    Text(note)
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                Spacer(minLength: 6)
                Text(pressing ? "灼印中" : "长按确认")
                    .font(Theme.sans(10.5))
                    .foregroundStyle(pressing ? Theme.onSemanticFill : Theme.seal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(pressing ? Theme.seal : Theme.seal.opacity(0.11), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .clipShape(shape)
        .overlay(shape.strokeBorder(pressing ? Theme.seal : Theme.seal.opacity(0.38), lineWidth: pressing ? 1.15 : 0.8))
        .scaleEffect(pressing && !reduceMotion ? 0.986 : 1.0)
        .opacity(disabled ? 0.45 : 1.0)
        .contentShape(shape)
        .allowsHitTesting(!disabled)
        .onLongPressGesture(minimumDuration: holdSeconds, maximumDistance: 24, pressing: { isDown in
            guard !disabled else { return }
            if isDown {
                startedAt = Date()
                pressing = true
                GameFeel.shared.tap()
                if reduceMotion {
                    withAnimation(.linear(duration: holdSeconds)) { holdProgress = 1 }
                } else {
                    holdProgress = 0.01
                }
            } else {
                let elapsed = CGFloat(Date().timeIntervalSince(startedAt) / max(0.15, holdSeconds))
                holdProgress = min(1, max(0, elapsed))
                pressing = false
                withAnimation(reduceMotion ? nil : Motion.popupClose) {
                    holdProgress = 0
                }
            }
        }, perform: {
            guard !disabled else { return }
            pressing = false
            holdProgress = 0
            GameFeel.shared.notify(.warning)
            onConfirm()
        })
        .accessibilityLabel("\(title)，\(note)，长按确认")
    }
}

/// 宣纸墨韵扩散遮罩形状（确定性多谐波毛边圆，可用于典藏卡片或转场揭幕）。
struct InkSpreadShape: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = min(1, max(0, progress))
        if p <= 0.001 { return Path() }
        if p >= 0.999 { return Path(rect) }

        let maxR = CGFloat(sqrt(Double(rect.width * rect.width + rect.height * rect.height))) * 0.56
        let baseR = maxR * p
        let edgeAmp = min(12, baseR * 0.08) * (1 - p * 0.65)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let segments = 48
        var path = Path()
        for i in 0...segments {
            let theta = Double(i) / Double(segments) * Double.pi * 2.0
            let wave = sin(theta * 5.0 + 0.4) * 0.55 + cos(theta * 9.0 - 1.1) * 0.30 + sin(theta * 13.0) * 0.15
            let r = max(0, baseR + edgeAmp * CGFloat(wave))
            let pt = CGPoint(x: center.x + CGFloat(cos(theta)) * r, y: center.y + CGFloat(sin(theta)) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}
