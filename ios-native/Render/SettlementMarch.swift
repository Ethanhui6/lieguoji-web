import Foundation
import LieguojiCore

/// A short, visual continuation of an authenticated land journey. Nothing in
/// here can complete an order, move a unit in the simulation or change its ID.
struct SettlementMarch {
    typealias Point = SIMD2<Float>
    typealias Site = SettlementLayout.Instance

    /// In PalaceMesh coordinates, from the apron to the guard post. Both
    /// levels of detail share these streets. The north court has a solid hall.
    struct Street {
        let gate: CityGate
        let palace: Bool
        var medium = false
        private var edge: Float { medium ? 4.16 : 2.96 }

        var apron: Point {
            switch gate {
            case .north: return Point(0, palace ? -4.06 : -edge)
            case .east:  return palace ? Point(4.48, 0.41) : Point(edge, 0)
            case .south: return Point(0, palace ? 4.06 : edge)
            case .west:  return palace ? Point(-4.48, 0.41) : Point(-edge, 0)
            }
        }
        var post: Point { palace ? Point(0, 0.41) : .zero }
        var length: Float {
            if !palace { return edge }
            switch gate {
            case .north: return 0.81 + 2.15 + 3.66 + 2.15
            case .south: return 3.65
            case .east, .west: return 4.48
            }
        }
        func local(_ fraction: Float) -> Point {
            if fraction <= 0 { return apron }
            if fraction >= 1 { return post }
            guard palace && gate == .north else { return apron + (post - apron) * fraction }
            let d = length * fraction
            if d <= 0.81 { return Point(0, -4.06 + d) }
            if d <= 2.96 { return Point(d - 0.81, -3.25) }
            if d <= 6.62 { return Point(2.15, -3.25 + (d - 2.96)) }
            return Point(length - d, 0.41)
        }

        /// Taper the final approach along the outside of the wall. A moving
        /// snapshot can reach the apron, never the courtyard, even if local
        /// interpolation has already reached the reported destination.
        func approach(_ point: Point, at site: Site) -> Point {
            let delta = (point - site.center) / site.factor
            let entrance = apron
            let along: Float
            switch gate {
            case .north: along = -delta.y
            case .south: along = delta.y
            case .east: along = delta.x
            case .west: along = -delta.x
            }
            let edge = max(abs(entrance.x), abs(entrance.y))
            if along >= edge + 1.6 { return point }
            // A winding final leg can still be off to one side of the
            // entrance. Do not pull the marker across an entire river bend.
            let radial = min(hypot(delta.x, delta.y),
                             hypot(point.x-site.anchor.x, point.y-site.anchor.y)/site.factor)
            let t = min(1, max(0, (max(along,radial) - edge) / 1.6))
            let blend = t * t * (3 - 2 * t)
            let outside = site.center + entrance * site.factor
            return outside + (point - outside) * blend
        }
    }

    let city: Int
    let province: Int
    let nation: Int
    private(set) var gate: CityGate
    private(set) var progress: Float
    private(set) var exiting = false
    private var departureProgress: Float = 1
    private(set) var position: Point
    private(set) var pending = false
    private var lastFrame: Double

    init(site: Site, nation: Int, gate: CityGate, arrived: Bool, now: Double) {
        self.city = site.city
        self.province = site.province
        self.nation = nation
        self.gate = gate
        progress = arrived ? 1 : 0
        lastFrame = now
        let street = Street(gate: gate, palace: site.shape == 3, medium: site.medium)
        position = site.center + street.local(progress) * site.factor
    }

    mutating func resetClock(_ now: Double) { lastFrame = now }

    /// The matching graph leg supplies the outside position. It never advances
    /// the gate animation or changes an order, arrival status, or unit identity.
    mutating func followApproach(_ point: Point) {
        guard !exiting, progress == 0, !pending else { return }
        position = point
    }

    /// The sprites are spaced in screen points. Project the tangent of
    /// the actual gate segment so a quarter turn also turns the column.
    func trailingDirection(site: Site, camera: MapCamera) -> Point {
        let street = Street(gate: gate, palace: site.shape == 3, medium: site.medium)
        let tangent = street.local(progress+0.002) - street.local(progress-0.002)
        let d = camera.screenDelta(Double(tangent.x),Double(tangent.y))
        let length = max(0.000001,hypot(d.x,d.y))
        return Point(Float(d.x/length),Float(d.y/length)) * (exiting ? 1 : -1)
    }

    /// Only look up the province explicitly bound by the engine. A second
    /// city in view or a neighbouring province can never inherit the visit.
    static func project(previous: Self?, sites: [Int: Site], nation: Int, province: Int?,
                        gate: CityGate?, travel: String, raw: Point, waypoints: [Point],
                        closingTail: Bool, now: Double, playing: Bool, reduced: Bool,
                        fighting: Bool = false) -> Self? {
        let moving = travel == "moving"
        guard moving || travel == "arrived" else { return nil }
        let previous = previous?.nation == nation ? previous : nil
        if moving, var prior = previous, prior.progress > 0 || prior.exiting,
           let site = sites[prior.province], !site.displayOnly, site.city == prior.city,
           prior.leave(site: site, raw: raw, waypoints: waypoints) {
            return prior
        }
        guard let gate, let province, let site = sites[province], !site.displayOnly else { return nil }
        let d = raw - site.center
        guard abs(d.x) <= 8, abs(d.y) <= 8 else { return nil }
        let continuing = previous?.city == site.city && previous?.gate == gate && previous?.exiting == false
        // A fresh load at rest may start at the post. An unconsumed final
        // leg must still reach the apron before the courtyard, even on contact.
        var walk = (continuing ? previous : nil) ?? Self(site: site, nation: nation, gate: gate,
                                                         arrived: !moving && !closingTail, now: now)
        walk.enter(site: site, raw: raw, arrived: !moving, closingTail: closingTail,
                   now: now, playing: playing && !fighting, reduced: reduced && !fighting)
        // Do not run an animation clock for a held column. Departures above
        // remain driven exclusively by distance along the authenticated march.
        if fighting { walk.pending = false }
        return walk
    }

    /// Only a live approach can play an entrance. Restoring an arrived unit
    /// instantiates it at its post. Repeated snapshots do not restart the walk.
    mutating func enter(site: Site, raw: Point, arrived: Bool, closingTail: Bool,
                        now: Double, playing: Bool, reduced: Bool) {
        let street = Street(gate: gate, palace: site.shape == 3, medium: site.medium)
        let dt = Float(MarchFrame.elapsed(now - lastFrame))
        if now.isFinite && now > lastFrame { lastFrame = now }
        if !arrived {
            progress = 0
        } else if reduced {
            progress = 1
        } else if !closingTail && playing {
            progress = min(1, progress + dt * 13 / street.length)
        }
        pending = arrived && progress < 1
        position = progress > 0 ? site.center + street.local(progress) * site.factor
                                : street.approach(raw, at: site)
    }

    /// The first nonzero leg of a new order selects the exit. If interrupted
    /// inside a gate, retrace that street from the current step. The distance
    /// along the real march, not a second timer, drives the departure.
    mutating func leave(site: Site, raw: Point, waypoints: [Point]) -> Bool {
        let delta = raw - site.anchor
        let distance = hypot(delta.x, delta.y) / site.factor
        guard distance.isFinite, distance < 6.8 else { return false }
        if !exiting {
            if progress == 1 {
                let next = waypoints.first { p in
                    let d = p - site.anchor
                    return abs(d.x) + abs(d.y) > 0.05
                }
                let first = next.map { $0 - site.anchor } ?? delta
                if abs(first.x) + abs(first.y) <= 0.05 { return true }
                gate = abs(first.x) > abs(first.y) ? (first.x > 0 ? .east : .west)
                                                  : (first.y > 0 ? .south : .north)
            }
            departureProgress = progress
            exiting = true
            pending = false
        }
        let street = Street(gate: gate, palace: site.shape == 3, medium: site.medium)
        let end = street.apron
        let edge = max(abs(end.x), abs(end.y))
        // A half-entered column starts retracing immediately. Subtracting
        // from a full street first used to hold it still until the raw march
        // had covered the unvisited half of that street.
        progress = min(progress, departureProgress * max(0, 1 - distance / edge))
        if progress > 0 {
            position = site.center + street.local(progress) * site.factor
        } else {
            let t = min(1, max(0, (distance - edge) / 2))
            let outside = site.center + end * site.factor
            position = outside + (raw - outside) * (t * t * (3 - 2 * t))
            if t >= 1 { return false }
        }
        return true
    }
}
