import SwiftUI
import Foundation
import LieguojiCore

// MARK: - v38.2.6 从 GameModel.swift 拆出的地图专题图层、战略商路与国家/军事/核武指令扩展

@MainActor
extension GameModel {
    func refreshMaritimeOverlay(owners: [Int]? = nil, wars: [GameState.War]? = nil, force: Bool = false) {
        guard let world = controller.world ?? map else { return }
        // v38.6.9 常规政局/地形等视图保持纯净青绿古海面，仅切入「海疆」图层时绘制海上领海界线与红虚线
        let emphasized = (mapView == .maritime)
        if !emphasized {
            if !controller.maritimeOverlayKey.isEmpty {
                controller.maritimeFillVertices = []
                controller.maritimeBorderVertices = []
                controller.maritimeOverlayKey = ""
                lastMaritimeKey = ""
            }
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        let activeOwners = owners ?? state?.owners ?? world.meta.provinces.map(\.nation)
        let activeWars = wars ?? state?.wars ?? []
        var h: UInt64 = 14695981039346656037
        @inline(__always) func mix(_ v: UInt64) { h = (h ^ v) &* 1099511628211 }
        mix(UInt64(world.cellCount))
        mix(UInt64(emphasized ? 1 : 0))
        for o in activeOwners { mix(UInt64(bitPattern: Int64(o))) }
        var warSet = Set<UInt64>()
        warSet.reserveCapacity(activeWars.count)
        for w in activeWars {
            let k = MaritimeTerritory.warPairKey(w.attacker, w.defender)
            warSet.insert(k)
            mix(k)
        }
        let key = "\(worldEpoch)-\(emphasized ? "m" : "p")-\(h)"
        if key == lastMaritimeKey && !force { return }
        if !force && !emphasized && (now - lastMaritimeRefreshAt) < 0.85 { return }
        lastMaritimeKey = key
        lastMaritimeRefreshAt = now

        let colors: [RGB] = world.meta.nations.map { RGB(css: $0.color) ?? RGB(0.45, 0.58, 0.68) }
        let epoch = worldEpoch
        maritimeOverlayTask?.cancel()
        maritimeOverlayTask = Task.detached(priority: .utility) { [weak self] in
            let built = MaritimeTerritory.buildMesh(
                map: world,
                owners: activeOwners,
                nationColors: colors,
                warPairs: warSet,
                emphasized: emphasized
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.worldEpoch == epoch else { return }
                self.controller.maritimeFillVertices = built.fillVertices
                self.controller.maritimeBorderVertices = built.borderVertices
                self.controller.maritimeOverlayKey = key
            }
        }
    }

    /// v38.1.6 / v38.1.9：异步拉取实体海陆商路与合围断供连线，在后台 `RenderPrepPipeline` 编织 8-float SDF 网格，0ms 阻塞主线程。
    func refreshStrategicFlows(force: Bool = false) {
        guard let world = controller.world ?? map else { return }
        let autoFlowView = (mapView == .maritime || mapView == .economy || mapView == .goods)
        if mapView == .terrain || (!autoFlowView && !mapOverlay.showStrategicFlows) {
            if !controller.strategicFlowKey.isEmpty {
                controller.strategicFlowVertices = []
                controller.strategicFlowKey = ""
                lastStrategicFlowKey = ""
            }
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        let emphasized = (mapView == .maritime || mapView == .economy || mapView == .goods)
        if !force && (now - lastStrategicFlowRefreshAt) < (emphasized ? 1.0 : 2.2) { return }
        lastStrategicFlowRefreshAt = now
        let epoch = worldEpoch
        let mapW = world.width
        strategicFlowTask?.cancel()
        strategicFlowTask = Task { [weak self] in
            guard let self, let data = await self.native.strategicFlows() else { return }
            guard !Task.isCancelled else { return }
            guard let exported = try? await Task.detached(priority: .utility, operation: {
                try JSONDecoder().decode(AuthoritativeWorldKernel.StrategicFlowExport.self, from: data)
            }).value else { return }
            guard !Task.isCancelled, self.worldEpoch == epoch else { return }
            let key = "\(epoch)-\(exported.day)-\(exported.routes.count)-\(exported.supplyCuts.count)-\(self.mapView.rawValue)"
            if key == self.lastStrategicFlowKey && !force { return }
            self.lastStrategicFlowKey = key
            if self.mapOverlay.activeTradeRouteCount != exported.routes.count {
                self.mapOverlay.activeTradeRouteCount = exported.routes.count
            }
            let input = RenderPrepPipeline.StrategicFlowInput(
                key: key,
                mapWidth: mapW,
                routes: exported.routes.map {
                    .init(ax: $0.ax, ay: $0.ay, bx: $0.bx, by: $0.by, isSea: $0.isSea, disrupted: $0.disrupted)
                },
                supplyCuts: exported.supplyCuts.map { (ax: $0.ax, ay: $0.ay, bx: $0.bx, by: $0.by) }
            )
            self.renderPrep.scheduleFlowPrep(input) { [weak self] packet in
                guard let self, self.worldEpoch == epoch else { return }
                self.controller.strategicFlowVertices = packet.vertices
                self.controller.strategicFlowKey = packet.key
            }
        }
    }

    /// 专题视图图例聚光切换：点同一项恢复全图，点不同项单独高亮该颜色对应疆域、其余退为淡纸灰。
    func toggleLegendSpotlight(_ color: String) {
        if legendSpotlightColor?.uppercased() == color.uppercased() {
            legendSpotlightColor = nil
        } else {
            legendSpotlightColor = color
        }
        applySpotlightFills()
    }

    private func applySpotlightFills() {
        guard !cachedViewRawFills.isEmpty else { return }
        let target = legendSpotlightColor?.uppercased()
        let fills: [RGB] = cachedViewRawFills.map { hex in
            let base = RGB(css: hex) ?? RGB(1, 1, 1)
            guard let target else { return base }
            if hex.uppercased() == target { return base }
            // 非聚光阵营退为柔和宣纸灰，让聚光阵营的飞地与疆界一目了然
            let lum = base.r * 0.3 + base.g * 0.59 + base.b * 0.11
            return RGB(lum * 0.25 + 0.66, lum * 0.25 + 0.63, lum * 0.25 + 0.57)
        }
        if controller.viewFills != fills { controller.viewFills = fills }
    }

    func refreshView() async {
        guard !replayActive, replayReturnPoint == nil else { return }
        let requestedWorld = worldID, requestedEpoch = worldEpoch
        controller.mode = mapView == .terrain ? .terrain : .political
        let mode = mapView
        if mapOverlay.activeModeRaw != mode.rawValue { mapOverlay.activeModeRaw = mode.rawValue }
        refreshMaritimeOverlay(force: true)
        refreshStrategicFlows(force: true)
        guard mode != .state && mode != .terrain else {
            controller.viewKey = ""
            cachedViewRawFills = []
            if controller.viewFills != nil { controller.viewFills = nil }
            if controller.viewLabels != nil { controller.viewLabels = nil }
            if !viewLegend.isEmpty { viewLegend = [] }
            return
        }
        if viewBusy { viewDirty = true; return }
        viewBusy = true
        defer { viewBusy = false; if viewDirty { viewDirty = false; Task { [weak self] in await self?.refreshView() } } }
        guard let data = await native.view(mode.rawValue),
              let v = try? await Task.detached(operation: { try JSONDecoder().decode(MapViewData.self, from: data) }).value else { return }
        // The player switched views while this one was computed: drop it (the switch refreshes again).
        guard requestedWorld == worldID, requestedEpoch == worldEpoch,
              !replayActive, replayReturnPoint == nil, mapView == mode else { return }
        cachedViewRawFills = v.fills
        if controller.viewLabels != v.labels { controller.viewLabels = v.labels }
        controller.viewKey = mode.rawValue
        applySpotlightFills()
        if viewLegend != v.legend { viewLegend = v.legend }
    }
    /// 天下规则：百分比。
    func worldRules() async -> [String: Int] {
        guard let v = await panelQuery([String: Double].self, { await native.worldRules() }) else { return [:] }
        return v.compactMapValues { Int(exactly: $0.rounded()) }
    }
    func setWorldRule(_ key: String, _ value: Double?) async -> String? {
        guard phase == .playing, state != nil, !replayActive else { return "当前没有可修改的世界。" }
        let epoch = worldEpoch
        let result = await native.setWorldRule(key, value: value, revision: nativeRevision)
        guard epoch == worldEpoch else { return "世界已经切换。" }
        return result.ok ? nil : result.reason
    }
    func applyNewWorldWarRules(_ epoch: Int) async throws {
        let values = NewWorldWarRules.values
        for key in Regimes.ruleKeys {
            guard let value = values[key] else { continue }
            try checkWorld(epoch)
            let result = await native.setWorldRule(key, value: Double(value), revision: nativeRevision)
            try checkWorld(epoch)
            guard result.ok else { throw EngineError.message(result.reason) }
        }
    }
    func editFleet(_ id: String, ships: Int?, name: String?) async -> String? {
        let epoch = worldEpoch
        let result = await native.editFleet(id, ships: ships, name: name)
        guard worldEpoch == epoch else { return "已切换对局。" }
        return await finish(result)
    }
    func worldSettings() async -> WorldSettings? {
        await panelQuery(WorldSettings.self) { await native.worldSettings() }
    }
    func setWorld(_ key: String, _ value: Int) async -> String? { await finish(native.setWorld(key, value)) }
    func triggerCivilWar(_ n: Int) async -> String? { await finish(native.triggerCivilWar(n)) }
    func regime(_ n: Int) async -> (history: [String], trait: String) { await native.regime(n) }
    func editPerson(_ id: Int, skills: [Double], traits: [String]) async -> String? { await finish(native.editPerson(id, skills: skills, traits: traits)) }
    func editNation(_ n: Int, gold: Double?, destiny: Double?, polity: String?, culture: String? = nil, religion: String? = nil) async -> String? { await finish(native.editNation(n, gold: gold, destiny: destiny, polity: polity, culture: culture, religion: religion)) }
    func officeCandidates(_ n: Int, office: String) async -> [NationInfo.Person] {
        guard let d = await native.officeCandidates(n, office: office) else { return [] }
        return (await Self.decode([NationInfo.Person].self, from: d)) ?? []
    }
    func setBonus(_ n: Int, key: String, value: Double?) async -> String? { await finish(native.setBonus(n, key: key, value: value)) }
    func scaleTotal(_ n: Int, key: String, value: Double) async -> String? { await finish(native.scaleTotal(n, key: key, value: value)) }
    func editParty(_ n: Int, party: Int, name: String?, seats: Int?) async -> String? { await finish(native.editParty(n, party: party, name: name, seats: seats)) }
    func editIdentity(_ n: Int, name: String?, color: String?) async -> String? { await finish(native.editIdentity(n, name: name, color: color)) }
    func setCapital(_ n: Int, province: Int) async -> String? { await finish(native.setCapital(n, province: province)) }
    func editProvince(_ index: Int, population: Double?, fortress: Bool?) async -> String? { await finish(native.editProvince(index, population: population, fortress: fortress)) }
    func setTemper(_ n: Int, _ value: Double?) async -> String? { await finish(native.setTemper(n, value)) }
    func renamePerson(_ id: Int, first: String?, last: String?, age: Int?) async -> String? { await finish(native.renamePerson(id, first: first, last: last, age: age)) }
    func setStyle(_ n: Int, style: String) async -> String? { await finish(native.setStyle(n, style: style)) }
    func treaty(_ a: Int, _ b: Int, years: Int, kind: String) async -> String? { await finish(native.treaty(a, b, years: years, kind: kind)) }
    func gift(_ from: Int, to: Int, gold: Double) async -> String? { await finish(native.gift(from, to: to, gold: gold)) }
    struct PostInfo: Decodable, Identifiable { let id: String; let title: String; let effect: String; let skill: Int; let holder: NationInfo.Person?; let value: Double? }
    func posts(_ n: Int) async -> [PostInfo] {
        guard let d = await native.posts(n) else { return [] }
        return (await Self.decode([PostInfo].self, from: d)) ?? []
    }
    func postCandidates(_ n: Int, post: String) async -> [NationInfo.Person] {
        guard let d = await native.postCandidates(n, post: post) else { return [] }
        return (await Self.decode([NationInfo.Person].self, from: d)) ?? []
    }
    func appointPost(_ n: Int, post: String, person: Int) async -> String? { await finish(native.appointPost(n, post: post, person: person)) }
    func editCourt(_ n: Int, key: String, value: Double) async -> String? { await finish(native.editCourt(n, key: key, value: value)) }
    func appointOffice(_ n: Int, office: String, person: Int) async -> String? { await finish(native.appointOffice(n, office: office, person: person)) }
    func setCourtManual(_ n: Int, manual: Bool) async -> String? { await finish(native.setCourtManual(n, manual: manual)) }
    func edit(_ name: String, _ args: [String: Any]) async -> String? {
        let epoch = worldEpoch
        let result = await native.edit(name, args)
        guard epoch == worldEpoch else { return "已切换对局。" }
        return await finish(result)
    }
    struct DistrictRow: Decodable, Identifiable { let id: Int; let name: String; let provinces: Int }
    struct FamilyRow: Decodable, Identifiable { let id: String; let name: String; let provinces: Int; let influence: Double }
    struct AllianceRow: Decodable, Identifiable { let id: Int; let name: String; let color: String; let unbreakable: Bool; let members: [Int] }
    struct ExtraUnit: Decodable, Hashable { let base: String; let name: String; let power: Double; let speed: Double; let weight: Double }
    struct MapImage: Decodable, Identifiable, Equatable { let id: Int; let name: String; let data: String; let x: Double; let y: Double; let width: Double; let angle: Double; let alpha: Double; let front: Bool; let visible: Bool }
    struct MapExtras: Decodable { var rivers: [[Double]]? = nil; var images: [MapImage]? = nil; var abandon: Bool? = nil; var noAssist: Bool? = nil }
    struct PlaceNames: Decodable { let cities: [String]; let provinces: [String] }
    func list<T: Decodable>(_ type: T.Type, _ name: String, _ args: [String: Any] = [:]) async -> T? {
        let id = worldID, epoch = worldEpoch
        guard !Task.isCancelled, let d = await native.query(name, args),
              !Task.isCancelled, id == worldID, epoch == worldEpoch else { return nil }
        let result = await Self.decode(type, from: d)
        return !Task.isCancelled && id == worldID && epoch == worldEpoch ? result : nil
    }
    func districtList() async -> [DistrictRow] { await list([DistrictRow].self, "districtList") ?? [] }
    func familyList() async -> [FamilyRow] { await list([FamilyRow].self, "familyList") ?? [] }
    func allianceList() async -> [AllianceRow] { await panelQuery([AllianceRow].self) { await native.query("allianceList", [:]) } ?? [] }
    func mapExtras() async -> MapExtras { await list(MapExtras.self, "mapExtras") ?? MapExtras() }
    func extraUnits(_ n: Int) async -> [ExtraUnit] { await list([ExtraUnit].self, "extraUnits", ["n": n]) ?? [] }
    func addRiver(_ points: [Double]) async -> String? { let e = await finish(native.edit("addMapRiver", ["points": points])); await refreshEditorPart(.artwork); return e }
    func setMapImage(id: Int, name: String, data: String?, x: Double, y: Double, width: Double, angle: Double, alpha: Double, front: Bool, visible: Bool) async -> String? {
        let safeI: (Double) -> Int = { v in v.isFinite ? Int(max(-1_000_000, min(1_000_000, v.rounded()))) : 0 }
        let body: [String: Any] = ["id": id, "name": name, "data": data.map { $0 as Any } ?? NSNull(), "x": safeI(x), "y": safeI(y), "width": max(1, safeI(width)), "angle": safeI(angle * 1000), "alpha": safeI(alpha * 1000), "front": front ? 1 : 0, "visible": visible ? 1 : 0]
        let e = await finish(native.edit("setMapImage", body)); await refreshEditorPart(.artwork); return e
    }
    /// 档案包 to a file for sharing.
    func exportPackage(_ n: Int, name: String) async -> URL? {
        guard let d = await native.query("exportPackage", ["n": n]) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".json")
        return (try? d.write(to: url)) == nil ? nil : url
    }
    func importPackage(_ n: Int, from url: URL) async -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return "读取文件失败" }
        let e = await finish(native.edit("importPackage", ["n": n, "text": text])); await refreshCustom(); return e
    }
    /// Renamed places reach the map.
    func refreshPlaceNames() async {
        let epoch = worldEpoch, id = worldID
        guard let names = await list(PlaceNames.self, "placeNames"),
              epoch == worldEpoch, id == worldID, var world = controller.world ?? map else { return }
        guard names.cities.count == world.meta.cities.count, names.provinces.count == world.meta.provinces.count else { return }
        var changed = false
        for i in world.meta.cities.indices where world.meta.cities[i].name != names.cities[i] { world.meta.cities[i].name = names.cities[i]; changed = true }
        for i in world.meta.provinces.indices where world.meta.provinces[i].name != names.provinces[i] { world.meta.provinces[i].name = names.provinces[i]; changed = true }
        if changed { map?.meta.cities = world.meta.cities; map?.meta.provinces = world.meta.provinces; controller.world = world }
    }
    struct UnitRow: Decodable, Identifiable { let key: String; let base: String; let name: String; let note: String; let power: Double; let speed: Double; let weight: Double; var id: String { key } }
    struct MapLabel: Decodable, Identifiable, Equatable { let id: Int; let text: String; let x: Double; let y: Double; let size: Double; let color: String; let angle: Double }
    struct CultureEdit: Decodable { var base: String? = nil; var name: String? = nil; var text: String? = nil; var male: [String]? = nil; var female: [String]? = nil }
    struct FaithEdit: Decodable { var name: String? = nil; var text: String? = nil }
    struct Catalog: Decodable { var cultures: [String: CultureEdit] = [:]; var faiths: [String: FaithEdit] = [:] }
    func resetEditorContent() {
        editorReads.reset()
        editorLoaded.removeAll()
        editorPending.removeAll()
        if !customLabels.isEmpty { customLabels = [] }
        if !customImages.isEmpty { customImages = [] }
        if !controller.customLabels.isEmpty { controller.customLabels = [] }
        if !controller.customImages.isEmpty { controller.customImages = [] }
        if !controller.customRivers.isEmpty { controller.customRivers = [] }
        catalog = Catalog()
        Names.culture = baseCulture
        Names.religion = baseReligion
        Names.cultureIds = baseCultureIds
    }

    /// Full import and world changes also carry place names. Ordinary edits only
    /// invalidate the part they changed, including when an older read is pending.
    func refreshCustom() async {
        let id = worldID, epoch = worldEpoch
        for part in [EditorReadPolicy.Part.labels, .artwork, .catalog] {
            guard !Task.isCancelled, id == worldID, epoch == worldEpoch else { return }
            await refreshEditorPart(part)
        }
        guard !Task.isCancelled, id == worldID, epoch == worldEpoch else { return }
        await refreshPlaceNames()
    }

    func refreshEditorPart(_ part: EditorReadPolicy.Part, ifNeeded: Bool = false) async {
        guard !Task.isCancelled, !ifNeeded || (!editorLoaded.contains(part) && editorPending[part] == nil) else { return }
        let ticket = editorReads.begin(part, world: worldID, epoch: worldEpoch)
        editorPending[part] = ticket
        defer { if editorPending[part] == ticket { editorPending[part] = nil } }
        editorLoaded.remove(part)
        func current() -> Bool {
            !Task.isCancelled && editorReads.accepts(ticket, world: worldID, epoch: worldEpoch)
        }
        switch part {
        case .labels:
            guard let d = await native.mapLabels(), current(),
                  let rows = await Self.decode([MapLabel].self, from: d), current() else { return }
            if customLabels != rows { customLabels = rows }
            if controller.customLabels != rows { controller.customLabels = rows }
        case .artwork:
            guard let extras = await list(MapExtras.self, "mapExtras"), current() else { return }
            let images = extras.images ?? []
            let rivers = (extras.rivers ?? []).map { $0.map { Float($0) } }
            if customImages != images { customImages = images }
            if controller.customImages != images { controller.customImages = images }
            if controller.customRivers != rivers { controller.customRivers = rivers }
        case .catalog:
            guard let d = await native.catalogEdits(), current(),
                  let c = await Self.decode(Catalog.self, from: d), current() else { return }
            catalog = c
            Names.culture = baseCulture; Names.religion = baseReligion; Names.cultureIds = baseCultureIds + c.cultures.filter { $0.value.base != nil }.keys.sorted()
            for (k, e) in c.cultures { if let n = e.name { Names.culture[k] = n } }
            for (k, e) in c.faiths { if let n = e.name { Names.religion[k] = n } }
        }
        editorLoaded.insert(part)
    }
    func setStateTrait(_ n: Int, trait: String?, on: Bool) async -> String? { await finish(native.setStateTrait(n, trait: trait, on: on)) }
    func setOfficeTitle(_ n: Int, office: String, title: String?) async -> String? { await finish(native.setOfficeTitle(n, office: office, title: title)) }
    func unitProfile(_ n: Int) async -> [UnitRow] {
        guard let d = await native.unitProfile(n) else { return [] }
        return await Self.decode([UnitRow].self, from: d) ?? []
    }
    func setUnitProfile(_ n: Int, unit: String, name: String?, power: Double?, speed: Double?, weight: Double?) async -> String? { await finish(native.setUnitProfile(n, unit: unit, name: name, power: power.map { Int($0) }, speed: speed.map { Int($0) }, weight: weight.map { Int($0) })) }
    func leaveAlliance(_ n: Int) async -> String? { await finish(native.leaveAlliance(n)) }
    func setCultureEdit(_ k: String, name: String?, text: String?, male: [String], female: [String]) async -> String? { let e = await finish(native.setCultureEdit(k, name: name, text: text, male: male, female: female)); await refreshEditorPart(.catalog); return e }
    func setFaithEdit(_ k: String, name: String?, text: String?) async -> String? { let e = await finish(native.setFaithEdit(k, name: name, text: text)); await refreshEditorPart(.catalog); return e }
    func setMapLabel(id: Int, text: String, x: Double, y: Double, size: Double, color: String, angle: Double) async -> String? {
        let world = worldID, epoch = worldEpoch
        guard let px = Int(exactly: x.rounded(.towardZero)), let py = Int(exactly: y.rounded(.towardZero)),
              let font = Int(exactly: size.rounded(.towardZero)),
              let direction = Int(exactly: (angle * 1000).rounded(.towardZero)) else { return "标注位置或格式无效。" }
        let result = await native.setMapLabel(id: id, text: text, x: px, y: py, size: font, color: color, angle: direction)
        guard worldID == world, worldEpoch == epoch else { return "已切换对局。" }
        if let error = await finish(result) { return error }
        guard worldID == world, worldEpoch == epoch else { return "已切换对局。" }
        await refreshEditorPart(.labels)
        return nil
    }
    func removeMapLabel(_ id: Int) async -> String? { let e = await finish(native.removeMapLabel(id: id)); await refreshEditorPart(.labels); return e }
    /// 导出大事记: the whole chronicle as a text file.
    func exportChronicle() async -> URL? {
        let all = await chronicle("all"), land = await chronicle("territory")
        let rows = (all + land).sorted { $0.day < $1.day }
        guard !rows.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("列国纪大事记.txt")
        let text = rows.map { "第\($0.day)日　\($0.text)" + ($0.reason.isEmpty ? "" : "（\($0.reason)）") }.joined(separator: "\n")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)) == nil ? nil : url
    }
    func grantRegion(_ province: Int, size: Int, to nation: Int) async -> String? { await finish(native.grantRegion(province, size: size, to: nation)) }
    func greatRebellion(_ province: Int, size: Int, kind: String?) async -> String? { await finish(native.greatRebellion(province, size: size, kind: kind)) }
    func restoreNation(_ province: Int, nation: Int, size: Int) async -> String? { await finish(native.restoreNation(province, nation: nation, size: size)) }
    func provinceDisaster(_ province: Int, kind: String?) async -> String? { await finish(native.provinceDisaster(province, kind: kind)) }
    func clearArmies(_ province: Int) async -> String? { await finish(native.clearArmies(province)) }
    func setProvinceFaith(_ province: Int, religion: String) async -> String? { await finish(native.setProvinceFaith(province, religion: religion)) }
    func setProvinceGrain(_ province: Int, grain: Double) async -> String? {
        guard grain.isFinite else { return "存粮数值无效。" }
        let clamped = Int(max(0, min(50_000_000, grain.rounded())))
        return await finish(native.setProvinceGrain(province, grain: clamped))
    }
    func setReform(_ n: Int, reform: String, on: Bool) async -> String? { await finish(native.setReform(n, reform: reform, on: on)) }
    func addArmy(_ n: Int, province: Int, count: Int = 1, at point: SIMD2<Double>? = nil) async -> String? {
        let world = worldID, epoch = worldEpoch
        let result = await native.addArmy(n, province: province, count: count, at: point)
        guard worldID == world, worldEpoch == epoch else { return "已切换对局。" }
        return await finish(result)
    }
    func editArmy(_ id: String, troops: Int?, unit: String?, morale: Double?) async -> String? { await finish(native.editArmy(id, troops: troops, unit: unit, morale: morale)) }
    /// One army order: whether it took, and the engine's message either way.
    func armyAction(_ action: String, armyId: String, text: String = "", flag: Bool = false) async -> (ok: Bool, message: String) {
        let epoch = worldEpoch
        let out = await native.armyAction(action, armyId: armyId, text: text, flag: flag)
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
            apply(next)
            if pageOpen { forcePublishForAction() }
        }
        return (out.ok, out.reason)
    }
    /// 即时战略模式: the box-selected armies of one state to a province; nil reason on success (v16.10.0 带 0ms 乐观多军路线回显).
    func rts(armies: [Int], to province: Int, defend: Bool) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let prevRoute = controller.route
        if let first = rows.first, let prov = map?.meta.provinces, prov.indices.contains(province) {
            let dst = prov[province]
            if first.x.isFinite && first.y.isFinite && dst.x.isFinite && dst.y.isFinite {
                controller.route = [SIMD2(first.x, first.y), SIMD2(dst.x, dst.y)]
            }
        }
        let epoch = worldEpoch
        let out = await native.rts(rows.map(\.id), nation: nation, province: province, defend: defend)
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
            apply(next)
        }
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if !out.ok {
            controller.route = prevRoute
        } else {
            let pName = (map?.meta.provinces.indices.contains(province) == true) ? map!.meta.provinces[province].name : "目标州"
            recordUndoableMilitaryOrder(summary: "\(rows.count)军 → \(pName)", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：多段途经行军（`append == true` 时在当前路线尾追加下一段途经州并串联地图预览折线）。
    func rtsWaypoint(armies: [Int], to province: Int, defend: Bool, append: Bool) async -> (ok: Bool, reason: String) {
        if !append {
            return await rts(armies: armies, to: province, defend: defend)
        }
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let prevRoute = controller.route
        if let first = rows.first, let prov = map?.meta.provinces, prov.indices.contains(province) {
            let dst = prov[province]
            if first.x.isFinite && first.y.isFinite && dst.x.isFinite && dst.y.isFinite {
                if prevRoute.isEmpty {
                    controller.route = [SIMD2(first.x, first.y), SIMD2(dst.x, dst.y)]
                } else {
                    var chain = prevRoute
                    let nextPt = SIMD2(dst.x, dst.y)
                    if chain.last != nextPt { chain.append(nextPt) }
                    controller.route = chain
                }
            }
        }
        let epoch = worldEpoch
        let out = await native.rtsWaypoint(rows.map(\.id), nation: nation, province: province, defend: defend, append: true)
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
            apply(next)
        }
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if !out.ok {
            controller.route = prevRoute
        } else {
            let pName = (map?.meta.provinces.indices.contains(province) == true) ? map!.meta.provinces[province].name : "目标州"
            recordUndoableMilitaryOrder(summary: "\(rows.count)军途经 \(pName)", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：一键钢铁雄心级前线展开（将选中军团均匀分派至敌境接壤前线或己方边防要隘）。
    func rtsFrontline(armies: [Int], defend: Bool) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let epoch = worldEpoch
        let out = await native.rtsFrontline(rows.map(\.id), nation: nation, defend: defend)
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
            apply(next)
        }
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if out.ok {
            recordUndoableMilitaryOrder(summary: "\(rows.count)军\(defend ? "防线" : "前线")展开", armyIds: rows.map(\.id), nation: nation)
        }
        return (out.ok, out.reason)
    }
    /// v34.0.0 阶段 E2：读取快捷编组槽（1/2/3）当前仍存活的军团列表（跨世界自动隔离清空）。
    func rtsControlGroupLiveIndices(_ slot: Int) -> [Int] {
        guard rtsControlGroupsEpoch == worldEpoch,
              let state,
              let ids = rtsControlGroups[slot], !ids.isEmpty else { return [] }
        let wanted = Set(ids)
        var out = [Int]()
        for (i, a) in state.armies.enumerated() where wanted.contains(a.id) && a.troops > 0 && a.status != "destroyed" {
            out.append(i)
        }
        return out
    }
    var hasAnyControlGroup: Bool {
        guard rtsControlGroupsEpoch == worldEpoch else { return false }
        return !rtsControlGroupLiveIndices(1).isEmpty
            || !rtsControlGroupLiveIndices(2).isEmpty
            || !rtsControlGroupLiveIndices(3).isEmpty
    }
    /// Selection indices are drawing hints. Resolve the roster again just before binding or expanding it.
    private func selectedForControlGroup(in state: GameState) -> [GameState.Army] {
        if !controller.groupArmyIds.isEmpty {
            let ids = Set(controller.groupArmyIds.filter { !$0.isEmpty })
            return state.armies.filter { ids.contains($0.id) && $0.troops > 0 && $0.status != "destroyed" }
        }
        guard controller.groupArmies.isEmpty, let id = controller.selectedArmyId, !id.isEmpty,
              let current = resolveArmy(id: id, fallback: controller.selectedArmy) else { return [] }
        return [current.army]
    }
    @discardableResult
    func bindControlGroup(_ slot: Int) -> Int {
        guard (1...3).contains(slot), let state else { return 0 }
        let ids = selectedForControlGroup(in: state).map(\.id)
        if rtsControlGroupsEpoch != worldEpoch {
            rtsControlGroups = [:]
            rtsControlGroupsEpoch = worldEpoch
        }
        if ids.isEmpty {
            rtsControlGroups.removeValue(forKey: slot)
            return 0
        }
        rtsControlGroups[slot] = ids
        return ids.count
    }
    func clearControlGroup(_ slot: Int) {
        if rtsControlGroupsEpoch != worldEpoch {
            rtsControlGroups = [:]
            rtsControlGroupsEpoch = worldEpoch
            return
        }
        rtsControlGroups.removeValue(forKey: slot)
    }
    func recallControlGroup(_ slot: Int) -> Int {
        let idxs = rtsControlGroupLiveIndices(slot)
        guard !idxs.isEmpty, let state else {
            clearControlGroup(slot)
            return 0
        }
        var ids = [String]()
        var sx = 0.0, sy = 0.0
        for idx in idxs {
            let a = state.armies[idx]
            ids.append(a.id)
            sx += Double(a.x); sy += Double(a.y)
        }
        controller.boxSelecting = false
        controller.groupArmyIds = ids
        controller.groupArmies = idxs
        refreshArmies()
        let cx = sx / Double(idxs.count), cy = sy / Double(idxs.count)
        if cx.isFinite && cy.isFinite {
            controller.fly(x: cx, y: cy)
        }
        return idxs.count
    }
    /// v16.10.0 即时战略批量驻停：一次性令框选/战区全部军团原地止步。
    func rtsHalt(armies: [Int]) async -> (ok: Bool, reason: String) {
        let rows = armies.compactMap { army($0) }
        guard let nation = rows.first?.nation else { return (false, "没有选中军队。") }
        let epoch = worldEpoch
        let out = await native.rtsHalt(rows.map(\.id), nation: nation)
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
            apply(next)
        }
        guard epoch == worldEpoch else { return (false, "世界已切换，忽略旧军令回执。") }
        return (out.ok, out.reason)
    }
    /// v16.10.0 即时战略一键全选本国现役主力军团（无需反复拉框，一键总指挥整个战区！）。
    func selectAllNationArmiesForRTS() -> Int {
        guard let state else { return 0 }
        guard let nation = selectedForControlGroup(in: state).first?.nation else { return 0 }
        var idxs = [Int]()
        var ids = [String]()
        for (i, a) in state.armies.enumerated() where a.nation == nation && a.troops > 0 && a.status != "destroyed" {
            idxs.append(i)
            ids.append(a.id)
        }
        controller.groupArmyIds = ids
        controller.groupArmies = idxs
        refreshArmies()
        return idxs.count
    }
    /// 全军交 AI: these armies (every player-commanded army and fleet when empty) back to the war council.
    func releaseToAI(armies: [Int]) async -> (ok: Bool, reason: String) {
        let epoch = worldEpoch
        let out = await native.releaseToAI(armies.compactMap { army($0)?.id })
        guard epoch == worldEpoch else { return (false, "已切换对局。") }
        if let data = out.state, let next = await Self.decode(GameState.self, from: data) {
            guard epoch == worldEpoch else { return (false, "已切换对局。") }
            apply(next)
        }
        return (out.ok, out.reason)
    }
    func nationHistory(_ n: Int) async -> [GameState.Event] {
        guard let data = await native.nationHistory(n) else { return [] }
        return (await Self.decode([GameState.Event].self, from: data)) ?? []
    }
    func grant(province: Int, to nation: Int) async -> String? { await edit("territory", ["provinces": [province], "nation": nation]) }
    func retreat(army index: Int, to province: Int) async -> String? {
        guard let a = army(index) else { return "这支军队不存在或已失去战斗力。" }
        let epoch = worldEpoch
        let result = await native.retreat(armyId: a.id, province: province)
        guard epoch == worldEpoch else { return "已切换对局。" }
        return await finish(result)
    }
    /// Preserve a failed or cancelled read separately from a genuine empty category.
    func statistics(_ category: String) async -> [StatisticsRow]? {
        await panelQuery([StatisticsRow].self) { await native.statistics(category) }
    }

    func cachedFinanceInfo(_ index: Int, maxAgeDays: Int = 15) -> FinanceOverview? {
        let key = "\(controller.worldRevision)-\(index)"
        guard let hit = financeInfoCache[key] else { return nil }
        let curDay = state?.day ?? hit.day
        return abs(curDay - hit.day) <= maxAgeDays ? hit.overview : nil
    }

    func financeInfo(_ index: Int) async -> FinanceOverview? {
        let rev = controller.worldRevision
        let requestedWorld = worldID
        let requestedDay = state?.day
        let fetched = await query(FinanceOverview.self) { await native.financeInfo(index) }
        guard !Task.isCancelled, controller.worldRevision == rev, requestedWorld == worldID else { return nil }
        if let fetched, state?.day == requestedDay {
            if financeInfoCache.count > 24 { financeInfoCache.removeAll(keepingCapacity: true) }
            financeInfoCache["\(rev)-\(index)"] = (day: state?.day ?? 0, overview: fetched)
        }
        return fetched
    }
    func changeDebt(_ n: Int, borrow: Bool) async -> String? { await finish(native.changeDebt(n, borrow: borrow)) }
    func changeCorruption(_ n: Int, lower: Bool) async -> String? { await finish(native.changeCorruption(n, lower: lower)) }
    func inciteRebellion(_ n: Int) async -> String? { await finish(native.inciteRebellion(n)) }
    func setHolyProvince(_ province: Int) async -> String? { await edit("setHoly", ["province": province]) }
    func foundNation(_ province: Int, war: Bool) async -> String? { await edit("foundNation", ["province": province, "war": war ? 1 : 0]) }
    func familyAction(_ id: Int, action: String) async -> String? { await finish(native.familyAction(id, action: action)) }
    func setTax(_ n: Int, _ value: String) async -> String? { await finish(native.setTax(n, value)) }
    func setIndustrialMode(_ n: Int, _ value: String) async -> String? { await finish(native.setIndustrialMode(n, value)) }
    func regionInfo(_ province: Int) async -> RegionInfo? {
        await panelQuery(RegionInfo.self) { await native.regionInfo(province) }
    }
    func renameRegion(_ province: Int, _ name: String) async -> String? {
        await edit("renameRegion", ["province": province, "name": name])
    }
    func setRegionCenter(_ province: Int) async -> String? { await finish(native.setRegionCenter(province)) }
    /// 大事记 by category, newest first.
    /// 名将谱: the commanders who earned a rank, the most merit first.
    func generals() async -> [GeneralEntry] {
        await panelQuery([GeneralEntry].self) { await native.generals() } ?? []
    }
    func chronicle(_ category: String) async -> [ChronicleEntry] {
        let rows = await panelQuery([ChronicleEntry].self) { await native.chronicle(category) } ?? []
        return ChronicleEntry.identified(rows)
    }
    func setCalendar(era: String, year: Int?) async -> String? { await finish(native.setCalendar(era: era, year: year)) }
    func setCityCulture(_ province: Int, _ culture: String) async -> String? { await finish(native.setCityCulture(province, culture)) }
    func tradeInfo(_ index: Int) async -> TradeOverview? {
        await query(TradeOverview.self) { await native.tradeInfo(index) }
    }
    func familyTree(_ family: String) async -> FamilyTree? {
        await query(FamilyTree.self) { await native.familyTree(family) }
    }
    func setLivelihood(_ n: Int, _ value: String) async -> String? { await finish(native.setLivelihood(n, value)) }
    func setSpecialty(_ province: Int, _ good: Int?) async -> String? { await finish(native.setSpecialty(province, good)) }
    func armyRecord(_ id: String) async -> ArmyService? {
        await panelQuery(ArmyService.self) { await native.armyRecord(id) }
    }
    func diplomacyInfo(_ index: Int) async -> DiplomacyOverview? {
        await panelQuery(DiplomacyOverview.self) { await native.diplomacyInfo(index) }
    }
    /// 国家详情与十二维国家精神内存预取缓存（按世界版本 + 国家编号缓存，点击州郡时即刻预热所属国家，切入国家详情零闪烁、零二次重排卡顿）。

    func nationReportOwner(_ index: Int) -> NationPageRead.Owner {
        let identity = state.flatMap { $0.nations.indices.contains(index) ? $0.nations[index].id : nil }
        return .init(world: worldID, epoch: worldEpoch, revision: controller.worldRevision,
                     nation: index, nationID: identity, editRevision: panelEditRevision)
    }

    func cachedNationInfo(_ index: Int, maxAgeDays: Int = 30) -> NationInfo? {
        guard let state, state.nations.indices.contains(index),
              let hit = nationInfoCache[nationReportOwner(index).cacheKey],
              state.day >= hit.day, state.day - hit.day <= maxAgeDays else { return nil }
        return hit.info
    }

    func cachedNationalSpirits(_ index: Int, maxAgeDays: Int = 30) -> NationalSpirits.NationSpiritsSnapshot? {
        guard let state, state.nations.indices.contains(index),
              let hit = nationalSpiritsCache[nationReportOwner(index).cacheKey],
              state.day >= hit.day, state.day - hit.day <= maxAgeDays else { return nil }
        return hit.snap
    }

    func nationInfo(_ index: Int) async -> NationInfo? {
        guard let requestedDay = state?.day, state?.nations.indices.contains(index) == true else { return nil }
        let owner = nationReportOwner(index)
        let fetched = await panelQuery(NationInfo.self) { await native.nationInfo(index) }
        guard !Task.isCancelled, state?.nations.indices.contains(index) == true,
              owner == nationReportOwner(index) else { return nil }
        if let fetched, state?.day == requestedDay {
            if nationInfoCache.count > 24 { nationInfoCache.removeAll(keepingCapacity: true) }
            nationInfoCache[owner.cacheKey] = (day: requestedDay, info: fetched)
        }
        return fetched
    }
    struct NationProvinceRow: Decodable, Identifiable {
        var id: Int { index }
        let index: Int; let name: String; let population: Int; let capacity: Int
        let defense: Int; let fortress: Bool; let capital: Bool; let port: Bool
        let specialty: String; let culture: String; let religion: String
        var governor: String? = nil; var governorFit: Double? = nil
        var familyId: String? = nil; var familyName: String? = nil
        let armies: Int
    }
    func nationProvinces(_ index: Int) async -> [NationProvinceRow] {
        await query([NationProvinceRow].self) { await native.nationProvinces(index) } ?? []
    }
    func throneCandidates(_ index: Int) async -> [NationInfo.Person] {
        await query([NationInfo.Person].self) { await native.throneCandidates(index) } ?? []
    }
    func enthronePerson(_ index: Int, person: Int) async -> String? {
        await finish(native.enthronePerson(index, person: person))
    }
    /// Alliance with another state, or leaving the current one (b < 0).
    func alliance(_ a: Int, with b: Int) async -> String? { await finish(native.alliance(a, with: b)) }
    func releaseVassal(_ n: Int) async -> String? { await finish(native.releaseVassal(n)) }
    func makeVassal(_ vassal: Int, of overlord: Int) async -> String? { await finish(native.makeVassal(vassal, of: overlord)) }
    func annex(_ target: Int, by annexer: Int) async -> String? { await finish(native.annex(target, by: annexer)) }
    func setAutoDiplomacy(_ n: Int, _ enabled: Bool) async -> String? { await finish(native.setAutoDiplomacy(n, enabled)) }
    func regimeTransition(_ n: Int, action: String) async -> String? { await edit("regimeTransition", ["n": n, "action": action]) }
    func partyAction(_ n: Int, party: Int, action: String) async -> String? { await edit("partyAction", ["n": n, "party": party, "action": action]) }
    func nationDecree(_ n: Int, kind: String) async -> String? { await edit("nationDecree", ["n": n, "kind": kind]) }
    func sendUltimatum(_ from: Int, to: Int, demand: String) async -> String? { await edit("sendUltimatum", ["from": from, "to": to, "demand": demand]) }
    func formCoalition(_ caller: Int, against target: Int) async -> String? { await edit("formCoalition", ["caller": caller, "target": target]) }
    func covertAction(_ from: Int, target: Int, kind: String) async -> String? { await edit("covertAction", ["from": from, "target": target, "kind": kind]) }
    func mediatePeace(_ mediator: Int, between a: Int, and b: Int) async -> String? { await edit("mediatePeace", ["mediator": mediator, "a": a, "b": b]) }
    func grantFief(_ n: Int, family: String, province: Int? = nil) async -> String? {
        var args: [String: Any] = ["n": n, "family": family]
        if let province { args["province"] = province }
        return await edit("grantFief", args)
    }
    func revokeFief(_ n: Int, family: String) async -> String? { await edit("revokeFief", ["n": n, "family": family]) }

    func provinceInfo(_ index: Int) async -> ProvinceInfo? {
        await panelQuery(ProvinceInfo.self) { await native.province(index) }
    }

    // MARK: v6.0.0 HOI4 战略核武 · 工业动员 · 叛乱模式 · 时代军制
    func nuclearInfo(nation: Int) async -> Data? {
        await native.nuclearInfo(nation)
    }
    func buildReactor(nation: Int) async -> String? {
        await finish(native.buildReactor(nation))
    }
    func nuclearStrike(attacker: Int, province: Int) async -> String? {
        let beforeFlashID = controller.nukeFlash?.id
        let err = await finish(native.nuclearStrike(attacker: attacker, province: province))
        if err == nil && controller.nukeFlash?.id == beforeFlashID {
            lastHandledNukeDay = state?.lastNukeDay ?? lastHandledNukeDay
            lastHandledNukeProvince = province
            controller.nukeFlash = (id: UUID(), province: province)
        }
        return err
    }
    func mobilizeIndustry(nation: Int, level: String) async -> String? {
        await finish(native.mobilizeIndustry(nation, level: level))
    }
    func setRebelMode(_ mode: String) async -> String? {
        await finish(native.setRebelMode(mode))
    }
    func eraMilitaryInfo(nation: Int) async -> Data? {
        await native.eraMilitaryInfo(nation)
    }
}
