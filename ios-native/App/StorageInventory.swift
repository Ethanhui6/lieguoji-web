import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// 只枚举本游戏的文档、热更目录和明确管理的缓存。未识别文件、链接、玩家作品均不开放删除。
enum StorageInventory {
    enum Section: String, Identifiable, CaseIterable, Sendable {
        case saves = "存档", maps = "地图", scenarios = "剧本", updates = "更新"
        case hot = "热更", cache = "缓存", other = "其他"
        var id: String { rawValue }

        var explanation: String {
            switch self {
            case .saves: return "当前世界、备份、卷宗与回溯节点均受保护。共用地形按实际文件在地图中记一次。"
            case .maps: return "高清地图按精度分组。存档依赖的地形数据和内置基础地图不会被清理。"
            case .scenarios: return "本机工坊作品含封面。多个剧本共用的资源包单独计量，不分摊到每个剧本。"
            case .updates: return "仅统计游戏保存的安装包和分片，签名工具与“文件”中的副本不在此列。"
            case .hot: return "已安装资源、下载分片和回滚副本分开显示。只有本机已落盘的数据计入总量。"
            case .cache: return "仅可移除确认能重建的单项。再次查看时会重新生成或下载，不影响原始存档和作品。"
            case .other: return "未识别或暂时无法读取的内容保留原样。这里不提供批量删除。"
            }
        }
    }

    struct Roots: Sendable {
        let documents: URL
        let caches: URL
        let hot: URL
        var settlements: URL? = nil
        var available: Int64? {
            #if canImport(Darwin)
            return (try? documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
            #else
            return nil
            #endif
        }
    }

    struct File: Sendable, Equatable {
        let url: URL
        let path: String
        let identity: String
        let size: Int64
        let allocated: Int64
        let links: Int
        let modified: Date
        var name: String { url.lastPathComponent }
    }

    struct Entry: Identifiable, Sendable {
        let id: String
        let section: Section
        var name: String
        var note: String
        var files: [File] = []
        var bytes: Int64 = 0
        var shared: Int64 = 0
        var references: [String] = []
        var removable = false
        var exclusive: Int64 { files.reduce(0) { $0 + ($1.links == 1 ? $1.allocated : 0) } }
        var reclaimable: Int64 { removable ? exclusive : 0 }
    }

    /// 只记录上次完整扫描的七类空间和时间，不保存文件名、路径或用户内容。
    struct Footprint: Codable, Sendable {
        let date: Date
        let bytes: [String: Int64]

        func changes(since old: Footprint) -> [Change] {
            guard date >= old.date, Section.allCases.allSatisfy({ section in
                (old.bytes[section.rawValue] ?? -1) >= 0 && (bytes[section.rawValue] ?? -1) >= 0
            }) else { return [] }
            return Section.allCases.compactMap { section -> Change? in
                guard let value = bytes[section.rawValue], let previous = old.bytes[section.rawValue],
                      value != previous else { return nil }
                return Change(section: section, delta: value - previous)
            }.sorted { a, b in
                abs(a.delta) == abs(b.delta) ? a.id < b.id : abs(a.delta) > abs(b.delta)
            }
        }
    }

    struct Change: Identifiable, Sendable {
        let section: Section
        let delta: Int64
        var id: String { section.id }
    }

    struct Snapshot: Sendable {
        private(set) var entries: [Entry] = []
        private(set) var total: Int64 = 0
        private(set) var removable: Int64 = 0
        private var allocated = [Section: Int64]()
        var warnings: [String] = []
        var available: Int64?

        init(available: Int64? = nil) { self.available = available }

        fileprivate mutating func index(_ sorted: [Entry]) {
            entries = sorted
            total = 0
            removable = 0
            allocated.removeAll(keepingCapacity: true)
            for item in sorted {
                total += item.bytes
                removable += item.reclaimable
                allocated[item.section, default: 0] += item.bytes
            }
        }

        func size(_ section: Section) -> Int64 { allocated[section] ?? 0 }

        func footprint(at date: Date = Date()) -> Footprint? {
            guard warnings.isEmpty else { return nil }
            return Footprint(date: date, bytes: Dictionary(uniqueKeysWithValues: Section.allCases.map { ($0.rawValue, size($0)) }))
        }
    }

    struct Result: Sendable {
        let snapshot: Snapshot
        let message: String
    }

    static func format(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    // st_blocks 记录分配的 512 字节块。预分配逻辑长度不是已下载量，更不是可释放量。
    static func inspect(_ url: URL, path: String) -> File? {
        #if canImport(Darwin)
        var st = stat()
        guard lstat(url.path, &st) == 0, (Int32(st.st_mode) & Int32(S_IFMT)) == Int32(S_IFREG) else { return nil }
        let time = Date(timeIntervalSince1970: Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9)
        return File(url: url, path: path, identity: "\(st.st_dev):\(st.st_ino)", size: Int64(st.st_size),
                    allocated: max(0, Int64(st.st_blocks)) * 512, links: Int(st.st_nlink), modified: time)
        #else
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              a[.type] as? FileAttributeType == .typeRegular,
              let sz = a[.size] as? NSNumber, let modified = a[.modificationDate] as? Date else { return nil }
        let identity = (a[.systemFileNumber] as? NSNumber)?.stringValue ?? url.path
        return File(url: url, path: path, identity: identity, size: sz.int64Value,
                    allocated: sz.int64Value, links: (a[.referenceCount] as? NSNumber)?.intValue ?? 1, modified: modified)
        #endif
    }

    private struct Metadata: Decodable {
        let title: String?
        let id: String?
        let dateText: String?
        let scenarioId: String?
        let staticsHash: String?
        let hasEmbeddedStatics: Bool?
    }

    /// 读取 LGC4 的 38 字节前导和有界元数据，不加载缩略图、动态数据或地形。
    private static func saveInfo(_ file: File) -> Metadata? {
        guard let stream = try? FileHandle(forReadingFrom: file.url) else { return nil }
        defer { try? stream.close() }
        guard let h = try? stream.read(upToCount: 38), h.count == 38,
              h.starts(with: [0x4C, 0x47, 0x43, 0x34, 1]) else { return nil }
        let length = (6...9).reversed().reduce(0) { ($0 << 8) | Int(h[$1]) }
        guard length > 0, length <= 262_144, Int64(length) + 38 <= file.size,
              let raw = try? stream.read(upToCount: length), raw.count == length else { return nil }
        return try? JSONDecoder().decode(Metadata.self, from: raw)
    }

    private static func metadata(_ file: File) -> Metadata? {
        guard file.size <= 16_777_216, let data = try? Data(contentsOf: file.url, options: .mappedIfSafe) else { return nil }
        return try? JSONDecoder().decode(Metadata.self, from: data)
    }

    static func validCache(_ file: File, root: URL) -> Bool {
        guard file.links == 1, file.allocated > 0, !file.name.hasPrefix(".") else { return false }
        let dir = file.url.deletingLastPathComponent()
        let category = dir.lastPathComponent
        let expected = root.resolvingSymlinksInPath().appendingPathComponent(category, isDirectory: true)
        guard dir.resolvingSymlinksInPath().standardizedFileURL.path == expected.standardizedFileURL.path else { return false }
        let re: String
        let magic: [UInt8]
        switch category {
        case "ScenarioSnapshots":
            re = #"^v[0-9_]+_b[0-9]+_[\p{L}\p{N}_-]{1,24}_[0-9a-f]{1,16}\.lgs$"#
            magic = [0x4C, 0x47, 0x53, 0x31]
        case "ScenarioThumbs":
            re = #"^v[0-9_]+_b[0-9]+_w[0-9]+_[0-9a-f]{1,16}\.jpg$"#
            magic = [0xFF, 0xD8, 0xFF]
        case "EventArtHD":
            re = #"^[A-Za-z0-9_-]+\.jpg$"#
            magic = [0xFF, 0xD8, 0xFF]
        default: return false
        }
        guard file.name.range(of: re, options: .regularExpression) != nil,
              let stream = try? FileHandle(forReadingFrom: file.url) else { return false }
        defer { try? stream.close() }
        return (try? stream.read(upToCount: magic.count)) == Data(magic)
    }

    private static func enumerate(_ root: URL, prefix: String, warnings: inout [String]) -> [File] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        guard let attrs = try? fm.attributesOfItem(atPath: root.path),
              attrs[.type] as? FileAttributeType == .typeDirectory else {
            warnings.append("\(prefix) 不是可读取的本机目录，已跳过")
            return []
        }
        var result: [File] = []
        let rootPath = root.standardizedFileURL.path + "/"
        var failures: [String] = []
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { url, _ in
            failures.append("\(prefix) 下的 \(url.lastPathComponent) 无法读取")
            return true
        }) else {
            warnings.append("\(prefix) 无法扫描")
            return []
        }
        for case let url as URL in walker {
            if Task.isCancelled { break }
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(rootPath) else { walker.skipDescendants(); continue }
            let path = prefix + "/" + String(full.dropFirst(rootPath.count))
            guard let flags = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  flags.isSymbolicLink != true else {
                walker.skipDescendants()
                warnings.append("\(path) 为链接或无法核实，已跳过")
                continue
            }
            if flags.isDirectory == true { continue }
            guard let file = inspect(url, path: path) else {
                warnings.append("\(path) 暂时不可读取")
                continue
            }
            result.append(file)
        }
        warnings.append(contentsOf: failures)
        return result
    }

    static func scan(_ roots: Roots) -> Snapshot {
        var snapshot = Snapshot(available: roots.available)
        var all = enumerate(roots.documents, prefix: "文档", warnings: &snapshot.warnings)
        all += enumerate(roots.hot, prefix: "资源", warnings: &snapshot.warnings)
        if let shared = roots.settlements {
            all += enumerate(shared, prefix: "精绘", warnings: &snapshot.warnings)
        }
        for dir in ["ScenarioSnapshots", "ScenarioThumbs", "EventArtHD", "Updates"] {
            let root = roots.caches.appendingPathComponent(dir, isDirectory: true)
            all += enumerate(root, prefix: "缓存/" + dir, warnings: &snapshot.warnings)
        }
        var items: [String: Entry] = [:]
        var counted = Set<String>()
        var staticRefs: [String: [String]] = [:]
        var scenarioRefs: [String: [String]] = [:]
        var scenarioIDs: [String: String] = [:]
        var staticIDs: [String: String] = [:]
        let saves = "文档/列国纪/"
        let workshop = saves + "工坊舆图/"
        var links = [String: Int]()
        for file in all { links[file.identity, default: 0] += 1 }
        var visited = Set<String>()
        var groupedLinks = Set<String>()
        for file in all.sorted(by: { $0.path < $1.path }) {
            if Task.isCancelled { return Snapshot() }
            guard visited.insert(file.url.standardizedFileURL.path).inserted else { continue }
            let path = file.path
            let base = (path as NSString).deletingPathExtension
            let name = file.name
            let stem = file.url.deletingPathExtension().lastPathComponent
            var entry = Entry(id: path, section: .other, name: name, note: "未确认用途，保留原件")
            if path.hasPrefix(workshop) {
                let cover = path.hasPrefix(workshop + "covers/") && name.hasSuffix("_cover.jpg")
                let key = cover ? workshop + String(stem.dropLast(6)) : base
                if cover || name.hasSuffix(".json") {
                    entry = Entry(id: key, section: .scenarios, name: (key as NSString).lastPathComponent, note: "工坊原件与封面，禁止作为缓存清理")
                    if !cover, let info = metadata(file) {
                        if let title = info.title, !title.isEmpty { entry.name = title }
                        if let id = info.id { scenarioIDs[key] = id }
                    }
                }
            } else if path.hasPrefix(saves) && (name.hasSuffix(".lgj") || name == "current.lgj.bak" || name.hasSuffix(".json")) {
                let isIndex = name.hasSuffix(".json")
                let label = name == "current.lgj.bak" ? "上次存档备份" : stem
                let info = isIndex ? metadata(file) : saveInfo(file)
                let isLive = name == "当前世界.lgj" || name == "当前世界.json"
                let isBackup = name == "current.lgj.bak" || name == "导入前备份.lgj"
                let isReplay = path.hasPrefix(saves + "回溯节点/")
                let key = isBackup ? path : base
                let title = info?.title.flatMap { $0.isEmpty ? nil : $0 } ?? label
                let note = isLive ? "当前世界，禁止清理" : (isBackup ? "恢复用备份，禁止清理" : (isReplay ? "回溯节点，保留历史分支" : "本地卷宗，未核实外部备份"))
                entry = Entry(id: key, section: .saves, name: title, note: note)
                if let date = info?.dateText, !date.isEmpty { entry.note += "，\(date)" }
                if let key = info?.staticsHash, info?.hasEmbeddedStatics == false {
                    staticRefs[key, default: []].append(title)
                    entry.references.append("依赖外部地形 \(key.prefix(10))")
                }
                if let scenario = info?.scenarioId, !scenario.isEmpty { scenarioRefs[scenario, default: []].append(title) }
            } else if path.hasPrefix("文档/WorldStatics/") {
                let key = String(stem.dropFirst("static_".count))
                staticIDs[path] = key
                entry = Entry(id: path, section: .maps, name: "存档地形 \(key.prefix(10))", note: "外部地形，可能供多个存档使用")
            } else if path.hasPrefix("缓存/Updates/") {
                let note = name.hasSuffix(".ipa") ? "安装包" : (name.hasSuffix(".part") ? "下载分片" : "下载记录或其他文件")
                entry = Entry(id: path, section: .updates, name: name, note: note + "，在上方更新管理中操作")
            } else if path.hasPrefix("缓存/") {
                let kind = file.url.deletingLastPathComponent().lastPathComponent
                let label = kind == "ScenarioSnapshots" ? "剧本快照" : (kind == "ScenarioThumbs" ? "剧本缩略图" : "事件插图")
                let canRemove = (links[file.identity] == 1) && validCache(file, root: roots.caches)
                entry = Entry(id: path, section: .cache, name: label + " " + stem,
                              note: canRemove ? "可重建，允许单独移除" : "文件状态或来源未确认，已保护")
                entry.removable = canRemove
            } else if path.hasPrefix("精绘/"), name.hasSuffix(".mesh") || name.hasSuffix(".chunk") {
                let partial = name.hasSuffix(".chunk")
                entry = Entry(id: partial ? "trim:parts" : "trim:mesh", section:.maps,
                              name:partial ? "街区精绘 · 已下载分片" : "街区精绘 · 共享建筑",
                              note:"在街区精绘中按地区管理。基础城镇与存档不受影响。")
            } else if path.hasPrefix("资源/") {
                let rel = String(path.dropFirst("资源/".count))
                let folder = rel.split(separator: "/").first.map(String.init) ?? name
                if rel.hasPrefix(".staging/") {
                    entry = Entry(id: "hot:verified", section: .hot, name: "已校验的暂存资源", note: "下一次继续时会先复核文件，整批通过后再生效")
                } else if rel.hasPrefix(".rollback/") {
                    entry = Entry(id: "hot:rollback", section: .hot, name: "热更回滚副本", note: "恢复上次资源时使用")
                } else if name.hasSuffix(".part") || name.hasSuffix(".meta") || name.contains(".tmp.") {
                    entry = Entry(id: "hot:staging", section: .hot, name: "热更下载中的文件", note: "暂停与断点信息，禁止当作缓存清理")
                } else if folder == "HDMeshes" {
                    let tier = rel.contains("120k") ? "120K" : (rel.contains("60k") ? "60K" : "其他")
                    entry = Entry(id: "mesh:" + tier, section: .maps, name: tier + " 高清地图", note: "多个剧本共用，详情中可检查当前依赖")
                } else if rel == "Content/scenarios.json" || rel.hasPrefix("Content/historical-scenarios-") {
                    entry = Entry(id: path, section: .scenarios, name: "共享剧本包 " + stem, note: "多剧本共用的下载资源，不能拆除单个条目")
                } else {
                    entry = Entry(id: "hot:" + folder, section: .hot, name: folder, note: "已下载资源或管理记录，保留原件")
                }
            }
            // 先取走分组，避免大资源包每加入一个文件都复制已积累的整个数组。
            if var previous = items.removeValue(forKey: entry.id) {
                if name.hasSuffix(".lgj") || (path.hasPrefix(workshop) && name.hasSuffix(".json")) {
                    if entry.name != stem { previous.name = entry.name }
                    previous.note = entry.note
                    previous.references += entry.references
                }
                entry = previous
            }
            if file.links > 1 || (links[file.identity] ?? 0) > 1 {
                if groupedLinks.insert(entry.id + "\u{0}" + file.identity).inserted { entry.shared += file.allocated }
                entry.removable = false
            }
            if inspect(file.url, path: path) != file {
                snapshot.warnings.append("\(path) 扫描时发生变化，请重新扫描")
                entry.removable = false
            }
            if counted.insert(file.identity).inserted { entry.bytes += file.allocated }
            entry.files.append(file)
            items[entry.id] = entry
        }
        for (id, key) in staticIDs {
            items[id]?.references += (staticRefs[key] ?? []).map { "存档引用  " + $0 }
        }
        for (id, key) in scenarioIDs {
            items[id]?.references += (scenarioRefs[key] ?? []).map { "存档引用  " + $0 }
        }
        let knownStaticIDs = Set(staticIDs.values)
        for (key, refs) in staticRefs where !knownStaticIDs.contains(key) {
            snapshot.warnings.append("\(refs.joined(separator: "、")) 依赖的地形 \(key.prefix(10)) 未找到")
        }
        snapshot.index(items.values.sorted { a, b in
            a.bytes == b.bytes ? a.id < b.id : a.bytes > b.bytes
        })
        return snapshot
    }

    static func removeCache(_ item: Entry, roots: Roots) -> Result {
        let before = scan(roots)
        func failure(_ reason: String) -> Result { Result(snapshot: before, message: reason) }
        guard !Task.isCancelled, item.section == .cache, item.removable, item.files.count == 1,
              let file = item.files.first, let fresh = before.entries.first(where: { $0.id == item.id }),
              fresh.removable, fresh.files == item.files,
              validCache(file, root: roots.caches), inspect(file.url, path: file.path) == file else {
            return failure("文件已变化、正在使用或未核实来源，未移除。")
        }
        let removed = SnapshotDiskBudget.exclusive {
            guard inspect(file.url, path: file.path) == file, validCache(file, root: roots.caches) else { return false }
            #if canImport(Darwin)
            return unlink(file.url.path) == 0
            #else
            return (try? FileManager.default.removeItem(at: file.url)) != nil
            #endif
        }
        guard removed else { return failure("未能移除「\(file.name)」，请重新扫描。") }
        let after = scan(roots)
        let remaining = after.entries.contains { $0.id == item.id }
        let delta = min(item.bytes, max(0, before.total - after.total))
        let message = remaining ? "文件已被重新生成，未计入释放量。" : "重扫后已用空间减少 \(format(delta))。"
        return Result(snapshot: after, message: message)
    }
}

/// 只管理本应用生成、签名正确的 LGS1 快照。压缩在锁外进行，读取、换入和回收不交叉。
enum SnapshotDiskBudget {
    private static let lock = NSRecursiveLock()
    static let maximumBytes: Int64 = 96 * 1_048_576
    static let maximumCount = 12

    static func exclusive<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    static func trim(_ folder: URL, schema: String, bytes: Int64 = maximumBytes, count: Int = maximumCount) {
        exclusive {
            let fm = FileManager.default
            guard folder.lastPathComponent == "ScenarioSnapshots",
                  let list = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            else { return }
            let root = folder.deletingLastPathComponent()
            let snapshots = list.compactMap { StorageInventory.inspect($0, path: $0.lastPathComponent) }
                .filter { StorageInventory.validCache($0, root: root) }
                .sorted { $0.modified == $1.modified ? $0.path < $1.path : $0.modified > $1.modified }
            var slots = max(0, count)
            var space = max(0, bytes)
            for file in snapshots {
                if slots > 0, file.name.hasPrefix(schema + "_"), file.allocated <= space {
                    slots -= 1
                    space -= file.allocated
                } else if StorageInventory.inspect(file.url, path: file.path) == file {
                    try? fm.removeItem(at: file.url)
                }
            }
        }
    }
}
