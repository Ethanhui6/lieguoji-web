import Foundation

/// Compile with MapCamera, MapLODLayout, MapAnnotationLayout and MapNoticePlacement.
@main enum MapNotice801Probe {
    typealias Troop = MapAnnotationLayout.ProjectedTroop

    static func main() {
        let phone = CGSize(width: 402, height: 874)
        let world = CGSize(width: 1600, height: 900)
        let news = CGRect(x: 22, y: 116, width: 358, height: 70)
        let dock = CGRect(x: 0, y: 685, width: 402, height: 88)
        let toast = CGRect(x: 21, y: 646, width: 360, height: 44)
        let portrait = MapHUDLayout(top: 48, bottom: 155,
            insets: .init(top: 62, bottom: 34, rail: false))
        let flat = MapCamera(centerX: 800, centerY: 450, scale: 3)
        func icon(_ id: Int, _ x: Float, _ y: Float) -> Troop {
            .init(spriteIdx: id, sx: x, sy: y, markerSize: 32, spreadX: 0, spreadY: 0, inViewport: true)
        }
        func placed(_ box: CGRect, _ kind: MapNoticePlacement.Kind, _ camera: MapCamera,
                    _ troops: [Troop] = [], _ route: [SIMD2<Float>] = [],
                    hud: MapHUDLayout = portrait, viewport: CGSize = phone, previous: CGSize = .zero, positioned: Bool = false) -> CGRect {
            let shift = MapNoticePlacement.offset(kind: kind, anchor: box, viewport: viewport,
                hud: hud, camera: camera, map: world, roller: 84,
                troops: troops, selected: { $0 == 1 }, route: route, previous: previous, positioned: positioned)
            return box.offsetBy(dx: shift.width, dy: shift.height)
        }
        precondition(placed(news, .news, flat) == news)
        precondition(placed(dock, .dock, flat) == dock)
        // Recreate the photographed 04g corner, then all four corners with
        // varied headings, pitch and the inverse world offset of the lens.
        var corners = 0
        for angle in stride(from: 0, to: 360, by: 15) {
            for x in [0.0, 1600.0] {
                for y in [0.0, 900.0] {
                    let top = y == 0
                    let target = CGPoint(x: x == 0 ? 158 : 244, y: top ? 160 : 750)
                    var cam = flat.oriented(heading: Double(angle) * .pi / 180, pitch: 0.35)
                    let delta = cam.worldDelta(Double(target.x - phone.width / 2), Double(target.y - phone.height / 2))
                    cam.centerX = x - delta.x
                    cam.centerY = y - delta.y
                    let rect = placed(top ? news : dock, top ? .news : .dock, cam)
                    precondition(!rect.insetBy(dx: -92, dy: -92).contains(target))
                    precondition(CGRect(origin: .zero, size: phone).contains(rect))
                    corners += 1
                }
            }
        }
        // Ordinary units at the alternatives cannot displace the selected army.
        let busy = [icon(1, 203, 720), icon(2, 106, 605), icon(3, 121, 532)]
        let moved = placed(dock, .dock, flat, busy)
        precondition(moved.maxY < 679 && moved.minY >= phone.height / 2)
        var lifted = portrait
        lifted.dockLift = dock.minY - moved.minY
        let pill = placed(toast, .toast, flat, busy, hud: lifted)
        precondition(pill.maxY + 8 <= moved.minY)
        precondition(placed(news, .news, flat, [icon(2, 160, 140)]).minY > news.maxY)
        precondition(placed(news, .news, flat, previous: CGSize(width: 0, height: 82)).minY == news.minY + 82)
        let down = CGSize(width: 0, height: 82)
        for x in stride(from: Float(136), through: 260, by: 1) {
            let held = placed(news, .news, flat, [icon(2, x, 230)], previous: down)
            precondition(held.minY == news.minY + down.height)
            let selected = placed(news, .news, flat, [icon(1, x, 230)], previous: down)
            precondition(selected.minY != held.minY)
        }
        for frame in 0..<240 {
            let y = Float(frame.isMultiple(of: 2) ? 140 : 230)
            let passing = [icon(2, 154, y), icon(3, 182, y)]
            precondition(placed(news, .news, flat, passing, positioned: true) == news)
            let held = placed(news, .news, flat, passing, previous: down, positioned: true)
            precondition(held.minY == news.minY + down.height)
            let priority = placed(news, .news, flat, passing + [icon(1, 165, 140)], positioned: true)
            precondition(priority.minY > news.maxY)
        }
        let crowd = (2...5).map { icon($0, 166, 140) }
        precondition(placed(news, .news, flat, crowd, positioned: true).minY > news.maxY)
        let stale = placed(news, .news, flat, previous: CGSize(width: 320, height: 82))
        precondition(stale == news)
        let route: [SIMD2<Float>] = [SIMD2(620, 354), SIMD2(990, 354)]
        precondition(placed(news, .news, flat, [], route).minY > news.maxY)
        precondition(!MapNoticePlacement.crosses(CGPoint(x: 0, y: 100), CGPoint(x: 25, y: 500), news))
        precondition(MapNoticePlacement.crosses(CGPoint(x: 0, y: 122), CGPoint(x: 420, y: 152), news))
        precondition(MapNoticePlacement.crosses(CGPoint(x: 70, y: 10), CGPoint(x: 70, y: 210), news))

        let wide = CGSize(width: 874, height: 402)
        var side = MapHUDLayout(top: 47, bottom: 0,
            insets: .init(bottom: 21, leading: 62, trailing: 62, sidebar: 350, rail: true))
        let sideToast = CGRect(x: 126, y: 282, width: 330, height: 44)
        let left = placed(sideToast, .toast, flat, [icon(1, 178, 317)], hud: side, viewport: wide)
        precondition(left.maxX <= 462 && left.minX >= 124 && !left.contains(CGPoint(x: 178, y: 317)))
        var layout = MapAnnotationLayout()
        func set(_ size: CGSize, _ hud: MapHUDLayout) {
            layout.begin()
            _ = layout.finish(viewport: size, chrome: hud)
        }
        set(wide, side)
        precondition(layout.safeRect.minX == 124 && layout.safeRect.maxX == 462)
        precondition(!layout.allowsFloat(CGRect(x: 465, y: 120, width: 80, height: 18)))
        side.insets.sidebar = 0
        set(wide, side)
        precondition(layout.allowsFloat(CGRect(x: 465, y: 120, width: 80, height: 18)))
        set(phone, lifted)
        precondition(layout.safeRect.minY == 110 && layout.safeRect.maxY == Float(moved.minY))
        set(phone, portrait)
        precondition(layout.safeRect.minX == 0 && layout.safeRect.maxX == 402 && layout.safeRect.maxY == 685)
        var clean = portrait
        clean.mode = .expandOnly
        clean.bottom = 0
        set(phone, clean)
        precondition(!layout.allowsFloat(CGRect(x: 340, y: 82, width: 18, height: 18)))
        clean.mode = .hidden
        set(phone, clean)
        precondition(layout.allowsFloat(CGRect(x: 340, y: 82, width: 18, height: 18)))

        let army = (0..<2000).map { icon($0, Float($0 % 402), Float(($0 * 13) % 874)) }
        var checksum: CGFloat = 0
        let start = Date()
        for n in 0..<250 {
            var cam = flat
            cam.centerX += Double(n)
            checksum += placed(news, .news, cam, army, route).minY
        }
        let ms = Date().timeIntervalSince(start) * 1000
        precondition(checksum > 0)
        print("PASS \(corners) corners, troops, route segments, dock/undo, rotation, sidebar return and clean mode")
        print("2000 projected troops × 250 placements: \(ms) ms, checksum \(checksum)")
    }
}
