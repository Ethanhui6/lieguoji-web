import SwiftUI

/// Camera motion itself must not invalidate the main HUD on every frame.
@MainActor final class MapLensState: ObservableObject {
    @Published private(set) var visible = false
    private var target = false
    func update(visible: Bool) {
        guard visible != target else { return }
        target = visible
        DispatchQueue.main.async { [weak self] in
            guard let self, self.visible != self.target else { return }
            self.visible = self.target
        }
    }
}

struct MapLensTools: View {
    @ObservedObject var lens: MapLensState
    let controller: MapController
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
            }
            .foregroundStyle(Theme.ink)
            .background(Theme.cloudGlass, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.hud, style: .continuous))
        }
    }
}
