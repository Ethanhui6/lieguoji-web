import SwiftUI

/// Camera motion itself must not invalidate the main HUD on every frame.
@MainActor final class MapLensState: ObservableObject {
    @Published private(set) var visible = false
    @Published private(set) var palace = false
    private var target = false
    private var showPalace = false
    func update(visible: Bool, palace: Bool = false) {
        guard visible != target || palace != showPalace else { return }
        target = visible
        showPalace = palace
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.visible != self.target { self.visible = self.target }
            if self.palace != self.showPalace { self.palace = self.showPalace }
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
                        Text("回正").font(Theme.caption)
                    }
                    .frame(minWidth: 44, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltSubtle)
                .accessibilityLabel("地图朝北，保留倍率")
                if lens.palace && controller.display.cityIcons {
                    let night = controller.display.palaceNight ?? false
                    Button {
                        controller.display.palaceNight = !night
                    } label: {
                        VStack(spacing: 2) {
                            Text(night ? "日景" : "夜景").font(Theme.caption)
                            Text("预览").font(Theme.caption).foregroundStyle(Theme.gold)
                        }
                        .frame(minWidth: 44, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltSubtle)
                    .accessibilityLabel(night ? "城镇日景预览" : "城镇夜景预览")
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                controller.onLensFrame?(frame)
            }
            .onDisappear { controller.onLensFrame?(nil) }
            .foregroundStyle(Theme.ink)
            .background(Theme.cloudGlass, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
        }
    }
}
