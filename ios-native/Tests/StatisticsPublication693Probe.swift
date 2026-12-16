import Foundation

@main enum StatisticsPublication693Probe {
    @MainActor static func main() {
        let model = StatisticsSheetVM(), world = UUID()
        typealias Key = StatisticsRead.Publication
        let first = Key(world: world, epoch: 3, edit: 0, day: 540)
        precondition(model.published == nil && model.publish(first))
        for _ in 0..<240 { precondition(!model.publish(first)) }
        let request = first.request(category: "power", retry: 0)
        precondition(!request.canPreviewInline(nations: 0))
        precondition(request.canPreviewInline(nations: 1) && request.canPreviewInline(nations: 64))
        precondition(!request.canPreviewInline(nations: 65))
        precondition(!first.request(category: "wars", retry: 0).canPreviewInline(nations: 32))
        precondition(!first.request(category: "power", retry: 1).canPreviewInline(nations: 32))
        precondition(!request.accepts(first.request(category: "wars", retry: 0), cancelled: false))
        precondition(!request.accepts(first.request(category: "power", retry: 1), cancelled: false))
        for change in [
            Key(world: world, epoch: 3, edit: 1, day: 540),
            Key(world: world, epoch: 3, edit: 1, day: 541),
            Key(world: world, epoch: 4, edit: 1, day: 541),
            Key(world: UUID(), epoch: 4, edit: 1, day: 541)
        ] {
            precondition(model.publish(change) && model.published == change)
            precondition(!model.publish(change))
            precondition(!request.accepts(change.request(category: "power", retry: 0), cancelled: false))
        }
        print("PASS 240 duplicate publications ignored, edits, category, retry, day, epoch and world")
    }
}
