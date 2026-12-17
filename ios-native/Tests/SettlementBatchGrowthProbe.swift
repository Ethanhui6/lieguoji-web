import Foundation
@testable import LieguojiCore

/// Compare the live CPU grouping methods with their pre-change versions. No GPU simulation.
@main enum SettlementBatchGrowthProbe {
    typealias City = SettlementLayout.Instance
    typealias Placement = SettlementBatchGrowth.Placement
    static let steps = 240

    static func equal(_ a: [[Placement]], _ b: [[Placement]]) -> Bool {
        a.count == b.count && a.indices.allSatisfy { i in
            a[i].withUnsafeBytes { x in b[i].withUnsafeBytes { y in x.elementsEqual(y) } }
        }
    }

    static func check(_ a: BatchFixture, _ b: BatchFixture, _ step: Int) {
        precondition(a.activeCityBatches == b.activeCityBatches && a.activePrecinctBatches == b.activePrecinctBatches &&
                     a.showsMarketGates == b.showsMarketGates && a.architectureEra == b.architectureEra &&
                     a.placedCities == b.placedCities && equal(a.settlementBatches, b.settlementBatches) &&
                     equal(a.precinctBatches, b.precinctBatches), "Different placement data at step \(step)")
    }

    static func benchmark(_ name: String, frames: [[City]], make: () -> BatchFixture) {
        precondition(frames.count == steps)
        let old = make(), current = make()
        var peak = 0, waterfront = 0, districts = 0
        for (step, items) in frames.enumerated() where !items.isEmpty {
            old.baseline(items, gates: false)
            current.updateCityBatches(items, gates: false)
            check(old, current, step)
            peak = max(peak, items.count)
            waterfront += items.filter { $0.bank != nil }.count
            districts += current.activePrecinctBatches.count
        }
        precondition(old.rebuilds > 0 && old.rebuilds == current.rebuilds + current.refreshes)
        // Validate unchanged release and a repeated frame with route/era changes.
        if let last = frames.last(where: { !$0.isEmpty }) {
            for gate in [false, true, true, false] {
                old.baseline(last, gates: gate)
                current.updateCityBatches(last, gates: gate)
                check(old, current, steps)
            }
            old.activeEra = old.activeEra == "modern" ? "ww2" : "modern"
            current.activeEra = old.activeEra
            old.baseline(last, gates: false)
            current.updateCityBatches(last, gates: false)
            check(old, current, steps + 1)
            old.placedCities.removeAll()
            current.placedCities.removeAll()
            current.settlementGrowth = SettlementBatchGrowth()
            old.baseline(last, gates: false)
            current.updateCityBatches(last, gates: false)
            check(old, current, steps + 2)
        }

        func sample(_ improved: Bool) -> (Int, Int, Double) {
            let b = make()
            let start = DispatchTime.now().uptimeNanoseconds
            if improved {
                for items in frames where !items.isEmpty { b.updateCityBatches(items, gates: false) }
            } else {
                for items in frames where !items.isEmpty { b.baseline(items, gates: false) }
            }
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            return (b.rebuilds, b.refreshes, Double(elapsed) * 1e-6)
        }
        var before = [Double](), after = [Double]()
        let base = sample(false), fast = sample(true)
        precondition(fast.1 > 0 && fast.0 < base.0, "No grouping work saved on \(name)")
        for i in 0..<65 {
            let first = sample(i % 2 == 0), second = sample(i % 2 != 0)
            if i >= 4 {
                before.append(i % 2 == 0 ? second.2 : first.2)
                after.append(i % 2 == 0 ? first.2 : second.2)
            }
        }
        before.sort()
        after.sort()
        func fmt(_ x: Double) -> String { String(format: "%.4f", x) }
        print("\(name) steps=\(frames.count) active=\(frames.filter { !$0.isEmpty }.count) peakCities=\(peak) waterfrontSamples=\(waterfront) precinctSlots=\(districts) rebuilds=\(base.0)->\(fast.0) refreshes=\(fast.1) medianMs=\(fmt(before[30]))->\(fmt(after[30])) p95Ms=\(fmt(before[57]))->\(fmt(after[57])) ratio=\(fmt(before[30]/after[30])) allBytesEqual=true")
    }

    /// Exercise mirrored slots, waterfront turns that appear/disappear, the 64th bit and invalidations.
    static func stress() {
        func city(_ i: Int, _ scale: Float, _ sea: Bool) -> City {
            let p = SIMD2<Float>(Float(i % 8) * 8, Float(i / 8) * 8)
            let kind = i % 16
            var c = City(city: i, province: i, anchor: p, center: p, factor: scale,
                         shape: kind, detailed: i % 3 == 1, variation: UInt32(i * 13),
                         medium: kind != 3 && i % 3 != 0, alternateWard: i % 2 == 1, alternateQuay: i % 3 == 1)
            if sea && i % 4 != 0 {
                c.bank = .init(point: p + SIMD2(1.2, 2.5), outward: SIMD2(0.6, 0.8), sea: i % 2 == 1,
                               distance: 2.8, quayScale: i % 5 == 0 ? 0.65 : 1)
                c.frontageDirection = c.bank?.outward
                c.frontageKind = c.bank?.shore
            }
            return c
        }
        for sea in [false, true] {
            let frames = (0..<steps).map { step -> [City] in
                let t = Float(step + 1) / Float(steps)
                let factor = 0.48 * (0.26 + 0.74*t*t*(3-2*t))
                return (0..<64).map { city($0, $0 % 5 == 1 ? 0.19 : factor, sea) }
            }
            benchmark("synthetic-64-\(sea ? "water" : "land")", frames: frames) { BatchFixture() }
        }
        // Roads at high magnification should not force an unrelated
        // harbour or hamlet to rebuild its placements at every step.
        let reference = BatchFixture(), coastal = BatchFixture()
        for i in 0..<steps {
            let factor = 0.28 + Float(i % 100) * 0.001
            let sites = [city(1, factor, false), city(2, factor, true)]
            let gates = i % 60 > 3
            reference.baseline(sites, gates: gates)
            coastal.updateCityBatches(sites, gates: gates)
            check(reference, coastal, i)
        }
        precondition(coastal.refreshes > 120)
        print("PASS 240 close-up steps with road visibility changes, exact placements, refreshes", coastal.refreshes)
        let old = BatchFixture(), fast = BatchFixture()
        var set = [city(1, 0.2, false), city(2, 0.3, true)]
        for i in 0..<140 {
            switch i % 7 {
            case 0: set = [city(1, 0.2, false), city(2, 0.3, true)]
            case 1: set[0] = city(1, 0.21, false)
            case 2: set.swapAt(0,1)
            case 3: set.append(city(1, 0.4, false))
            case 4: set[0] = city(2, 0.35, true)
            case 5: set[0].grade = SIMD2(0.1,-0.03)
            default: set[1].alternateWard.toggle()
            }
            old.baseline(set, gates: false)
            fast.updateCityBatches(set, gates: false)
            check(old, fast, i)
        }
        print("structuralChecks=140 stride=\(MemoryLayout<Placement>.stride)")
    }

    static func audit(_ sc: HistoricalScenario, inputs: CreationMap.Inputs, atlas: URL) throws {
        Session.releaseWorldGlobals()
        let field = RegionalPlayfield.prepare(sc, document: inputs.document, atlas: atlas)!
        var opt = NativeCreation.Options(seed: "real-\(sc.id)", template: "continents", count: sc.nations.count,
                                         cityCount: sc.provinceCount, relations: "historical")
        opt.historicalScenario = sc
        opt.realisticGeography = true
        opt.organicBorders = true
        opt.historicalRoute = "historical"
        opt.eventControl = "historical"
        opt.provinceGranularity = .ultraFine
        let built = try field.withMap {
            try NativeCreation.generate(opt, inputs: inputs, worldId: sc.id, runId: "regional",
                topologyProvider: EmptyScenarioTopologyProvider(), deferStaticsEncoding: true)
        }
        let map = built.directWorldMap!
        let styles = SettlementLayout.openingStyles(map)
        let layout = SettlementLayout(map, openingStyles: styles)
        let architecture = SettlementArchitecture.Index(map: map, styles: styles)
        let view = (width: 390.0, height: 844.0)
        let size = (width: Double(map.width), height: Double(map.height))
        let bounds = MapCamera.scaleBounds(map: size, viewport: view)
        var capitals = [Int: Bool]()
        for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
            capitals[n.capital] = styles.indices.contains(map.meta.cities[n.capital].province)
        }
        let era = sc.eraOverride ?? HistoricalEra.from(year: sc.year).rawValue
        let modern = ["ww1", "ww2", "coldwar", "modern"].contains(era)
        func lens(_ i: Int, _ scale: Double) -> MapCamera {
            let c = map.meta.cities[i]
            return MapCamera(centerX: Double(c.x), centerY: Double(c.y), scale: scale)
                .oriented(heading: 0, pitch: MapCamera.tabletopPitch(at: scale)).clamped(map: size, viewport: view)
        }
        func visible(_ camera: MapCamera, _ previous: [City]) -> [City] {
            layout.visible(camera: camera, viewport: view, modern: modern, capitals: capitals, previous: previous)
        }
        var anchor = 0, density = -1
        for i in map.meta.cities.indices {
            let n = visible(lens(i, 10.5), []).count
            if n > density { anchor = i; density = n }
        }
        print("scenario=\(sc.id) anchorCity=\(anchor) terrainCells=\(map.cellCount) cities=\(map.meta.cities.count) modern=\(modern)")
        func make() -> BatchFixture {
            let b = BatchFixture()
            b.openingStyles = styles
            b.settlementLayout = layout
            b.architecture = architecture
            b.activeEra = era
            return b
        }
        for (first,last) in [(8.0,13.0),(13.0,8.0),(6.0,22.0)] {
            var camera = lens(anchor,first)
            let factor = pow(last / first, 1 / Double(steps))
            var frames = [[City]]()
            for _ in 0..<steps {
                camera = camera.zoomed(by: factor, anchorX: view.width/2, anchorY: view.height/2,
                                       viewport: view, bounds: bounds, tabletop: true).clamped(map: size, viewport: view)
                frames.append(visible(camera,frames.last ?? []))
            }
            let name = "\(sc.id)-\(Int(first))to\(Int(last))"
            benchmark(name, frames: frames, make: make)
            if first == 8 {
                // Force mixed public uses only in this separate synthetic district case.
                let publicSites = frames.flatMap { $0 }.filter { layout.firstCity[$0.province] == $0.city }
                benchmark(name + "-synthetic-precincts", frames: frames) {
                    let b = make()
                    for site in publicSites {
                        b.precinctIndex[site.anchor] = [.holy, .wonder, .ruin]
                        b.shownPrecincts.insert(site.anchor)
                    }
                    return b
                }
            }
        }
    }

    static func main() throws {
        precondition(MemoryLayout<Placement>.stride == 48)
        stress()
        let atlas = NativeCreationTests.resources.appendingPathComponent("HistoricalAtlas")
        HistoricalBasemaps.registerDefaultAtlasDirectory(atlas)
        HistoricalBasemaps.loadAtlasDirectory(atlas)
        let inputs = try NativeCreationTests.inputs()
        for id in ["sengoku_1560", "ww2_europe_1939", "modern_2025"] {
            try audit(HistoricalScenarios.allScenarios.first { $0.id == id }!, inputs: inputs, atlas: atlas)
        }
    }
}
