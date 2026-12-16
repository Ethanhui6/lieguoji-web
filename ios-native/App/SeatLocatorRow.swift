import SwiftUI
import LieguojiCore

/// A local navigation choice. The source of a map command stays unchanged.
struct SeatLocatorEntry: Identifiable, Equatable {
    let worldID: UUID
    let epoch: Int
    let source: Int
    let sourceID: String
    let id: Int
    let provinceID: String
    let name: String

    @MainActor
    static func choices(in source: Int, model: GameModel) -> [Self] {
        guard model.phase == .playing, !model.replayActive, !model.controller.replayLocked,
              let provinces = model.map?.meta.provinces, let owners = model.state?.owners,
              provinces.indices.contains(source), owners.indices.contains(source) else { return [] }
        let world = model.worldID, epoch = model.worldEpoch
        let nearby = model.controller.seatAlternatives(in: source, worldID: world)
        guard !nearby.isEmpty else { return [] }
        var seen = Set<Int>()
        return nearby.compactMap { alt in
            guard alt != source, provinces.indices.contains(alt), owners.indices.contains(alt),
                  seen.insert(alt).inserted else { return nil }
            let place = provinces[alt]
            let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            return Self(worldID: world, epoch: epoch, source: source, sourceID: provinces[source].id,
                        id: alt, provinceID: place.id, name: name)
        }
    }
}

struct SeatLocatorRow: View {
    @ObservedObject var model: GameModel
    let province: Int
    let open: (Int) -> Void

    var body: some View {
        let nearby = SeatLocatorEntry.choices(in: province, model: model)
        if !nearby.isEmpty {
            VStack(spacing: 6) {
                ForEach(nearby) { seat in
                    Button {
                        // Recheck membership, names and identities when the tap finishes.
                        guard SeatLocatorEntry.choices(in: province, model: model).contains(seat) else { return }
                        open(seat.id)
                    } label: {
                        HStack(spacing: 8) {
                            PhosphorIcon(glyph: .region, size: 17, weight: .light)
                                .accessibilityHidden(true)
                            Text("附近州治 · \(seat.name)")
                                .font(Theme.body)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            PhosphorIcon(glyph: .chevronRight, size: 12, weight: .light)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(Theme.tealInk)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: GiltTokens.Space.minTouch)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.giltRow)
                    .accessibilityHint("打开州郡详情并在地图上定位州治")
                    .accessibilityIdentifier("province.nearbySeat.\(seat.id)")
                }
            }
            .padding(.horizontal, Theme.Layout.pageInset)
        }
    }
}
