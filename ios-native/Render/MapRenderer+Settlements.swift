import UIKit
import MetalKit
import LieguojiCore

extension MapRenderer {

    /// Static buffers are shared by the title, game and restored worlds on this device.
    /// Built lazily per visible slot so cold launch allocates zero unused settlement buffers.
    enum PrecinctAssets {
        struct SlotCut {
            let mesh: MTLBuffer
            let indices: MTLBuffer
            let count: Int
            let studySpans: [StudyReplacement]?
        }
        static func cut(for slot: Int, mesh: MTLBuffer, replacements: [StudyReplacement]?,
                        device: MTLDevice) -> SlotCut? {
            let id = slot / 2
            let isCapitalModel = SettlementArchitecture.Model(rawValue: id - SettlementArt.count)?.capital == true
            guard id < 16 || (SettlementArt.centres..<SettlementArt.count).contains(id) || isCapitalModel else {
                return nil
            }
            let count = mesh.length / MemoryLayout<PalaceMesh.Vertex>.stride
            let source = UnsafeBufferPointer(
                start: mesh.contents().assumingMemoryBound(to: PalaceMesh.Vertex.self),
                count: count
            )
            let kept = SettlementPrecinct.kept(source, palace: id == 3 || isCapitalModel)
            guard !kept.isEmpty else { return nil }
            let mapped = replacements.map { StudyGeometry.retainedSpans($0, in: kept) }
            let spans = (mapped?.isEmpty == false) ? mapped : nil
            let indexBuf = kept.withUnsafeBytes { raw -> MTLBuffer? in
                guard let start = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: raw.count, options: .storageModeShared)
            }
            guard let indexBuf else { return nil }
            return SlotCut(mesh: mesh, indices: indexBuf, count: kept.count, studySpans: spans)
        }

        // Generate the requested building only. The old atlas generated all
        // ten plots × both palace variants × both detail levels on first use.
        static func plot(_ index: Int, device: MTLDevice) -> MTLBuffer? {
            guard let piece = SettlementPrecinct.Piece(rawValue: index / 4) else { return nil }
            let vertices = SettlementPrecinct.mesh(piece, palace: index & 2 != 0, detail: index & 1 != 0)
            return vertices.withUnsafeBytes { raw -> MTLBuffer? in
                guard let start = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: raw.count, options: .storageModeShared)
            }
        }
    }

    final class PalaceAssets {
        static let firstLane = SettlementArchitecture.count * 2
        static let laneParts = 4
        static let firstGate = firstLane + laneParts * 2
        static let slots = firstGate + SettlementRoutes.gateCount
        typealias Placement = SettlementBatchGrowth.Placement
        private let device: MTLDevice
        typealias Requests = SettlementMeshQueue<MapRenderer>
        typealias Job = Requests.Job
        struct Mesh {
            let buffer: MTLBuffer
            var replacements: [StudyReplacement]? = nil
        }
        // The draw pass and publication both run on main. The serial worker
        // gets immutable inputs only and never owns a lock needed by a frame.
        private let requests = Requests()
        private let worker = DispatchQueue(label: "lgj.settlement.mesh", qos: .userInitiated)
        let pipeline: MTLRenderPipelineState
        let studyPipeline: MTLRenderPipelineState
        let depth: MTLDepthStencilState
        let baseSeaDepth: MTLDepthStencilState
        private var cachedMeshes: [Mesh?]
        private var cuts = [Int: PrecinctAssets.SlotCut]()
        private var plots = [Int: MTLBuffer]()
        private var laneStrips = [Bool: MTLBuffer]()
        private var marketGateMesh: MTLBuffer?

        init?(device: MTLDevice, pipeline: MTLRenderPipelineState, studyPipeline: MTLRenderPipelineState) {
            let ds = MTLDepthStencilDescriptor()
            ds.depthCompareFunction = .greaterEqual
            ds.isDepthWriteEnabled = true
            guard let depth = device.makeDepthStencilState(descriptor: ds) else { return nil }
            ds.depthCompareFunction = .less
            guard let sea = device.makeDepthStencilState(descriptor: ds) else { return nil }
            self.device = device
            self.depth = depth
            self.baseSeaDepth = sea
            self.pipeline = pipeline
            self.studyPipeline = studyPipeline
            self.cachedMeshes = Array(repeating: nil, count: Self.slots)
        }

        private func makeLaneStrip(modern: Bool) -> MTLBuffer? {
            if let existing = laneStrips[modern] { return existing }
            typealias C = SIMD3<Float>
            var paving = [PalaceMesh.Vertex]()
            func band(_ left: Float, _ right: Float, _ color: C) {
                for p in [SIMD2<Float>(left,0), SIMD2(right,0), SIMD2(right,1),
                          SIMD2(left,0), SIMD2(right,1), SIMD2(left,1)] {
                    paving.append(.init(site: SIMD4(p.x,p.y,0.012,0), paint: SIMD4(color,1)))
                }
            }
            let edge = modern ? C(0.81,0.80,0.75) : PalaceMesh.stone * 0.92
            band(-0.16,-0.126,edge)
            band(0.126,0.16,edge)
            band(-0.126,0.126,modern ? C(0.65,0.65,0.62) : PalaceMesh.stone * 1.14)
            let strip = paving.withUnsafeBytes { raw -> MTLBuffer? in
                guard let base = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: base, length: raw.count, options: .storageModeShared)
            }
            if let strip { laneStrips[modern] = strip }
            return strip
        }

        private func makeMarketGate() -> MTLBuffer? {
            if let marketGateMesh { return marketGateMesh }
            let gate = SettlementArchitecture.marketGate().withUnsafeBytes { bytes -> MTLBuffer? in
                guard let start = bytes.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: bytes.count, options: .storageModeShared)
            }
            marketGateMesh = gate
            return gate
        }

        private static func makeCity(_ slot: Int, device: MTLDevice) -> Mesh? {
            var parts = [StudyReplacement]()
            let vertices = SettlementArchitecture.meshParts(slot / 2, detail: slot & 1 != 0) { parts.append($0) }
            let buffer = vertices.withUnsafeBytes { bytes -> MTLBuffer? in
                guard let start = bytes.baseAddress else { return nil }
                return device.makeBuffer(bytes: start, length: bytes.count, options: .storageModeShared)
            }
            guard let buffer else { return nil }
            if parts.isEmpty { return Mesh(buffer: buffer) }
            parts.sort { $0.span.lowerBound < $1.span.lowerBound }
            return Mesh(buffer: buffer, replacements: parts)
        }

        func hasMesh(_ slot: Int) -> Bool {
            cachedMeshes.indices.contains(slot) && cachedMeshes[slot] != nil
        }

        // The first frame always has the same city's normal zoom model, even
        // when jumping straight to 34×. Lanes and gates are not LOD pairs.
        func mesh(for slot: Int, missing: inout Set<Job>) -> Mesh? {
            guard cachedMeshes.indices.contains(slot) else { return nil }
            if let cached = cachedMeshes[slot] { return cached }
            if slot < Self.firstLane {
                let base = Requests.base(slot)
                if base != slot { missing.insert(.city(slot)) }
                if let cached = cachedMeshes[base] { return cached }
                let entry = Self.makeCity(base, device: device)
                cachedMeshes[base] = entry
                return entry
            }
            let buffer = slot < Self.firstGate
                ? makeLaneStrip(modern: slot >= Self.firstLane + Self.laneParts)
                : makeMarketGate()
            guard let buffer else { return nil }
            let entry = Mesh(buffer: buffer)
            cachedMeshes[slot] = entry
            return entry
        }

        func precinctCut(for slot: Int, missing: inout Set<Job>) -> PrecinctAssets.SlotCut? {
            if let cut = cuts[slot] { return cut }
            let base = Requests.base(slot)
            if base != slot { missing.insert(.precinct(slot)) }
            if let cut = cuts[base] { return cut }
            guard let entry = mesh(for: base, missing: &missing) else { return nil }
            let cut = PrecinctAssets.cut(for: base, mesh: entry.buffer,
                                         replacements: entry.replacements, device: device)
            cuts[base] = cut
            return cut
        }

        func plot(_ index: Int, missing: inout Set<Job>) -> MTLBuffer? {
            if let plot = plots[index] { return plot }
            let base = Requests.base(index)
            if base != index { missing.insert(.plot(index)) }
            if let plot = plots[base] { return plot }
            let plot = PrecinctAssets.plot(base, device: device)
            plots[base] = plot
            return plot
        }

        func cancelDetails(for renderer: MapRenderer) {
            requests.replace(renderer, missing: [])
        }

        func requestDetails(_ missing: Set<Job>, for renderer: MapRenderer) {
            requests.replace(renderer, missing: missing)
            if !missing.isEmpty { startNextBatch() }
        }

        private struct Prepared {
            let job: Job
            var mesh: Mesh?
            var cut: PrecinctAssets.SlotCut?
            var plot: MTLBuffer?

            mutating func build(device: MTLDevice) {
                if let slot = job.citySlot, mesh == nil { mesh = PalaceAssets.makeCity(slot, device: device) }
                switch job {
                case .city: break
                case .precinct(let slot):
                    guard let mesh else { return }
                    cut = PrecinctAssets.cut(for: slot, mesh: mesh.buffer,
                                             replacements: mesh.replacements, device: device)
                case .plot(let index):
                    plot = PrecinctAssets.plot(index, device: device)
                }
            }
        }

        private func startNextBatch() {
            let jobs = requests.begin()
            guard !jobs.isEmpty else { return }
            let batch = jobs.map { job in Prepared(job: job, mesh: job.citySlot.flatMap { cachedMeshes[$0] }) }
            let device = self.device
            worker.async { [weak self] in
                let ready = batch.map { item -> Prepared in
                    var result = item
                    result.build(device: device)
                    return result
                }
                DispatchQueue.main.async { [weak self] in self?.publish(ready) }
            }
        }

        private func publish(_ batch: [Prepared]) {
            var ready = Set<Job>()
            for item in batch {
                if let slot = item.job.citySlot, let mesh = item.mesh {
                    cachedMeshes[slot] = mesh
                    ready.insert(.city(slot))
                    if let cut = item.cut {
                        cuts[slot] = cut
                        ready.insert(.precinct(slot))
                    }
                } else if case .plot(let index) = item.job, let plot = item.plot {
                    plots[index] = plot
                    ready.insert(.plot(index))
                }
            }
            let redraw = requests.finish(ready: ready)
            startNextBatch()
            for renderer in redraw where !renderer.released { renderer.onOutlines?() }
        }
    }

    // Camera-independent targets in the current world. These queries are for
    // the paused simulator tour only. Never inject units or fabricate a port.
    func studyTarget(_ kind: StudyKind) -> SIMD2<Float>? {
        if kind == .wharf { return settlementLayout?.tourHoist() }
        guard kind.isMiniature else { return nil }
        for item in placedSprites() {
            let a = item.sprite
            guard a.army >= 0, !a.crossing else { continue }
            let fallback = map.meta.nations.indices.contains(a.nation) ? map.meta.nations[a.nation].culture : ""
            let style = SettlementLayout.style(for: a.culture.isEmpty ? fallback : a.culture)
            let role = UnitArt.role(a.unit)
            let resolvedRole: String = (a.embarked || a.unit == "Transport") ? "Transport" : role
            let modelRole = a.unit == "Fleet" && a.passenger != nil ? "Transport" : resolvedRole
            let key = FieldMiniatures.choose(style: style, era: activeEra, role: modelRole, unit: a.unit, landing: false)
            if !key.kind.water && a.embarked { continue }
            if StudyKind.miniature(for: key, unit: a.unit, era: activeEra) == kind {
                return SIMD2(item.x, item.y)
            }
        }
        return nil
    }
    func submittedStudy(_ kind: StudyKind, near point: SIMD2<Float>) -> Bool {
        guard studies.drew(kind) else { return false }
        if kind.isMiniature {
            for (key, entry) in studyMiniatureCounts where entry.kind == kind && entry.count > 0 {
                if let entries = fieldBatches[key],
                   entries.prefix(entry.count).contains(where: { hypot($0.scene.x - point.x, $0.scene.y - point.y) < 0.65 }) {
                    return true
                }
            }
            return false
        }
        switch kind {
        case .foot, .heavyCavalry, .horseArcher, .westFoot, .islamicFoot,
             .junkWarship, .galleon, .tank, .battleship,
             .samurai, .archer, .warElephant,
             .rifleman, .armoredCar, .merchantShip,
             .halberdier, .musketeer, .fieldCannon,
             .steamTransport, .steppeIndianFoot, .harborPier:
            return false
        case .islamicBazaar, .classicalForum, .eastAsianKura, .industrialStation:
            // A matching landmark elsewhere in the frame cannot certify this town.
            return activeCityBatches.contains { slot in
                StudyKind.building(slot: slot) == kind && settlementBatches[slot].contains {
                    $0.scene.x == point.x && $0.scene.y == point.y
                }
            }
        case .wharf:
            return drawnSettlements.contains { item in
                guard let bank = item.bank, item.detailed, bank.sea, !bank.lake else { return false }
                return bank.point == point && SettlementArt.quay(item.shape,sea:true,lake:false,
                    alternate:item.alternateQuay) == SettlementArt.coast
            }
        case .gate, .imperialHall:
            return drawnSettlements.contains { $0.shape == 3 && $0.detailed && $0.anchor == point }
        case .dome:
            return drawnSettlements.contains { $0.center == point && submittedTown($0.city) &&
                architecture.sites[$0.city].place == .shanghai }
        case .clockTower:
            return drawnSettlements.contains { $0.center == point && submittedTown($0.city) &&
                architecture.sites[$0.city].place == .hongKong }
        case .mountainFort:
            return drawnSettlements.contains { $0.center == point && $0.detailed &&
                architecture.sites.indices.contains($0.city) && architecture.sites[$0.city].upland }
        case .pagoda:
            return drawnSettlements.contains { $0.center == point && $0.detailed &&
                architecture.sites.indices.contains($0.city) && architecture.sites[$0.city].style == 0 }
        case .republicanHall:
            return drawnSettlements.contains { $0.center == point && $0.detailed }
        case .guildTower:
            return drawnSettlements.contains { $0.center == point && $0.detailed }
        case .lighthouse:
            return drawnSettlements.contains { $0.center == point && $0.detailed && $0.bank?.sea == true }
        case .cathedral, .mosque, .temple, .tenshu, .geunjeongjeon, .shikhara, .angkor, .nordicHall, .onionCathedral, .orduPalace, .potala, .andesSun, .teocalli:
            return drawnSettlements.contains { item in
                guard item.shape == 3, item.detailed, item.anchor == point,
                      architecture.sites.indices.contains(item.city) else { return false }
                let site = architecture.sites[item.city]
                if kind == .onionCathedral { return site.slavic }
                if site.slavic { return false }
                let style = site.style
                switch kind {
                case .cathedral: return style == 1 || style == 14
                case .mosque: return style == 5
                case .temple: return style == 6
                case .tenshu: return style == 4
                case .geunjeongjeon: return style == 15
                case .shikhara: return style == 9
                case .angkor: return style == 13
                case .nordicHall: return style == 7
                case .orduPalace: return style == 8
                case .potala: return style == 12
                case .andesSun: return style == 10
                case .teocalli: return style == 11
                default: return false
                }
            }
        }
    }

    func submittedTown(_ index: Int) -> Bool {
        guard let item = drawnSettlements.first(where: { $0.city == index }),
              architecture.sites.indices.contains(index) else { return false }
        let model: SettlementArchitecture.Model
        switch architecture.sites[index].place {
        case .shanghai: model = .bund
        case .hongKong: model = .victoria
        default: return false
        }
        let slot = model.id*2 + (item.detailed ? 1 : 0)
        // A finished worker can publish between a submitted frame and a tour
        // query. Wait for the draw pass that actually replaces the coarse mesh.
        guard !pendingCityDetails.contains(.city(slot)), palaceAssets?.hasMesh(slot) == true else { return false }
        return activeCityBatches.contains(slot) && settlementBatches[slot].contains {
            $0.scene.x == item.center.x && $0.scene.y == item.center.y
        }
    }

    // The dry lot and its landing come from the paused world's layout. Shanghai
    // can face the river in the delta. Hong Kong still needs an open sea quay.
    // A landmark elsewhere or a queued, coarse waterfront cannot certify either.
    func submittedLandmarkQuay(_ site: SettlementLayout.Instance, expected: SettlementLayout.Instance,
                               place: SettlementArchitecture.Place) -> Bool {
        guard site == expected, site.shape == 2, site.detailed, site.medium,
              architecture.sites.indices.contains(site.city), architecture.sites[site.city].place == place,
              let bank = site.bank, !bank.lake, site.frontageKind == bank.shore,
              site.frontageDirection == bank.outward, submittedTown(site.city) else { return false }
        switch (place, bank.shore) {
        case (.shanghai, .river), (.shanghai, .sea), (.hongKong, .sea): break
        default: return false
        }
        let model = SettlementArt.quay(site.shape, sea: bank.sea, lake: bank.lake, alternate: site.alternateQuay)
        let slot = model * 2 + 1
        guard activeCityBatches.contains(slot), settlementBatches.indices.contains(slot),
              !pendingCityDetails.contains(.city(slot)), palaceAssets?.hasMesh(slot) == true else { return false }
        let delta = bank.point - site.center
        let scale = site.factor * bank.quayScale
        return settlementBatches[slot].contains { row in
            row.scene == SIMD4(site.center.x, site.center.y, 0, scale) &&
                row.offset == SIMD4(delta.x, delta.y, 1, 0) &&
                row.basis.x == bank.outward.y && row.basis.y == -bank.outward.x
        }
    }

    func fieldFocus(water: Bool) -> SIMD2<Float>? {
        tourTarget = nil
        for item in placedSprites() where item.sprite.army > -100_000 {
            let role = UnitArt.role(item.sprite.unit)
            if role == "Port" || role == "Merchant" { continue }
            let sailing = item.sprite.embarked || role == "Fleet" || role == "Transport"
            if sailing == water && item.x.isFinite && item.y.isFinite {
                tourTarget = SIMD2(item.x,item.y)
                break
            }
        }
        return tourTarget
    }
    func submittedFigures(water: Bool) -> Bool {
        guard drawFigures, let point = tourTarget,
              abs(camera.centerX-Double(point.x)) < 0.65, abs(camera.centerY-Double(point.y)) < 0.65 else { return false }
        return fieldOrder.contains { key in
            let kind = key.kind
            guard kind != .pier, kind != .beacon, kind != .merchant, kind.water == water,
                  let batch = fieldBatches[key] else { return false }
            return batch.contains { abs($0.scene.x-point.x) < 0.5 && abs($0.scene.y-point.y) < 0.5 }
        }
    }

    // Build static shoreline and neighbour distances off the gesture thread. At most one worker
    // holds a map. An editor burst collapses to the most recent layout when that worker returns.
    func prepareSettlementLayout() {
        guard !released, !layoutBuilding, palaceAssets != nil, settlementLayout == nil else { return }
        let target = map, generation = layoutGeneration, picker = settlementPicker, styles = openingStyles
        layoutBuilding = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let layout = SettlementLayout(target, picker: picker, openingStyles: styles)
            let index = SettlementArchitecture.Index(map: target, styles: styles)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released else { return }
                self.layoutBuilding = false
                guard generation == self.layoutGeneration else { self.prepareSettlementLayout(); return }
                self.settlementLayout = layout
                self.architecture = index
                self.metalLabels?.lakeCenters = layout.lakeCenters
                self.settlementFrame = nil
                if self.camera.scale > 8 || !layout.lakeCenters.isEmpty { self.onOutlines?() }
            }
        }
    }

    private static var settlementResourceChanges: [Notification.Name] {
        [UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification,
         UIApplication.didReceiveMemoryWarningNotification, ProcessInfo.thermalStateDidChangeNotification,
         .NSProcessInfoPowerStateDidChange]
    }

    func observeSettlementResources() {
        for name in Self.settlementResourceChanges {
            NotificationCenter.default.addObserver(self, selector: #selector(clearSettlementRows(_:)),
                                                   name: name, object: nil)
        }
    }

    func stopObservingSettlementResources() {
        palaceAssets?.cancelDetails(for: self)
        for name in Self.settlementResourceChanges {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    @objc private func clearSettlementRows(_ notification: Notification) {
        // A thermal transition can originate on a background queue.
        DispatchQueue.main.async { [weak self] in
            self?.settlementGrowth = SettlementBatchGrowth()
            self?.placedCities.removeAll()
        }
    }

    func invalidateSettlements() {
        palaceAssets?.cancelDetails(for: self)
        pendingCityDetails.removeAll()
        cancelSettlementRoutesBuild()
        settlementGrowth = SettlementBatchGrowth()
        layoutGeneration &+= 1
        ridges = nil
        landscapePlots = LandscapePlots()
        cultivatedGround = nil
        drewSummit = false
        pierPinsDirty = true
        settlementLayout = nil
        architecture = SettlementArchitecture.Index()
        metalLabels?.lakeCenters = [:]
        placedCities.removeAll()
        precinctDirty = true
        approachVertexCount = 0
        approachBufferPool.reset()
        visibleRoutes = nil
        roadSites.removeAll(keepingCapacity: true)
        settlementModels.removeAll(keepingCapacity: true)
        drawnSettlements.removeAll(keepingCapacity: true)
        marchSites.removeAll(keepingCapacity: true)
        cityMarches.removeAll(keepingCapacity: true)
        gateAnimating = false
        armyFramePending = !armySprites.isEmpty
        settlementFrame = nil
        settlementCapitals = nil
    }

    private func queueBuilding(_ slot: Int, _ building: PalaceAssets.Placement) {
        if settlementBatches[slot].isEmpty { activeCityBatches.append(slot) }
        settlementBatches[slot].append(building)
    }

    private func queuePrecinct(_ index: Int, _ instance: PalaceAssets.Placement) {
        if precinctBatches[index].isEmpty { activePrecinctBatches.append(index) }
        precinctBatches[index].append(instance)
    }

    func updatePrecinctPins(_ cities: [SettlementLayout.Instance]) {
        precinctThresholds.reset()
        guard precinctDirty || (!precinctIndex.isEmpty && !cities.isEmpty) || !shownPrecincts.isEmpty else { return }
        precinctDirty = false
        scratchPrecincts.removeAll(keepingCapacity: true)
        if palaceAssets != nil {
            for item in cities where precinctIndex[item.anchor] != nil {
                guard settlementLayout?.firstCity[item.province] == item.city else { continue }
                let projected = item.factor * Float(camera.scale)
                let threshold = shownPrecincts.contains(item.anchor)
                    ? SettlementBatchPolicy.hideThreshold : SettlementBatchPolicy.showThreshold
                let visible = projected >= threshold
                if visible { scratchPrecincts.insert(item.anchor) }
                precinctThresholds.record(factor: item.factor, shown: visible)
            }
        }
        guard scratchPrecincts != shownPrecincts else { return }
        placedCities.removeAll(keepingCapacity:true)
        swap(&shownPrecincts, &scratchPrecincts)
        rebuildInfraLandmarks()
    }

    /// The lens toolbar and Metal draw pass use one visibility query. Keep the last actually
    /// drawn list separate so taps cannot pick an instance that has not reached a frame.
    func settlements(camera lens: MapCamera, viewport vp: (width: Double, height: Double)) -> [SettlementLayout.Instance] {
        guard palaceAssets != nil, landDepthState != nil, seaDepthState != nil, noDepthState != nil,
              let labels = metalLabels, display.cityIcons, display.tabletop != false,
              lens.pitch > 0.02, lens.scale > 8 else { return [] }
        let modern = labels.isModernEra
        if let f = settlementFrame, f.camera == lens, f.width == vp.width, f.height == vp.height, f.modern == modern {
            return settlementModels
        }
        guard settlementLayout != nil else { prepareSettlementLayout(); return [] }
        if settlementCapitals == nil {
            var capitals: [Int: Bool] = [:]
            for n in map.meta.nations where map.meta.cities.indices.contains(n.capital) {
                // A conqueror's court does not change the original building tradition.
                let province = map.meta.cities[n.capital].province
                capitals[n.capital] = openingStyles.indices.contains(province)
            }
            settlementCapitals = capitals
        }
        guard let settlementLayout, let settlementCapitals else { return [] }
        settlementModels = settlementLayout.visible(camera: lens, viewport: vp, modern: modern,
                                                    capitals: settlementCapitals, previous: settlementModels)
        settlementFrame = (lens, vp.width, vp.height, modern)
        return settlementModels
    }

    private func nearestPalace(_ items: [SettlementLayout.Instance], camera lens: MapCamera) -> SIMD2<Float>? {
        var winner: SIMD2<Float>?
        var best = Double.infinity
        for item in items where item.shape == 3 {
            let d = lens.screenDelta(Double(item.anchor.x)-lens.centerX, Double(item.anchor.y)-lens.centerY)
            let r = d.x*d.x + d.y*d.y
            if r < best { best = r; winner = item.anchor }
        }
        return winner
    }

    func settlementTourSites() -> (town: Int?, shore: Int?, river: Int?, medium: Int?) {
        settlementLayout?.tourSites(excluding: Set(map.meta.nations.map(\.capital))) ?? (nil, nil, nil, nil)
    }

    func settlementTourPair() -> (Int, Int)? { settlementLayout?.tourPair() }

    func lensSettlements(camera lens: MapCamera, viewport vp: (width: Double, height: Double)) -> [SettlementLayout.Instance] {
        settlements(camera: lens, viewport: vp)
    }

    func drawSettlements(_ items: [SettlementLayout.Instance], encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        drawnSettlements = items
        metalLabels?.palaceCenter = nearestPalace(items,camera: camera)
        metalLabels?.setSettlementModels(items, precincts: shownPrecincts)
        guard let assets = palaceAssets else { return }
        guard !items.isEmpty else {
            pendingCityDetails.removeAll()
            assets.cancelDetails(for: self)
            return
        }
        let gates = (display.mapDetail ?? true) && camera.scale > 13 && approachVertexCount > 0
        updateCityBatches(items, gates: gates)
        encodeCityBatches(assets,encoder:encoder,uniforms:&uniforms)
    }

    private func updateCityBatches(_ items: [SettlementLayout.Instance], gates: Bool) {
        if placedCities != items || architectureEra != activeEra || showsMarketGates != gates {
            // A visible road is not necessarily connected to a market. When
            // there is one, entrances still require an exact route-site match.
            if SettlementBatchPolicy.canGrow(eraMatches: architectureEra == activeEra,
                                             previousGates: showsMarketGates, gates: gates,
                                             hadMarket: hasRoutedMarketCandidate),
               settlementGrowth.refresh(from: placedCities, to: items,
                                        batches: &settlementBatches, slots: activeCityBatches,
                                        districts: &precinctBatches, districtSlots: activePrecinctBatches,
                                        firstLane: PalaceAssets.firstLane) {
                placedCities = items
                showsMarketGates = gates
                return
            }
            settlementGrowth.invalidate()
            showsMarketGates = gates
            architectureEra = activeEra
            prepareCityBatches(items)
        }
    }

    private func prepareCityBatches(_ items: [SettlementLayout.Instance]) {
        placedCities = items
        hasRoutedMarketCandidate = false
        for i in activeCityBatches { settlementBatches[i].removeAll(keepingCapacity:true) }
        activeCityBatches.removeAll(keepingCapacity:true)
        for i in activePrecinctBatches { precinctBatches[i].removeAll(keepingCapacity: true) }
        activePrecinctBatches.removeAll(keepingCapacity: true)
        for item in items {
            let original = SettlementArt.centre(item.shape, alternate: item.alternateWard)
            let hasSite = precinctIndex[item.anchor] != nil && settlementLayout?.firstCity[item.province] == item.city
            let plan = architecture.plan(city: item.city, era: architectureEra, modern: item.shape == 2,
                                         capital: item.shape == 3, waterfront: item.frontageDirection != nil,
                                         alternate: item.alternateWard, small: !item.medium,
                                         grade: item.grade, mainStreet: item.mainStreet, shore: item.frontageKind)
            let centre = (hasSite && item.shape != 3) ? original : (plan.centre ?? original)
            let slot = centre * 2 + (item.detailed ? 1 : 0)
            let rotation = item.quarterTurn
            let mirror: Float = item.shape != 3 && (item.variation & 4) != 0 ? -1 : 1
            let rise: Float = item.shape == 3 ? 1 : 0.91 + Float((item.variation >> 3) % 7) * 0.025
            let placement = PalaceAssets.Placement(scene: SIMD4(item.center.x,item.center.y,0,item.factor),
                                                   basis: SIMD4(rotation.x,rotation.y,mirror,rise),
                                                   offset: SIMD4(item.grade.x,item.grade.y,1,1))
            if !shownPrecincts.isEmpty, shownPrecincts.contains(item.anchor),
               let uses = precinctIndex[item.anchor], settlementLayout?.firstCity[item.province] == item.city {
                queuePrecinct(slot, placement)
                let style = openingStyles.indices.contains(item.province) ? openingStyles[item.province] : item.shape
                let variant = (item.shape == 3 ? 2 : 0) + (item.detailed ? 1 : 0)
                SettlementPrecinct.visit(uses, style: style, modern: item.shape == 2) { piece in
                    queuePrecinct(PalaceAssets.firstLane + piece.rawValue * 4 + variant, placement)
                }
            } else {
                var centrePlacement = placement
                if item.shape == 0 && (precinctIndex[item.anchor] == nil || settlementLayout?.firstCity[item.province] != item.city) {
                    centrePlacement.offset.w = SettlementArt.townLayout(item.shape, variation: item.variation)
                }
                queueBuilding(slot,centrePlacement)
            }
            if item.medium {
                let ward = (plan.ward ?? SettlementArt.ward(item.shape, alternate: item.alternateWard)) * 2 + (item.detailed ? 1 : 0)
                queueBuilding(ward,placement)
                if plan.ward == SettlementArchitecture.Model.walledMarket.id {
                    // Record the candidate even when zoomed out. A real route
                    // may become eligible on the very next camera sample.
                    hasRoutedMarketCandidate = true
                }
                if showsMarketGates && plan.ward == SettlementArchitecture.Model.walledMarket.id {
                    visibleRoutes?.marketEntrances(at:item) { side,axis in
                        queueBuilding(PalaceAssets.firstGate+side,
                                      .init(scene:placement.scene,basis:SIMD4(axis.x,axis.y,mirror,rise),
                                            offset:placement.offset))
                    }
                }
            }
            if let bank = item.bank {
                let quay = SettlementArt.quay(item.shape, sea: bank.sea, lake: bank.lake, alternate: item.alternateQuay)
                let shore = quay * 2 + (item.detailed ? 1 : 0)
                let n = bank.outward
                let delta = bank.point - item.center
                var shoreScene = placement.scene
                shoreScene.w *= bank.quayScale
                queueBuilding(shore,.init(scene: shoreScene, basis: SIMD4(n.y,-n.x,mirror,1),
                                                      offset: SIMD4(delta.x,delta.y,1,0)))
                let laneBase = PalaceAssets.firstLane + (item.shape == 2 ? PalaceAssets.laneParts : 0)
                SettlementBatchGrowth.walk(item, bank: bank, size: shoreScene.w) { part, lane in
                    queueBuilding(laneBase + part, lane)
                }
            }
        }
        // Preserve the original stable draw order at shared depth edges.
        // v42.0.6：按正向/镜像分组，为全部 3D 精雕建筑启用精确绕序的硬件背面剔除，片元开销减半且零翻转！
        for slot in activeCityBatches where settlementBatches[slot].count > 1 {
            settlementBatches[slot].sort { $0.basis.z > $1.basis.z }
        }
        for slot in activePrecinctBatches where precinctBatches[slot].count > 1 {
            precinctBatches[slot].sort { $0.basis.z > $1.basis.z }
        }
        activeCityBatches.sort()
    }

    private func encodeCityBatches(_ assets: PalaceAssets, encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        var resolvedStudies: [StudyKind: StudyAssets.Buffers?] = [:]
        func resolveStudy(_ kind: StudyKind) -> StudyAssets.Buffers? {
            if let cached = resolvedStudies[kind] { return cached }
            let study = studies.detail(kind, device: device)
            resolvedStudies.updateValue(study, forKey: kind)
            return study
        }
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setDepthStencilState(assets.depth)
        encoder.setRenderPipelineState(assets.pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
        var studyBound = false
        func usePalace() {
            if studyBound {
                encoder.setCullMode(.none)
                encoder.setFrontFacing(.counterClockwise)
                encoder.setRenderPipelineState(assets.pipeline)
                studyBound = false
            }
        }
        enum Source { case city(Int), precinct(Int) }
        struct DeferredStudy {
            let kind: StudyKind
            let study: StudyAssets.Buffers
            let source: Source
            let range: Range<Int>
            let mirrored: Bool
        }
        var deferredStudies: [DeferredStudy] = []
        func placements(for source: Source) -> [PalaceAssets.Placement] {
            switch source {
            case .city(let slot): return settlementBatches[slot]
            case .precinct(let slot): return precinctBatches[slot]
            }
        }
        func bindPlacements(_ placements: [PalaceAssets.Placement], range: Range<Int>) {
            let stride = MemoryLayout<PalaceAssets.Placement>.stride
            placements.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base.advanced(by: range.lowerBound * stride), length: range.count * stride, index: 3)
            }
        }
        func withPlacementChunks(_ source: Source, draw: (Range<Int>, Bool) -> Void) {
            let batch = placements(for: source)
            guard !batch.isEmpty else { return }
            let split = batch.firstIndex { $0.basis.z < 0 } ?? batch.count
            func submit(_ range: Range<Int>) {
                bindPlacements(batch, range: range)
                draw(range, range.lowerBound >= split)
            }
            for group in [0..<split, split..<batch.count] where !group.isEmpty {
                if group.count <= CullWindingPolicy.maxInlineInstances {
                    submit(group)
                } else {
                    for range in CullWindingPolicy.chunkRanges(from: group.lowerBound, to: group.upperBound) {
                        submit(range)
                    }
                }
            }
        }
        func drawReplacedMesh(_ source: Source, mesh: MTLBuffer, total: Int, replacements: [StudyReplacement]?,
                              draw: ([Range<Int>], Int) -> Void) {
            var replacedRanges: [Range<Int>] = []
            var ready: [(StudyKind, StudyAssets.Buffers)] = []
            for part in replacements ?? [] {
                guard let study = resolveStudy(part.kind) else { continue }
                replacedRanges.append(part.span)
                ready.append((part.kind, study))
            }
            let retained = SettlementDrawOrderPolicy.retainedSpans(total: total, replaced: replacedRanges)
            withPlacementChunks(source) { range, mirrored in
                if !retained.isEmpty { encoder.setVertexBuffer(mesh, offset: 0, index: 0) }
                draw(retained, range.count)
                for (kind, study) in ready {
                    deferredStudies.append(DeferredStudy(kind: kind, study: study, source: source,
                                                         range: range, mirrored: mirrored))
                }
            }
        }
        var missing = Set<PalaceAssets.Job>()
        for slot in activeCityBatches {
            guard let entry = assets.mesh(for: slot, missing: &missing) else { continue }
            let total = entry.buffer.length / MemoryLayout<PalaceMesh.Vertex>.stride
            drawReplacedMesh(.city(slot), mesh: entry.buffer, total: total, replacements: entry.replacements) { retained, instances in
                for range in retained {
                    encoder.drawPrimitives(type:.triangle,vertexStart:range.lowerBound,
                                           vertexCount:range.count,instanceCount:instances)
                }
                if let trim = settlementTrim.detail(slot, device:device), assets.hasMesh(slot) {
                    encoder.setVertexBuffer(trim, offset:0, index:0)
                    encoder.drawPrimitives(type:.triangle,vertexStart:0,
                                           vertexCount:trim.length / MemoryLayout<PalaceMesh.Vertex>.stride,
                                           instanceCount:instances)
                }
            }
        }
        for slot in activePrecinctBatches where !precinctBatches[slot].isEmpty {
            if slot < PalaceAssets.firstLane {
                guard let cut = assets.precinctCut(for: slot, missing: &missing) else { continue }
                drawReplacedMesh(.precinct(slot), mesh: cut.mesh, total: cut.count, replacements: cut.studySpans) { retained, instances in
                    for slice in retained {
                        encoder.drawIndexedPrimitives(type:.triangle,indexCount:slice.count,indexType:.uint32,
                            indexBuffer:cut.indices,indexBufferOffset:slice.lowerBound*4,instanceCount:instances)
                    }
                }
            } else if let plot = assets.plot(slot - PalaceAssets.firstLane, missing: &missing) {
                withPlacementChunks(.precinct(slot)) { range, _ in
                    encoder.setVertexBuffer(plot, offset: 0, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0,
                                           vertexCount: plot.length / MemoryLayout<PalaceMesh.Vertex>.stride,
                                           instanceCount: range.count)
                }
            }
        }
        if !deferredStudies.isEmpty {
            let order = SettlementDrawOrderPolicy.orderedStudyIndices(deferredStudies,
                kindIndex: { $0.kind.rawValue }, mirrored: { $0.mirrored })
            encoder.setRenderPipelineState(assets.studyPipeline)
            studyBound = true
            encoder.setCullMode(.back)
            var lastMirrored: Bool?
            for index in order {
                let item = deferredStudies[index]
                if lastMirrored != item.mirrored {
                    let facing = CullWindingPolicy.facing(closedSolid: true, mirrored: item.mirrored)
                    encoder.setFrontFacing(facing == .clockwise ? .clockwise : .counterClockwise)
                    lastMirrored = item.mirrored
                }
                bindPlacements(placements(for: item.source), range: item.range)
                item.study.draw(encoder, instances: item.range.count)
                studies.record(item.kind)
            }
        }
        // Start bundled detail reads alongside the procedural mesh. They
        // only replace triangles (and count as drawn) on a later exact frame.
        if !missing.isEmpty {
            for job in missing.sorted(by: PalaceAssets.Job.ordered) {
                guard let slot = job.citySlot else { continue }
                if case .city = job, missing.contains(.precinct(slot)) { continue }
                for kind in StudyKind.buildings(slot: slot) { _ = resolveStudy(kind) }
            }
        }
        pendingCityDetails = missing
        assets.requestDetails(missing, for: self)
        usePalace()
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }
    }
}
