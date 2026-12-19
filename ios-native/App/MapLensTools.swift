import SwiftUI
import LieguojiCore

/// Work in UIKit points, just like the camera. Try the original right-hand
/// position first. Keep the same choice during small pans near a roof edge.
enum MapLensPlacement {
    static func offset(camera: MapCamera, viewport: (width: Double, height: Double),
                       sites: [SettlementLayout.Instance], controls: CGSize, previous: CGSize) -> CGSize {
        guard !sites.isEmpty, camera.isValid, viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0 else { return .zero }
        let width = CGFloat(viewport.width), height = CGFloat(viewport.height)
        let w = max(44, controls.width), h = max(96, controls.height)
        // GameHudCanvas supplies 12 pt in addition to the 10 pt toolbar inset.
        let home = CGRect(x: width - 22 - w, y: (height - h) / 2, width: w, height: h)
        let landscape = width > height
        let room = (height - h) / 2 - (landscape ? 86 : 150)
        let step = max(0, min(height * 0.24, room)).rounded(.down)
        let lead = CGFloat(landscape ? 72 : 22)
        guard home.minX > lead + w else { return .zero }
        let upper = CGSize(width: 0, height: -step)
        let lower = CGSize(width: 0, height: step)
        let opposite = CGSize(width: lead - home.minX, height: 0)
        let basis = camera.basis
        var homeBlocked = false, aboveBlocked = false, belowBlocked = false, farBlocked = false
        for site in sites {
            let centre = camera.toScreen(x: Double(site.center.x), y: Double(site.center.y), viewport: viewport)
            let half = site.half
            let rx = (abs(basis.x) * Double(half.x) + abs(basis.y) * Double(half.y)) * camera.scale
            let ry = (abs(basis.y) * Double(half.x) + abs(basis.x) * Double(half.y)) * camera.scale * basis.z
            let roof = 1.8 * Double(site.factor) * camera.scale * basis.w
            let town = CGRect(x: centre.x - rx, y: centre.y - ry - roof, width: 2 * rx, height: 2 * ry + roof)
            func overlaps(_ candidate: CGSize) -> Bool {
                let margin: CGFloat = candidate == previous ? 6 : 16
                return home.offsetBy(dx: candidate.width, dy: candidate.height)
                    .intersects(town.insetBy(dx: -margin, dy: -margin))
            }
            homeBlocked = homeBlocked || overlaps(.zero)
            aboveBlocked = aboveBlocked || overlaps(upper)
            belowBlocked = belowBlocked || overlaps(lower)
            farBlocked = farBlocked || overlaps(opposite)
        }
        guard homeBlocked else { return .zero }
        if step >= 48 {
            if previous == lower && !belowBlocked { return lower }
            if !aboveBlocked { return upper }
            if !belowBlocked { return lower }
        }
        return farBlocked ? .zero : opposite
    }
}

/// Camera motion itself must not invalidate the main HUD on every frame.
@MainActor final class MapLensState: ObservableObject {
    @Published private(set) var visible = false
    @Published private(set) var palace = false
    @Published private(set) var offset: CGSize = .zero
    private var targetOffset: CGSize = .zero
    private var target = false
    private var showPalace = false
    func update(visible: Bool, palace: Bool = false, offset: CGSize = .zero) {
        let next = visible && palace ? offset : .zero
        guard visible != target || palace != showPalace || next != targetOffset else { return }
        targetOffset = next
        target = visible
        showPalace = palace
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.visible != self.target { self.visible = self.target }
            if self.palace != self.showPalace { self.palace = self.showPalace }
            if self.offset != self.targetOffset { self.offset = self.targetOffset }
        }
    }
}

struct MapLensTools: View {
    @ObservedObject var lens: MapLensState
    @ObservedObject var controller: MapController
    var body: some View {
        if lens.visible {
            VStack(spacing: 0) {
                Button { controller.face(0) } label: {
                    VStack(spacing: 2) {
                        InkIcon(glyph: .compass, size: 18, weight: 1.6)
                        Text("回正").font(Theme.caption).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle)
                .accessibilityLabel("地图朝北，保留倍率")
                if lens.palace && controller.display.cityIcons {
                    Divider2().padding(.horizontal, 8)
                    let night = controller.display.palaceNight ?? false
                    Button {
                        controller.display.palaceNight = !night
                    } label: {
                        VStack(spacing: 2) {
                            Text(night ? "日景" : "夜景").font(Theme.caption).lineLimit(1).minimumScaleFactor(0.75)
                            Text("预览").font(Theme.caption).foregroundStyle(Theme.goldDeep).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle)
                    .accessibilityLabel(night ? "城镇日景预览" : "城镇夜景预览")
                }
            }
            .frame(width: 56)
            .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
            .foregroundStyle(Theme.ink)
            .glass(RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
            .offset(lens.offset)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global).offsetBy(dx: lens.offset.width, dy: lens.offset.height)
            } action: { frame in
                controller.onLensFrame?(frame)
            }
            .onDisappear { controller.onLensFrame?(nil) }
        }
    }
}
