import Foundation
@testable import LieguojiCore

@main enum CombatOverview667Probe {
    typealias Marker = BattleFeedback.Marker
    typealias Budget = ScaleAdaptiveCombatBudget

    static func require(_ success: Bool, line: Int = #line) {
        guard !success else { return }
        FileHandle.standardError.write(Data("FAIL at line \(line)\n".utf8))
        fatalError()
    }

    static func main() {
        let size = CGSize(width: 390, height: 844)
        let near = MapCamera(centerX: 800, centerY: 450, scale: 2.0)
        let far = MapCamera(centerX: 800, centerY: 450, scale: 1.0)
        var overview = CombatOverview()
        let siege = Marker(key: "s", x: 800, y: 450, title: "城防余 37%", role: .siege)
        let retreat = Marker(key: "r", x: 865, y: 555, title: "退却", heading: SIMD2(1,0), role: .retreat)
        let push = Marker(key: "b", x: 735, y: 345, title: "突破·退却", expires: 12, breakthrough: true)
        var pressure = ContactPressure()
        require(pressure.title == nil)
        pressure.add(encircled: true, cutSupply: false)
        pressure.add(encircled: true, cutSupply: true)
        require(pressure.title == "受围 · 断粮" && pressure.summary == "受围 2 支 · 断粮 1 支")
        require(ContactPressure.summary(encircled: -1, cutSupply: 0) == nil)
        let busy = Marker(key: "pressure", x: 800, y: 450, title: pressure.title!, role: .contact)
        for lens in [near, far] {
            overview.arrange([busy], camera: lens, viewport: size, enabled: true, highLoad: false, now: 9)
            let occupied = overview.labels[0].rect
            overview.arrange([busy], camera: lens, viewport: size, enabled: true, highLoad: false, now: 9,
                             blocked: { occupied.intersects($0) })
            require(overview.labels.count == 1 && !occupied.intersects(overview.labels[0].rect))
            overview.arrange([busy], camera: lens, viewport: size, enabled: true, highLoad: false, now: 9,
                             blocked: { _ in true })
            require(overview.labels.isEmpty)
        }
        print("PASS separate supply and encirclement, badge avoidance at near/far and fully blocked view")
        overview.arrange([siege], camera: near, viewport: size, enabled: true, highLoad: false, now: 9,
                         blocked: { $0.width > 44 })
        require(overview.labels.map(\.title) == ["围城"])
        overview.arrange([siege], camera: near, viewport: size, enabled: true, highLoad: false, now: 9,
                         blocked: { _ in true })
        require(overview.labels.isEmpty)
        let sparse = [push, siege, retreat]
        require(push.departure(at: 10)!.delay > 1.75)
        require(abs(push.departure(at: 11.9)!.offset - 0.14) < 0.0001)
        require(push.departure(at: 12) == nil && siege.departure(at: 10) == nil)
        require(retreat.departure(at: 10) == nil)
        for high in [false, true] {
            overview.arrange(sparse, camera: near, viewport: size, enabled: true, highLoad: high, now: 11.5)
            require(overview.labels.map(\.title) == ["突破·退却", "城防余 37%", "退却 →"])
            overview.arrange(sparse, camera: far, viewport: size, enabled: true, highLoad: high, now: 11.5)
            require(overview.labels.map(\.title) == ["突破", "围城", "退却"])
            overview.arrange(sparse, camera: far, viewport: size, enabled: true, highLoad: high, now: 12)
            require(overview.labels.map(\.title) == ["围城", "退却"])
            overview.arrange(sparse, camera: far, viewport: size, enabled: false, highLoad: high, now: 11)
            require(overview.labels.isEmpty)
        }
        var pile = [Marker(key: "off", x: -1, y: -1, title: "画外", breakthrough: true),
                    Marker(key: "old", x: 800, y: 450, title: "过期", expires: 9),
                    Marker(key: "bad", x: .nan, y: 450, title: "无效")]
        for n in 0..<190 {
            pile.append(Marker(key: "c\(n)", x: 648 + Double(n % 8)*42, y: 80 + Double(n / 8)*30,
                               title: "交锋", role: .contact))
        }
        pile += sparse
        for high in [true, false] {
            for step in 0..<240 {
                let t = Double(step) / 239
                let cam = MapCamera(centerX: 800 + 10 * sin(3*t), centerY: 450, scale: 0.88 + 0.2*t)
                    .oriented(heading: 0.36*t, pitch: 0.16*t)
                overview.arrange(pile, camera: cam, viewport: size, enabled: true, highLoad: high, now: 10 + t)
                let a = overview.labels
                require(a.count <= (high ? 8 : 14) && a.prefix(3).map(\.title) == ["突破", "围城", "退却"])
                for (i,label) in a.enumerated() {
                    require(label.index >= 3)
                    let r = label.rect
                    require(r.minX >= 6 && r.maxX <= size.width-6 && r.minY >= 6 && r.maxY <= size.height-6)
                    for prev in a.prefix(i) { require(!prev.rect.intersects(r)) }
                }
                overview.arrange(pile, camera: cam, viewport: size, enabled: true, highLoad: high, now: 10+t)
                require(overview.labels == a)
            }
        }
        let same = CGPoint(x: 10, y: 12)
        let cases = (0..<500).map { Budget.Candidate(index:$0,kind:.contact,point:same) }
        require(Budget.order(cases, viewport: size, scale: 1, highLoad: false).count <= 2)
        require(Budget.order(cases, viewport: size, scale: 1.75, highLoad: true) == Array(0..<500))
        require(Budget.order(cases, viewport: .zero, scale: 1, highLoad: true).isEmpty)
        require(Budget.order(cases, viewport: size, scale: .nan, highLoad: true).isEmpty)
        print("PASS near progress/direction, far priorities, expiry, sight, 480 dense layouts, no overlap, replay stable")
    }
}
