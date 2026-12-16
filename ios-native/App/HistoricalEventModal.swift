import SwiftUI
import UIKit
import ImageIO
import Darwin
import LieguojiCore

/// v16.0.0 零主线程卡顿 + 内置 52 幅真实高清历史照片/名画 0ms 瞬显画卷加载器：
/// - 优先从 App 内置 `EventArt/<key>.jpg`（960×400 真实二战/一战/拿破仑/冷战高清历史影像与古典博物馆名画）同步 0ms 解码并入缓存；
/// - 其次支持 HotPack / 按需服务器拉取自定义剧本画卷；
/// - 兜底自动映射至同题材内置真图，彻底杜绝假渐变占位或千篇一律的重复顶图！
enum EventScrollImageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 48
        c.totalCostLimit = 36 * 1024 * 1024
        return c
    }()

    // NSCache only counts decoded pixels if insertions specify a cost.
    private static func retainImage(_ image: UIImage, forKey key: NSString) {
        guard let cg = image.cgImage else { return }
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
    }

    static func releaseMemory() {
        cache.removeAllObjects()
    }

    private static let artIO = DispatchQueue(label: "lgj.event-art.trim", qos: .utility)
    private static func trimArt() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: hdDiskDir, includingPropertiesForKeys: Array(keys))) ?? []
        var rows = [(URL, Int, Date)]()
        var size = 0
        for url in files where url.lastPathComponent.range(of: #"^[A-Za-z0-9_-]+\.jpg$"#, options: .regularExpression) != nil {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                  v.isSymbolicLink != true, let n = v.fileSize, let date = v.contentModificationDate else { continue }
            rows.append((url, n, date))
            size += n
        }
        let limit = 64 * 1_048_576
        if size <= limit { return }
        for (file, n, _) in rows.sorted(by: { $0.2 < $1.2 }) where size > limit {
            // Never recursively remove a directory if the path changed during the scan.
            if unlink(file.path) == 0 { size -= n }
        }
    }

    static func cached(_ key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    private static func decodeDownsampled(url: URL, maxPixel: Int = 960) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    private static func bundledURL(for key: String) -> URL? {
        guard !key.isEmpty else { return nil }
        for ext in ["jpg", "jpeg", "png"] {
            if let u = Bundle.main.url(forResource: key, withExtension: ext, subdirectory: "EventArt") { return u }
            if let u = Bundle.main.url(forResource: key, withExtension: ext, subdirectory: "Resources/EventArt") { return u }
            if let u = Bundle.main.url(forResource: key, withExtension: ext) { return u }
        }
        return nil
    }

    /// 0ms 同步读取内置真实高清历史照片/名画（单张 ~75 KB，解码 <2ms），保证弹窗首帧即呈现高清历史影像。
    static func bundledSync(_ key: String) -> UIImage? {
        let lookup = key.isEmpty ? "scroll_silkroad_peace" : key
        if let hit = cache.object(forKey: lookup as NSString) { return hit }
        if let url = bundledURL(for: lookup), let img = decodeDownsampled(url: url, maxPixel: 960) {
            retainImage(img, forKey: lookup as NSString)
            return img
        }
        // 兜底匹配同题材内置真实历史高清图（绝不回退空洞占位图）
        let fallbackKey: String = {
            let lower = lookup.lowercased()
            if lower.contains("193") || lower.contains("194") || lower.contains("ww2") || lower.contains("blitz") {
                return "event_fall_weiss_1939"
            }
            if lower.contains("191") || lower.contains("ww1") { return "scroll_verdun_1916" }
            if lower.contains("180") || lower.contains("181") || lower.contains("napoleon") { return "scroll_austerlitz_1805" }
            if lower.contains("195") || lower.contains("196") || lower.contains("cold") { return "scroll_berlin_airlift_1948" }
            if lower.contains("sengoku") || lower.contains("japan") { return "scroll_sekigahara_1600" }
            return "scroll_silkroad_peace"
        }()
        if fallbackKey != lookup {
            if let hit = cache.object(forKey: fallbackKey as NSString) { return hit }
            if let url = bundledURL(for: fallbackKey), let img = decodeDownsampled(url: url, maxPixel: 960) {
                retainImage(img, forKey: fallbackKey as NSString)
                return img
            }
        }
        return nil
    }

    static func loadAsync(_ key: String) async -> UIImage? {
        guard !key.isEmpty else { return bundledSync("scroll_silkroad_peace") }
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let bundled = bundledSync(key) { return bundled }

        let localHit: UIImage? = await Task.detached(priority: .userInitiated) {
            for sub in ["EventArt", "EventScrolls"] {
                for ext in ["jpg", "png", "webp"] {
                    guard let url = HotPackManager.resourceURL(name: key, ext: ext, subdirectory: sub) else { continue }
                    if let img = decodeDownsampled(url: url) {
                        return img
                    }
                }
            }
            return nil
        }.value
        if let localHit {
            retainImage(localHit, forKey: key as NSString)
            return localHit
        }

        var fetchedURL = await HotPackManager.fetchOnDemand(path: "EventScrolls/\(key).jpg")
        if fetchedURL == nil {
            fetchedURL = await HotPackManager.fetchOnDemand(path: "EventScrolls/\(key).png")
        }
        if let fetchedURL {
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                decodeDownsampled(url: fetchedURL)
            }.value
            if let decoded {
                retainImage(decoded, forKey: key as NSString)
                return decoded
            }
        }
        return bundledSync("scroll_silkroad_peace")
    }

    private static let hdDiskDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("EventArtHD", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let hdSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    /// v38.0.1/v38.0.4：收口端点至 EndpointDirectory，并默认关闭弹窗期明文远程抢图（优先内置与热更离线画卷，彻底杜绝弹窗网络抖动）。
    private static var serverArtBase: String { EndpointDirectory.eventArtBaseURL }

    /// 服务端高清历史实景图加载器（仅本地磁盘缓存命中时直接升清，离线优先不阻塞弹窗首帧）。
    static func loadServerHD(eventId: String, illustration: String) async -> UIImage? {
        let candidates = [eventId, illustration]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        let uniqueKeys = candidates.filter {
            $0.utf8.count < 180 && $0.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil && seen.insert($0).inserted
        }
        for key in uniqueKeys {
            let memKey = "hd:\(key)" as NSString
            if let hit = cache.object(forKey: memKey) { return hit }
            let diskURL = hdDiskDir.appendingPathComponent("\(key).jpg")
            if FileManager.default.fileExists(atPath: diskURL.path) {
                let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                    decodeDownsampled(url: diskURL, maxPixel: 1440)
                }.value
                if let decoded {
                    retainImage(decoded, forKey: memKey)
                    return decoded
                }
            }
        }
        guard !ShotTour.on, UserDefaults.standard.bool(forKey: "events.fetchOnlineHDArt") else { return nil }
        for key in uniqueKeys {
            guard let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "\(serverArtBase)/\(encoded).jpg") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 5
            guard let (data, resp) = try? await hdSession.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  http.statusCode == 200,
                  !Task.isCancelled, (4096...12_582_912).contains(data.count),
                  CGImageSourceCreateWithData(data as CFData, nil) != nil else { continue }
            let diskURL = hdDiskDir.appendingPathComponent("\(key).jpg")
            let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                do { try data.write(to: diskURL, options: .atomic) } catch { return nil }
                let image = decodeDownsampled(url: diskURL, maxPixel: 1440)
                artIO.async { trimArt() }
                return image
            }.value
            if let decoded {
                retainImage(decoded, forKey: "hd:\(key)" as NSString)
                return decoded
            }
        }
        return nil
    }

    /// 进入历史剧本时在后台低优静默预解码即将触发的前若干幅内置高清画卷，确保 120Hz 零掉帧。
    static func prewarm(keys: [String]) {
        var seen = Set<String>()
        let unique = keys.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(4)
        guard !unique.isEmpty else { return }
        Task.detached(priority: .utility) {
            for key in unique {
                if Task.isCancelled { break }
                if cached(key) != nil { continue }
                _ = await loadAsync(key)
            }
        }
    }
}

/// v15.0.0 全量 HOI4 效果码解析器：
/// - 修复旧版 `cede` 割地方/受让方颠倒显示（BUG-20）；
/// - 完整补全全部 12 剧本 90+ 国别标签、补齐 `buff` 行军速度加成 `spd` 显示；
/// - 与 `WrapLayout` 配合折行排布，零截断零吞触控！
private struct EventEffectChip: Identifiable {
    let id: String
    let label: String
    let color: Color

    private static let tagNames: [String: String] = [
        "germany": "德国", "germany_ww1": "德意志帝国", "west_germany": "联邦德国", "east_bloc": "华约阵营",
        "west_europe": "西欧北约", "warsaw_east": "华约东欧", "yugo_mideast": "南斯拉夫·中东", "latam": "拉美诸国",
        "ussr": "苏联", "ussr_fe": "苏联远东", "uk": "英国", "britain": "不列颠", "france": "法国", "poland": "波兰",
        "italy": "意大利", "austria": "奥地利", "austria_hungary": "奥匈帝国", "czechoslovakia": "捷克斯洛伐克",
        "slovakia": "斯洛伐克", "romania": "罗马尼亚", "hungary": "匈牙利", "finland": "芬兰",
        "spain": "西班牙", "portugal": "葡萄牙", "switzerland": "瑞士", "ireland": "爱尔兰",
        "belgium": "比利时", "netherlands": "荷兰", "denmark": "丹麦", "luxembourg": "卢森堡",
        "yugoslavia": "南斯拉夫", "serbia": "塞尔维亚", "bulgaria": "保加利亚", "greece": "希腊",
        "turkey": "土耳其", "ottoman": "奥斯曼", "sweden": "瑞典", "norway": "挪威",
        "estonia": "爱沙尼亚", "latvia": "拉脱维亚", "lithuania": "立陶宛",
        "usa": "美国", "usa_pacific": "美军太平洋", "us_pacific": "美军太平洋",
        "canada": "加拿大", "mexico": "墨西哥", "brazil": "巴西", "argentina": "阿根廷",
        "japan": "日本", "roc": "国民政府", "cpc": "抗日根据地", "yanan": "延安根据地", "prc": "新中国",
        "northeast": "东北军", "manchukuo": "伪满洲国", "kwantung": "关东军",
        "shanxi": "晋绥军", "guangxi": "桂系", "sichuan": "川军", "ma_clique": "西北马家军",
        "xinjiang": "新疆盛世才", "mongolia": "外蒙古", "yunnan": "滇军",
        "india": "印度", "uk_india": "英属印度", "burma": "英属缅甸", "uk_burma": "英属印缅",
        "indochina": "法属印支", "philippines": "菲律宾", "thailand": "泰国",
        "malaya": "英属马来亚", "uk_malaya": "英属马来亚", "dutch_east_indies": "荷属东印度", "dutch_ei": "荷属东印度",
        "australia": "澳大利亚", "new_zealand": "新西兰", "south_africa": "南非",
        "korea": "朝鲜", "goryeo": "高丽", "silla": "新罗", "vietnam": "越南", "daiviet": "大越", "iran": "伊朗", "egypt": "埃及",
        "tang": "大唐", "yan": "燕国", "tibet": "吐蕃", "tibet_tribes": "吐蕃诸部",
        "uighur": "回纥", "uyghur": "回纥", "nanzhao": "南诏", "bohai": "渤海国", "abbasid": "黑衣大食",
        "song": "大宋", "song_south": "南宋", "nsong": "南宋", "jin": "大金", "jin_1142": "大金", "liao": "大辽",
        "xia": "西夏", "xixia": "西夏", "dali": "大理", "mongol": "蒙古", "yuan": "大元",
        "ming": "大明", "qing": "后金/大清", "shun": "大顺",
        "oda": "织田", "takeda": "武田", "tokugawa": "德川", "matsudaira": "松平", "uesugi": "上杉", "imagawa": "今川",
        "mori": "毛利", "hojo": "北条", "shimazu": "岛津", "otomo": "大友", "date": "伊达",
        "miyoshi": "三好", "chosokabe": "长宗我部", "asakura": "朝仓", "saito": "斋藤", "ryuzoji": "龙造寺",
        "ashikaga": "足利幕府", "azai": "浅井", "rokkaku": "六角", "kitabatake": "北畠", "amago": "尼子",
        "ukita": "宇喜多", "satake": "佐竹", "mogami": "最上", "nanbu": "南部", "akechi": "明智", "hashiba": "羽柴",
        "caowei": "曹魏", "sunwu": "东吴", "liubei": "刘备", "liuzhang": "刘璋", "mateng": "马腾",
        "zhanglu": "张鲁", "gongsun": "公孙度", "xianbei": "鲜卑", "shixie": "士燮",
        "wei": "魏国", "shu": "蜀汉", "wu": "东吴", "qin": "大秦", "chu": "大楚", "zhao": "赵国", "qi": "齐国",
        "han": "韩国", "xiongnu": "匈奴", "baiyue": "百越", "qiangrong": "羌戎",
        "rome": "罗马", "carthage": "迦太基", "parthia": "帕提亚",
        "prussia": "普鲁士", "russia": "沙俄", "union": "联邦", "confederacy": "邦联"
    ]

    private static let lawNames: [String: String] = [
        "econ_total": "总体战体制",
        "econ_war": "战时经济",
        "econ_partial": "部分动员",
        "econ_civilian": "民用经济",
        "total_mobilization": "总体战体制",
        "war_economy": "战时经济",
        "partial_mobilization": "部分动员",
        "civilian_economy": "民用经济",
        "extensive_conscription": "全面征兵",
        "draft_extensive": "全面征兵",
        "draft_all_adults": "全龄服役",
        "draft_limited": "有限征兵",
        "service_by_requirement": "全民兵役",
        "all_adults_serve": "全龄服役",
        "limited_conscription": "有限征兵",
        "volunteer_only": "志愿兵役",
        "focus_four_year": "四年重工军备",
        "focus_five_year": "五年重工计划",
        "focus_radar_airdef": "本土雷达防空",
        "focus_blitz_armored": "装甲闪击革新",
        "focus_lend_lease": "租借民主兵工厂",
        "focus_people_war": "人民战争持久战",
        "focus_atomic_proj": "曼哈顿核工程",
        "focus_carrier_fleet": "远洋航母决战",
        "focus_total_war": "总体战动员令"
    ]

    private static func tagLabel(_ raw: String) -> String {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = tagNames[key] { return hit }
        return raw.count <= 6 ? raw : String(raw.prefix(6))
    }

    private static func signedInt(_ raw: String?) -> (value: Int, text: String) {
        let v = Int(Double(raw ?? "0") ?? 0)
        return (v, v >= 0 ? "+\(v)" : "\(v)")
    }

    static func parse(_ code: String) -> [EventEffectChip] {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "ack" else { return [] }
        let positiveColor = GiltTokens.Palette.celadon
        let negativeColor = GiltTokens.Palette.cinnabar
        let warnColor = GiltTokens.Palette.goldDeep
        let blueColor = GiltTokens.Palette.tealInk
        let indigoColor = GiltTokens.Palette.ink
        let purpleColor = GiltTokens.Palette.secondary

        var out: [EventEffectChip] = []
        let tokens = trimmed.split(whereSeparator: { $0 == "|" || $0 == ";" })
        for (i, rawPart) in tokens.enumerated() {
            let parts = rawPart.split(separator: ":").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let kind = parts.first, !kind.isEmpty else { continue }
            switch kind {
            case "war":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let solo = (parts.count >= 4 && parts[3] == "0")
                let title = (!a.isEmpty && !b.isEmpty)
                    ? (solo ? "\(a) 单独对 \(b) 宣战" : "\(a) 向 \(b) 宣战")
                    : "爆发全面战争"
                out.append(EventEffectChip(id: "\(i)-war", label: title, color: Theme.seal))
            case "annex":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let title = (!a.isEmpty && !b.isEmpty) ? "\(a) 吞并 \(b)" : "直接吞并疆域"
                out.append(EventEffectChip(id: "\(i)-annex", label: title, color: negativeColor))
            case "cede", "cede_west", "annex_half", "partition":
                // 引擎格式严格为 cede:from:to:pct（parts[1]=割地方, parts[2]=受让方）
                let from = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let to = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let pct = parts.count >= 4 ? (Int(parts[3]) ?? 25) : 25
                let title = (!from.isEmpty && !to.isEmpty) ? "\(from) 割让 \(pct)% 州郡予 \(to)" : "割让核心州郡"
                out.append(EventEffectChip(id: "\(i)-cede", label: title, color: warnColor))
            case "cede_east":
                let from = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let to = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let pct = parts.count >= 4 ? (Int(parts[3]) ?? 45) : 45
                let title = (!from.isEmpty && !to.isEmpty) ? "\(from) 东部 \(pct)% 划归 \(to)" : "东部疆域瓜分"
                out.append(EventEffectChip(id: "\(i)-ceast", label: title, color: warnColor))
            case "puppet_split":
                let victor = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let victim = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let pct = parts.count >= 4 ? (Int(parts[3]) ?? 55) : 55
                let title = (!victor.isEmpty && !victim.isEmpty) ? "\(victor) 占 \(victim) \(pct)% 并立傀儡" : "割占 \(pct)% 并立傀儡"
                out.append(EventEffectChip(id: "\(i)-psplit", label: title, color: negativeColor))
            case "vassal", "puppet":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let title = (!a.isEmpty && !b.isEmpty) ? "\(b) 称臣附庸于 \(a)" : "确立宗藩附庸"
                out.append(EventEffectChip(id: "\(i)-vas", label: title, color: warnColor))
            case "ally", "coalition":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let title = (!a.isEmpty && !b.isEmpty) ? "\(a) 与 \(b) 缔结同盟" : "缔结战略同盟"
                out.append(EventEffectChip(id: "\(i)-ally", label: title, color: positiveColor))
            case "pact":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let yrs = parts.count >= 4 ? parts[3] : "5"
                let title = (!a.isEmpty && !b.isEmpty) ? "\(a)·\(b) \(yrs)年互不侵犯" : "签署互不侵犯条约"
                out.append(EventEffectChip(id: "\(i)-pact", label: title, color: blueColor))
            case "peace", "truce":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let title = (!a.isEmpty && !b.isEmpty) ? "\(a) 与 \(b) 停战议和" : "签署停战和约"
                out.append(EventEffectChip(id: "\(i)-peace", label: title, color: blueColor))
            case "buff", "united_front", "mobilize_front":
                let clause = String(rawPart).trimmingCharacters(in: .whitespacesAndNewlines)
                let who = kind != "united_front" && parts.count > 1 ? tagLabel(parts[1]) : ""
                let badges = HistoricalEvents.effectModifierBadges(effectCode: clause)
                for (j, badge) in badges.enumerated() {
                    let title = who.isEmpty ? badge.text : "\(who) \(badge.text)"
                    let tint = badge.tone == "bad" ? negativeColor : (kind == "buff" ? warnColor : positiveColor)
                    out.append(EventEffectChip(id: "\(i)-\(kind)-\(j)", label: title, color: tint))
                }
            case "blitz", "surge":
                // 格式：buff:specId:label:atk:def:spd:nav:days
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let label = parts.count >= 3 ? parts[2] : ""
                let atk = parts.count >= 4 ? (Double(parts[3]) ?? 0) : 0
                let def = parts.count >= 5 ? (Double(parts[4]) ?? 0) : 0
                let spd = parts.count >= 6 ? (Double(parts[5]) ?? 0) : 0
                let nav = parts.count >= 7 ? (Double(parts[6]) ?? 0) : 0
                let days = parts.count >= 8 ? parts[7] : (parts.count >= 3 ? parts[2] : "90")
                let isDebuff = (atk < 0 || (atk == 0 && def < 0))
                var detail: [String] = []
                if atk != 0 { detail.append("攻\(atk > 0 ? "+" : "")\(Int(atk.rounded()))%") }
                if def != 0 { detail.append("防\(def > 0 ? "+" : "")\(Int(def.rounded()))%") }
                if spd != 0 { detail.append("速\(spd > 0 ? "+" : "")\(Int(spd.rounded()))%") }
                if nav != 0 { detail.append("海\(nav > 0 ? "+" : "")\(Int(nav.rounded()))%") }
                let metric = detail.isEmpty ? "\(days)日加成" : "\(detail.joined(separator: "/")) · \(days)日"
                let text = (!label.isEmpty && Int(label) == nil) ? "\(who)「\(label)」\(metric)" : "\(who) \(metric)"
                out.append(EventEffectChip(id: "\(i)-buff", label: text.trimmingCharacters(in: .whitespaces), color: isDebuff ? negativeColor : warnColor))
            case "ic":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : nil)
                out.append(EventEffectChip(id: "\(i)-ic", label: "\(who) 军工 \(s.text)%", color: s.value >= 0 ? positiveColor : negativeColor))
            case "tension":
                let s = signedInt(parts.count >= 2 ? parts[1] : "10")
                out.append(EventEffectChip(id: "\(i)-ten", label: "紧张度 \(s.text)%", color: s.value > 0 ? Theme.seal : positiveColor))
            case "nuke":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let cnt = max(1, Int(parts.count >= 3 ? parts[2] : "1") ?? 1)
                out.append(EventEffectChip(id: "\(i)-nuke", label: "\(who) 核武 +\(cnt)", color: indigoColor))
            case "tech":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let cnt = max(1, Int(parts.count >= 3 ? parts[2] : "1") ?? 1)
                out.append(EventEffectChip(id: "\(i)-tech", label: "\(who) 科技革新 +\(cnt)", color: indigoColor))
            case "create_puppet":
                let master = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let puppetName = parts.count >= 5 && !parts[4].isEmpty ? parts[4] : "新附庸国"
                let title = !master.isEmpty ? "\(master) 扶持建国「\(puppetName)」" : "建国「\(puppetName)」"
                out.append(EventEffectChip(id: "\(i)-cpuppet", label: title, color: purpleColor))
            case "cede_region":
                let from = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let to = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let region = parts.count >= 4 ? String(parts[3].prefix(8)) : "要地"
                let title = (!from.isEmpty && !to.isEmpty) ? "\(from) 割让「\(region)」予 \(to)" : "划界移交要地"
                out.append(EventEffectChip(id: "\(i)-creg", label: title, color: warnColor))
            case "fortify":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let lvl = max(1, Int(parts.count >= 3 ? parts[2] : "2") ?? 2)
                out.append(EventEffectChip(id: "\(i)-fort", label: "\(who) 筑垒设防 Lv.\(lvl)", color: blueColor))
            case "neutral":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let on = parts.count < 3 || parts[2] != "0"
                out.append(EventEffectChip(id: "\(i)-neu", label: on ? "\(who) 恪守永久中立" : "\(who) 解除中立", color: on ? positiveColor : warnColor))
            case "rename":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let nextName = parts.count >= 3 && !parts[2].isEmpty ? parts[2] : "新政权"
                out.append(EventEffectChip(id: "\(i)-ren", label: "\(who) 改号「\(nextName)」", color: purpleColor))
            case "manpower":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : "10")
                out.append(EventEffectChip(id: "\(i)-mp", label: "\(who) 兵源 \(s.text)%", color: s.value >= 0 ? positiveColor : negativeColor))
            case "gold":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : "0")
                out.append(EventEffectChip(id: "\(i)-gold", label: "\(who) 军费 \(s.text)", color: s.value >= 0 ? warnColor : negativeColor))
            case "gold_months":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let m = Double(parts.count >= 3 ? parts[2] : "0") ?? 0
                let mText = m == floor(m) ? "\(m >= 0 ? "+" : "")\(Int(m))" : String(format: "%+.1f", m)
                out.append(EventEffectChip(id: "\(i)-gm", label: "\(who) \(mText)月岁入", color: m >= 0 ? positiveColor : negativeColor))
            case "lend_lease", "aid", "lendlease":
                let from = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let to = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let icD = parts.count >= 4 ? (Int(Double(parts[3]) ?? 0)) : 0
                let icTag = icD > 0 ? "(工业+\(icD))" : ""
                let title = (!from.isEmpty && !to.isEmpty) ? "\(from) 军援 \(to)\(icTag)" : "跨洋战略军援"
                out.append(EventEffectChip(id: "\(i)-ll", label: title, color: positiveColor))
            case "spawn_army", "army", "levy", "mobilize":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let troops = parts.count >= 3 ? (Int(parts[2]) ?? 10000) : 10000
                let unitName = parts.count >= 4 && !parts[3].isEmpty ? "「\(parts[3])」" : "精锐军团"
                out.append(EventEffectChip(id: "\(i)-spawn", label: "\(who) 编成\(unitName) \(Names.wan(troops))", color: indigoColor))
            case "deploy_army":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let loc = parts.count >= 3 ? String(parts[2].split(separator: "/").first ?? "前线") : "前线"
                let troops = parts.count >= 4 ? (Int(parts[3]) ?? 16000) : 16000
                let unitName = parts.count >= 6 && !parts[5].isEmpty ? "「\(parts[5])」" : "先遣军"
                out.append(EventEffectChip(id: "\(i)-deploy", label: "\(who) 进驻\(loc)\(unitName) \(Names.wan(troops))", color: indigoColor))
            case "lock_war":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                let untilY = parts.count >= 4 ? parts[3] : ""
                let title = (!a.isEmpty && !b.isEmpty) ? "\(a)·\(b) 锁战至\(untilY)年(防异常停火)" : "锁定历史主战"
                out.append(EventEffectChip(id: "\(i)-lwar", label: title, color: Theme.seal))
            case "unlock_war":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                out.append(EventEffectChip(id: "\(i)-ulwar", label: "\(a)·\(b) 解除停战锁", color: blueColor))
            case "transfer_front_army":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let dest = parts.count >= 3 ? String(parts[2].split(separator: "/").first ?? "新战区") : "新战区"
                out.append(EventEffectChip(id: "\(i)-xfer", label: "\(who) 主力战略转进\(dest)", color: blueColor))
            case "scorch_province":
                let loc = parts.count >= 2 ? String(parts[1].split(separator: "/").first ?? "城池") : "城池"
                let pct = parts.count >= 3 ? parts[2] : "55"
                out.append(EventEffectChip(id: "\(i)-scorch", label: "\(loc) 焦土清野 −\(pct)% 补给", color: negativeColor))
            case "annex_if_controlled":
                let a = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let b = parts.count >= 3 ? tagLabel(parts[2]) : ""
                out.append(EventEffectChip(id: "\(i)-annexc", label: "\(a) 达标收并 \(b)", color: negativeColor))
            case "spirit":
                if parts.count >= 3, let sp = NationalSpirits.byId[parts[2]] {
                    let who = tagLabel(parts[1])
                    let dur = (parts.count >= 4 ? Int(parts[3]) : nil).flatMap { $0 > 0 ? "(\($0)日)" : nil } ?? "(永久)"
                    out.append(EventEffectChip(id: "\(i)-sp", label: "\(who) 精神【\(sp.name)】\(dur)", color: sp.isNegative ? negativeColor : indigoColor))
                    for (ti, tag) in sp.modifierTags.prefix(4).enumerated() {
                        out.append(EventEffectChip(id: "\(i)-spt-\(ti)", label: tag.text, color: tag.positive ? positiveColor : negativeColor))
                    }
                }
            case "remove_spirit":
                if parts.count >= 3, let sp = NationalSpirits.byId[parts[2]] {
                    let who = tagLabel(parts[1])
                    out.append(EventEffectChip(id: "\(i)-rmsp", label: "\(who) 解除【\(sp.name)】", color: sp.isNegative ? positiveColor : warnColor))
                }
            case "assault_city":
                let atk = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let loc = parts.count >= 4 ? String(parts[3].split(separator: "/").first ?? "前线") : "前线"
                let troops = parts.count >= 5 ? (Int(parts[4]) ?? 18000) : 18000
                out.append(EventEffectChip(id: "\(i)-assault", label: "\(atk) 强袭\(loc) \(Names.wan(troops))", color: Theme.seal))
            case "form_union":
                let name = parts.count >= 4 && !parts[3].isEmpty ? parts[3] : "大联邦"
                out.append(EventEffectChip(id: "\(i)-union", label: "合并组建「\(name)」", color: purpleColor))
            case "space":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let pts = parts.count >= 3 ? parts[2] : "10"
                out.append(EventEffectChip(id: "\(i)-space", label: "\(who) 太空竞赛 +\(pts)", color: indigoColor))
            case "stability":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : "0")
                out.append(EventEffectChip(id: "\(i)-stab", label: "\(who) 稳定 \(s.text)%", color: s.value >= 0 ? positiveColor : negativeColor))
            case "war_support":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : "0")
                out.append(EventEffectChip(id: "\(i)-ws", label: "\(who) 战意 \(s.text)%", color: s.value >= 0 ? warnColor : negativeColor))
            case "morale", "destiny":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let s = signedInt(parts.count >= 3 ? parts[2] : "0")
                out.append(EventEffectChip(id: "\(i)-mor", label: "\(who) 士气 \(s.text)%", color: s.value >= 0 ? purpleColor : negativeColor))
            case "law":
                let who = parts.count >= 2 ? tagLabel(parts[1]) : ""
                let rawLaw = parts.count >= 3 ? parts[2] : ""
                let lawText = lawNames[rawLaw] ?? rawLaw
                out.append(EventEffectChip(id: "\(i)-law", label: "\(who) 推行「\(lawText)」", color: blueColor))
            default:
                continue
            }
        }
        return Array(out.prefix(6))
    }
}

/// v16.0.0 钢铁雄心级紧致零留白历史大事件弹窗：
/// 1. 使用 `ViewThatFits(in: .vertical)` 严格按内容自适应高度，彻底根治旧版 `ScrollView` 强制撑满 93% 屏幕造成的大片空洞留白；
/// 2. 顶部 0ms 瞬显 52 幅内置真实高清历史照片/名画（960×400，零千篇一律重复占位图）；
/// 3. 报头内置一键「亲手抉择 / 史实自动」切换胶囊，随时像《钢铁雄心》一样亲自决定每个历史节点的史实路线或架空分支！
struct HistoricalEventModalOverlay: View {
    let modal: HistoricalEvents.PendingModal
    let route: String
    var eventControl: String = "decide"
    var retryGeneration = 0
    @Environment(\.accessibilityReduceMotion) private var eventReduceMotion
    let onChoose: (Int) -> Void
    var onLocate: ((Int) -> Void)? = nil
    var onMinimize: ((Int?) -> Void)? = nil
    var onSwitchEventControl: ((String) -> Void)? = nil

    @AppStorage("events.expressBanner") private var expressBanner: Bool = false
    @State private var decodedImage: UIImage?
    @State private var loadingImage: Bool = false
    @State private var appeared: Bool = false
    @State private var choosing: Bool = false
    /// v38.0.1 防误触保护窗（Input Guard）：弹窗出现或连续事件切换后 0.65 秒内锁定全部选项，杜绝操作地图时还没看清就误点抉择！
    @State private var inputGuardReady: Bool = false
    @State private var guardProgress: CGFloat = 0
    @State private var guardTask: Task<Void, Never>?
    private static let inputGuardDuration: Double = 0.65

    private var projection: Bool { HistoricalEvents.isProjection(eventId: modal.id) }
    private var changedOutcome: Bool {
        isResolvedNotice && modal.chosenTitle != nil && modal.choices.first?.isHistorical == false
    }
    private var noticeHeading: String {
        HistoryNoticeText.heading(projection: projection, resolved: isResolvedNotice,
                                  sandbox: route == "sandbox", changed: changedOutcome)
    }
    private var isResolvedNotice: Bool {
        modal.resolved == true || (modal.choices.count == 1 && modal.choices[0].effectCode == "ack")
    }

    private var hasForceStats: Bool {
        (modal.actorTroops ?? 0) > 0 || (modal.targetTroops ?? 0) > 0
            || (modal.actorProvinces ?? 0) > 0 || (modal.targetProvinces ?? 0) > 0
    }

    private var illustrationFits: Bool {
        HistoricalEvents.illustrationFits(eventId: modal.id, key: modal.illustration)
    }

    private var displayImage: UIImage? {
        // v18.1.0 零主线程磁盘/图像解码：仅做 O(1) NSCache 内存查表，未命中由 .task 后台解码
        illustrationFits ? (decodedImage ?? EventScrollImageCache.cached(modal.illustration)) : nil
    }

    private func armInputGuard() {
        guardTask?.cancel()
        if ShotTour.on {
            inputGuardReady = true
            guardProgress = 1.0
            return
        }
        inputGuardReady = false
        guardProgress = 0.0
        withAnimation(.linear(duration: Self.inputGuardDuration)) {
            guardProgress = 1.0
        }
        let durationNs = UInt64(Self.inputGuardDuration * 1_000_000_000)
        guardTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.fade) {
                inputGuardReady = true
            }
        }
    }

    private func triggerChoice(_ idx: Int) {
        guard inputGuardReady, !choosing else { return }
        choosing = true
        GameFeel.shared.tap()
        onChoose(idx)
    }

    var body: some View {
        GeometryReader { geo in
            let safeW = geo.size.width
            let safeH = geo.size.height
            let isLandscape = safeW > safeH && safeW >= 540
            let cardWidth: CGFloat = isLandscape
                ? min(676, max(480, safeW - 44))
                : min(372, max(300, safeW - 28))
            let cardMaxHeight: CGFloat = isLandscape
                ? min(392, max(268, safeH - 28))
                : min(636, max(320, safeH - 64))

            ZStack {
                // v38.0.1：彻底移除半透明背景遮罩误触关窗，玩家必须看清并明确点击选项或「合卷继续」按钮！
                GiltTokens.Palette.mapScrim.opacity(appeared ? 0.48 : 0.0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())

                VStack(alignment: .leading, spacing: 0) {
                    BrassPlaybackLine(progress: guardProgress)
                        .opacity(inputGuardReady ? 0 : 1)
                        .accessibilityHidden(true)
                    if isLandscape {
                        editorialMasthead(isLandscape: true)
                        Divider2()
                        landscapeBody(maxBodyHeight: max(192, cardMaxHeight - 44))
                    } else {
                        portraitBody(maxBodyHeight: max(220, cardMaxHeight - (isResolvedNotice ? 56 : 0)))
                    }

                    // 史实号外快报底部紧致主操作栏
                    if isResolvedNotice {
                        Divider2()
                        resolvedContinueBar
                    }
                }
                .frame(width: cardWidth)
                .frame(maxHeight: cardMaxHeight)
                .background(GiltTokens.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [GiltTokens.Palette.gold.opacity(0.55), GiltTokens.Palette.hairline],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                        .allowsHitTesting(false)
                )
                .clipShape(RoundedRectangle(cornerRadius: GiltTokens.Radius.sheet, style: .continuous))
                .offset(y: appeared || eventReduceMotion ? 0 : 7)
                .opacity(appeared ? 1.0 : 0.0)
            }
            .frame(width: safeW, height: safeH)
        }
        .onAppear {
            choosing = false
            armInputGuard()
            if illustrationFits && decodedImage == nil {
                decodedImage = EventScrollImageCache.cached(modal.illustration)
            }
            withAnimation(.easeOut(duration: eventReduceMotion ? 0.10 : 0.21)) {
                appeared = true
            }
        }
        .onChange(of: retryGeneration) { _, _ in choosing = false }
        .onChange(of: modal.id) { _, _ in
            choosing = false
            armInputGuard()
            decodedImage = illustrationFits ? EventScrollImageCache.cached(modal.illustration) : nil
        }
        .onDisappear {
            guardTask?.cancel()
            guardTask = nil
        }
        .task(id: "\(modal.id)|\(modal.illustration)") {
            guard illustrationFits else {
                decodedImage = nil
                loadingImage = false
                return
            }
            if let hit = EventScrollImageCache.cached(modal.illustration) {
                decodedImage = hit
                loadingImage = false
            } else {
                loadingImage = !modal.illustration.isEmpty
                // 优先后台线程异步解码内置本地画卷（0ms 阻塞主线程！），再回落网络/热更
                let key = modal.illustration
                let local = await Task.detached(priority: .userInitiated) {
                    EventScrollImageCache.bundledSync(key)
                }.value
                guard !Task.isCancelled else { return }
                if let local {
                    decodedImage = local
                    loadingImage = false
                } else {
                    let loaded = await EventScrollImageCache.loadAsync(key)
                    guard !Task.isCancelled else { return }
                    decodedImage = loaded
                    loadingImage = false
                }
            }
            // v17.1.0 异步无感升级为服务器托管 1600px 高清历史实景真图
            if let hd = await EventScrollImageCache.loadServerHD(eventId: modal.id, illustration: modal.illustration), !Task.isCancelled {
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    withAnimation(Motion.fade) {
                        decodedImage = hd
                    }
                }
            }
        }
    }

    // MARK: - 竖屏全幅高清画卷御批布局（绝不超时 · 层次清晰）

    private var portraitContentStack: some View {
        VStack(alignment: .leading, spacing: 0) {
            bannerSection(height: isResolvedNotice ? 176 : 168, isLandscape: false)
            if !isResolvedNotice {
                HStack(spacing: 6) {
                    Circle().fill(inputGuardReady ? Theme.tealInk : Theme.gold).frame(width: 5.5, height: 5.5)
                    Text(inputGuardReady ? "推演已暂停 · 绝不超时 · 待您批阅后继续" : "防误触保护中 · 请先看清事件内容…")
                        .font(Theme.sans(10.5, weight: .medium))
                        .foregroundStyle(inputGuardReady ? Theme.ink2 : Theme.gold)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let onSwitchEventControl {
                        let isDecide = (eventControl == "decide")
                        Button {
                            GameFeel.shared.tap()
                            onSwitchEventControl(isDecide ? "historical" : "decide")
                        } label: {
                            Text(isDecide ? "亲手抉择" : (projection ? "自动推演" : "史实自动"))
                                .font(Theme.sans(10, weight: .semibold))
                                .foregroundStyle(isDecide ? Theme.tealInk : Theme.ink2)
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 2.5)
                                .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(isDecide ? Theme.goldRim : Theme.hairline, lineWidth: 0.75))
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(Theme.wash.opacity(0.55))
                .overlay(alignment: .bottom) { Divider2() }
            }
            if modal.actorName != nil || modal.focusProvince != nil {
                strategicCompareStrip
            }
            narrativeContent
            if !isResolvedNotice {
                Divider2().padding(.horizontal, 13)
                choicesStack
                    .padding(.horizontal, 13)
                    .padding(.top, 9)
                    .padding(.bottom, 13)
            }
        }
    }

    @ViewBuilder
    private func portraitBody(maxBodyHeight: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            portraitContentStack
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(.vertical, showsIndicators: true) {
                portraitContentStack
            }
            .frame(maxHeight: maxBodyHeight)
        }
    }

    // MARK: - 横屏 HOI4 双栏紧致指挥室（同样零多余留白）

    private var landscapeLeftContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            bannerSection(height: 132, isLandscape: true)
            if modal.actorName != nil || modal.focusProvince != nil {
                strategicCompareStrip
            }
            narrativeContent
        }
    }

    private var landscapeRightContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                InkIcon(glyph: .chronicle, size: 11).foregroundStyle(Theme.seal)
                Text("战局抉择（\(modal.choices.count) 项）")
                    .font(Theme.sans(11, weight: .semibold))
                    .foregroundStyle(Theme.ink2)
            }
            choicesStack
        }
        .padding(10)
    }

    @ViewBuilder
    private func landscapeBody(maxBodyHeight: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ViewThatFits(in: .vertical) {
                landscapeLeftContent.fixedSize(horizontal: false, vertical: true)
                ScrollView(.vertical, showsIndicators: true) { landscapeLeftContent }
                    .frame(maxHeight: maxBodyHeight)
            }
            .frame(maxWidth: .infinity)

            if !isResolvedNotice {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 0.8)

                ViewThatFits(in: .vertical) {
                    landscapeRightContent.fixedSize(horizontal: false, vertical: true)
                    ScrollView(.vertical, showsIndicators: true) { landscapeRightContent }
                        .frame(maxHeight: maxBodyHeight)
                }
                .frame(width: 268)
                .background(Theme.paper2.opacity(0.45))
            }
        }
    }

    // MARK: - 1. 报头 / HOI4 掌控切换顶栏

    private func editorialMasthead(isLandscape: Bool) -> some View {
        let isDecide = (eventControl == "decide")
        return HStack(spacing: 6) {
            Text(noticeHeading)
                .font(Theme.sans(10.5, weight: .bold))
                .foregroundStyle(isResolvedNotice ? Theme.onAccent : Theme.onSemanticFill)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(isResolvedNotice ? GiltTokens.Palette.mapScrim.opacity(0.84) : Theme.seal, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))

            Text(HistoryNoticeText.date(modal.dateLabel, projection: projection))
                .font(Theme.sans(11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.ink2)
                .lineLimit(1)

            Spacer(minLength: 3)

            if let onSwitchEventControl {
                Button {
                    onSwitchEventControl(isDecide ? "historical" : "decide")
                } label: {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(isDecide ? Theme.jade : Theme.ink2.opacity(0.55))
                            .frame(width: 5.5, height: 5.5)
                        Text(isDecide ? "亲手抉择" : (projection ? "自动推演" : "史实自动"))
                            .font(Theme.sans(10.5, weight: .semibold))
                            .foregroundStyle(isDecide ? Theme.tealInk : Theme.ink2)
                    }
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 4)
                    .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            }

            if let onMinimize {
                Button {
                    onMinimize(modal.focusProvince)
                } label: {
                    HStack(spacing: 3) {
                        InkIcon(glyph: modal.focusProvince != nil ? .locate : .eye, size: 10.5)
                            .foregroundStyle(Theme.tealInk)
                        Text(modal.focusProvince != nil ? "看战区" : "暂隐")
                            .font(Theme.sans(10.5, weight: .semibold))
                            .foregroundStyle(Theme.tealInk)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.75))
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            } else if let pIdx = modal.focusProvince, let onLocate {
                Button {
                    onLocate(pIdx)
                } label: {
                    HStack(spacing: 3) {
                        InkIcon(glyph: .locate, size: 10.5).foregroundStyle(Theme.tealInk)
                        Text("战区").font(Theme.sans(10.5, weight: .semibold)).foregroundStyle(Theme.tealInk)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.mark, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.75))
                    .frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            }

            if isResolvedNotice {
                Button {
                    expressBanner.toggle()
                } label: {
                    Text(expressBanner ? "快讯开" : "快讯")
                        .font(Theme.sans(10, weight: .medium))
                        .foregroundStyle(expressBanner ? Theme.tealInk : Theme.ink2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(expressBanner ? Theme.mark : Theme.wash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(expressBanner ? Theme.goldRim : Theme.hairline, lineWidth: 0.7))
                        .frame(minHeight: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.giltStandard)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, isLandscape ? 4.5 : 5)
        .background(Theme.paper2.opacity(0.95))
    }

    // MARK: - 2. 真实高清历史影像/名画横幅

    private func bannerSection(height: CGFloat, isLandscape: Bool) -> some View {
        let img = displayImage
        return ZStack(alignment: .bottomLeading) {
            if let img {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .overlay {
                        Image(uiImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                cartographicFallbackArt(height: height)
            }

            // 轻柔画框压边（中部保持通透以保留史画细节，文字可读性由下方贴身局部衬底兜底）
            LinearGradient(
                stops: [
                    .init(color: GiltTokens.Palette.mapScrim.opacity(0.34), location: 0.0),
                    .init(color: GiltTokens.Palette.mapScrim.opacity(0.04), location: 0.34),
                    .init(color: GiltTokens.Palette.mapScrim.opacity(0.14), location: 0.66),
                    .init(color: GiltTokens.Palette.mapScrim.opacity(0.42), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 3) {
                Text(modal.title)
                    .font(Theme.kai(isLandscape ? 18 : 21))
                    .foregroundStyle(Theme.onAccent)
                    .lineLimit(2)
                if !modal.headline.isEmpty {
                    Text(modal.headline)
                        .font(Theme.sans(11.5, weight: .medium))
                        .foregroundStyle(Theme.onAccent.opacity(0.88))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .background {
                // 随标题单双行与副题有无自适应的局部暗衬，上方 15pt 羽化过渡不遮画面中部
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [GiltTokens.Palette.mapScrim.opacity(0.0), GiltTokens.Palette.mapScrim.opacity(0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 15)
                    LinearGradient(
                        colors: [GiltTokens.Palette.mapScrim.opacity(0.78), GiltTokens.Palette.mapScrim.opacity(0.92)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .padding(.top, -15)
                .allowsHitTesting(false)
            }

            // 竖屏顶部悬浮松烟墨日期铭牌与看战区/暂隐键
            if !isLandscape {
                HStack(spacing: 6) {
                    Text(noticeHeading)
                        .font(Theme.sans(10.5, weight: .bold))
                        .foregroundStyle(isResolvedNotice ? Theme.onAccent : Theme.onSemanticFill)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(isResolvedNotice ? GiltTokens.Palette.mapScrim.opacity(0.84) : Theme.seal, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))

                    Text(HistoryNoticeText.date(modal.dateLabel, projection: projection))
                        .font(Theme.sans(11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(GiltTokens.Palette.mapScrim.opacity(0.78), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if let onMinimize {
                        Button {
                            onMinimize(modal.focusProvince)
                        } label: {
                            HStack(spacing: 3.5) {
                                InkIcon(glyph: modal.focusProvince != nil ? .locate : .eye, size: 10.5)
                                    .foregroundStyle(Theme.onAccent)
                                Text(modal.focusProvince != nil ? "看战区" : "暂隐")
                                    .font(Theme.sans(10.5, weight: .semibold))
                                    .foregroundStyle(Theme.onAccent)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(GiltTokens.Palette.mapScrim.opacity(0.82), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim.opacity(0.72), lineWidth: 0.75))
                        }
                        .buttonStyle(.giltStandard)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.top, 10)
                .frame(height: height, alignment: .top)
            }
        }
        .frame(height: height)
        .clipped()
    }

    private func cartographicFallbackArt(height: CGFloat) -> some View {
        let actorCol = Names.color(modal.actorColor ?? "#9E3B2B")
        let targetCol = Names.color(modal.targetColor ?? "#365678")
        return ZStack {
            LinearGradient(
                colors: [
                    GiltTokens.Palette.mapScrim.opacity(0.96),
                    GiltTokens.Palette.mapScrim.opacity(0.88),
                    GiltTokens.Palette.mapScrim
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // v18.1.0 移除高开销 .blur(radius: 22)，改用零离屏消耗的双边国色柔和线性过渡
            LinearGradient(
                colors: [actorCol.opacity(0.24), Color.clear, targetCol.opacity(0.22)],
                startPoint: .leading,
                endPoint: .trailing
            )

            ZStack {
                Circle()
                    .stroke(GiltTokens.Palette.gold.opacity(0.22), lineWidth: 1)
                    .frame(width: height * 1.15, height: height * 1.15)
                Circle()
                    .stroke(GiltTokens.Palette.gold.opacity(0.15), style: StrokeStyle(lineWidth: 0.8, dash: [4, 4]))
                    .frame(width: height * 0.76, height: height * 0.76)
                Rectangle()
                    .fill(GiltTokens.Palette.gold.opacity(0.12))
                    .frame(height: 0.75)
                Rectangle()
                    .fill(GiltTokens.Palette.gold.opacity(0.12))
                    .frame(width: 0.75)
            }
            .offset(x: 72, y: -12)

            HStack(spacing: 6) {
                InkIcon(glyph: .chronicle, size: 14)
                    .foregroundStyle(GiltTokens.Palette.onAccent.opacity(0.65))
                if loadingImage {
                    Text("拉取战史画卷…")
                        .font(Theme.sans(10.5))
                        .foregroundStyle(GiltTokens.Palette.onAccent.opacity(0.78))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, 9)
            .padding(.trailing, 12)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }

    // MARK: - 3. 实时局势与双方国力对比条

    private var strategicCompareStrip: some View {
        let actorCol = Names.color(modal.actorColor ?? "#B84A39")
        let targetCol = Names.color(modal.targetColor ?? "#4A6B8A")
        let aTroops = max(0, modal.actorTroops ?? 0)
        let tTroops = max(0, modal.targetTroops ?? 0)
        let aProv = max(0, modal.actorProvinces ?? 0)
        let tProv = max(0, modal.targetProvinces ?? 0)
        let aIC = max(0, modal.actorIC ?? 0)
        let tIC = max(0, modal.targetIC ?? 0)
        let totalPower = max(1.0, Double(aTroops + tTroops) + Double(aIC + tIC) * 180.0 + Double(aProv + tProv) * 350.0)
        let actorPower = Double(aTroops) + Double(aIC) * 180.0 + Double(aProv) * 350.0
        let actorShare = min(0.88, max(0.12, actorPower / totalPower))

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                if let actor = modal.actorName, !actor.isEmpty {
                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4.5) {
                            RoundedRectangle(cornerRadius: 1.5).fill(actorCol).frame(width: 3.5, height: 12)
                            Text(actor)
                                .font(Theme.sans(12, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                        }
                        if hasForceStats {
                            Text(forceMetricLine(troops: aTroops, prov: aProv, ic: aIC))
                                .font(Theme.sans(10))
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }

                Spacer(minLength: 4)

                if let target = modal.targetName, !target.isEmpty {
                    Text("VS")
                        .font(Theme.sans(9.5, weight: .bold))
                        .foregroundStyle(Theme.seal.opacity(0.85))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Theme.seal.opacity(0.09), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))

                    Spacer(minLength: 4)

                    VStack(alignment: .trailing, spacing: 1.5) {
                        HStack(spacing: 4.5) {
                            Text(target)
                                .font(Theme.sans(12, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            RoundedRectangle(cornerRadius: 1.5).fill(targetCol).frame(width: 3.5, height: 12)
                        }
                        if hasForceStats {
                            Text(forceMetricLine(troops: tTroops, prov: tProv, ic: tIC))
                                .font(Theme.sans(10))
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            }

            if hasForceStats, let target = modal.targetName, !target.isEmpty {
                GeometryReader { barGeo in
                    let w = max(20, barGeo.size.width)
                    HStack(spacing: 1.5) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(actorCol.opacity(0.88))
                            .frame(width: max(8, w * actorShare - 1))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(targetCol.opacity(0.84))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 3.5)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5.5)
        .background(Theme.wash.opacity(0.45))
        .overlay(alignment: .bottom) { Divider2() }
    }

    private func forceMetricLine(troops: Int, prov: Int, ic: Int) -> String {
        var segs: [String] = []
        if troops > 0 { segs.append("\(Names.wan(troops))兵") }
        if prov > 0 { segs.append("\(prov)州") }
        if ic > 0 { segs.append("工\(ic)") }
        return segs.joined(separator: "·")
    }

    // MARK: - 4. 史实叙事与已生效后果区（抉择模式去冗余，直达核心分支）

    /// A renamed or reconfigured pack keeps its own descriptions. Resolved
    /// notices use the recorded result instead of the prospective text.
    private var decisionContext: DecisionContext? {
        isResolvedNotice ? nil : DecisionContext.preview(modal)
    }

    private var narrativeContent: some View {
        let appliedChips = isResolvedNotice
            ? EventEffectChip.parse(modal.appliedEffectCode ?? "")
            : []
        return VStack(alignment: .leading, spacing: 7) {
            let context = decisionContext
            Text(context.map { $0.first + "\n" + $0.second } ?? modal.body)
                .font(Theme.sans(12.6))
                .foregroundStyle(Theme.ink.opacity(0.92))
                .lineSpacing(3.2)
                .fixedSize(horizontal: false, vertical: true)

            EventTriggerNote(reason: modal.triggerReason, recovery: modal.recoveryReason)
            if isResolvedNotice, let chosen = modal.chosenTitle, !chosen.isEmpty {
                HStack(spacing: 5.5) {
                    Text("历史走向")
                        .font(Theme.sans(10, weight: .semibold))
                        .foregroundStyle(Theme.onSemanticFill)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Theme.seal.opacity(0.88), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    Text(chosen)
                        .font(Theme.serif(12.5))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                }
            }

            // 仅在「已生效史实号外」或无多分支卡片时展示影响摘要，避免多选弹窗重复堆叠占高！
            if isResolvedNotice && ((!changedOutcome && !modal.effectSummary.isEmpty) || !appliedChips.isEmpty) {
                VStack(alignment: .leading, spacing: 5) {
                    if !changedOutcome && !modal.effectSummary.isEmpty {
                        Text(modal.effectSummary)
                            .font(Theme.sans(11.6))
                            .foregroundStyle(Theme.ink.opacity(0.86))
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !appliedChips.isEmpty {
                        effectChipsWrap(appliedChips)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wash.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.seal.opacity(0.22), lineWidth: 0.7)
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8.5)
    }

    // MARK: - 5. HOI4 抉择卡（WrapLayout 自动折行 + 零嵌套 ScrollView 吞触控 + 防双击锁）

    private static let choiceNumerals = ["壹", "贰", "叁", "肆"]

    private var choicesStack: some View {
        let context = decisionContext
        return VStack(spacing: 8) {
            ForEach(Array(modal.choices.enumerated()), id: \.offset) { idx, ch in
                let chips = EventEffectChip.parse(ch.effectCode)
                let accent: Color = Theme.tealInk
                let numeral = idx < Self.choiceNumerals.count ? Self.choiceNumerals[idx] : "\(idx + 1)"
                Button {
                    triggerChoice(idx)
                } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Text(numeral)
                            .font(Theme.kai(13))
                            .foregroundStyle(ch.isHistorical ? Theme.amberInk : Theme.onAccent)
                            .frame(width: 24, height: 24)
                            .background(ch.isHistorical ? Theme.amber : Theme.commandSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                            .padding(.top, 1)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .center, spacing: 5) {
                                Text(ch.title)
                                    .font(Theme.serif(14.5))
                                    .foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Text(HistoryNoticeText.badge(projection: projection, primary: ch.isHistorical))
                                    .font(Theme.sans(9.5, weight: .bold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(ch.isHistorical ? Theme.mark : Theme.tealWash, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                                    .fixedSize()
                            }
                            let detail = context?.consequence(effect: ch.effectCode) ?? ch.subtitle
                            if !detail.isEmpty {
                                Text(detail)
                                    .font(Theme.sans(11.6))
                                    .foregroundStyle(Theme.ink2)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !chips.isEmpty {
                                effectChipsWrap(chips)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(Theme.folioSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: GiltTokens.Radius.control, style: .continuous)
                            .stroke(ch.isHistorical ? Theme.goldRim : Theme.hairline, lineWidth: 0.9)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.giltRow)
                .disabled(choosing || !inputGuardReady)
                .opacity((choosing || !inputGuardReady) ? 0.58 : 1.0)
            }
        }
    }

    private var resolvedContinueBar: some View {
        HStack(spacing: 8) {
            if let onSwitchEventControl, eventControl != "decide" {
                Button {
                    GameFeel.shared.tap()
                    onSwitchEventControl("decide")
                } label: {
                    Text("改亲手抉择")
                        .font(Theme.sans(12, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.hairline, lineWidth: 0.7))
                }
                .buttonStyle(PressStyle())
            }
            Button {
                triggerChoice(0)
            } label: {
                HStack(spacing: 6) {
                    InkIcon(glyph: .play, size: 12)
                        .foregroundStyle(Theme.onAccent)
                    Text(inputGuardReady ? "合卷继续" : "请先阅览…")
                        .font(Theme.serif(14))
                        .foregroundStyle(Theme.onAccent)
                }
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(choosing || !inputGuardReady)
            .opacity((choosing || !inputGuardReady) ? 0.62 : 1.0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.paperLight)
    }

    @ViewBuilder
    private func effectChipsWrap(_ chips: [EventEffectChip]) -> some View {
        WrapLayout(spacing: 4) {
            ForEach(chips) { chip in
                Text(chip.label)
                    .font(Theme.sans(10, weight: .semibold))
                    .foregroundStyle(chip.color)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(chip.color.opacity(0.11), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(chip.color.opacity(0.24), lineWidth: 0.5))
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 玩家暂隐事件弹窗勘察地图期间挂在顶部的轻量「返卷批阅」条：零遮挡且一键回归抉择！
struct MinimizedHistoricalEventBanner: View {
    let modal: HistoricalEvents.PendingModal
    let onRestore: () -> Void
    var onLocate: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.tealInk)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1.5) {
                Text("待批阅：\(modal.title)")
                    .font(Theme.serif(13))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("推演已暂停 · 勘察战区后返卷批阅（绝不超时）")
                    .font(Theme.sans(10.5))
                    .foregroundStyle(Theme.ink2)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let onLocate, modal.focusProvince != nil {
                Button {
                    GameFeel.shared.tap()
                    onLocate()
                } label: {
                    InkIcon(glyph: .locate, size: 13)
                        .foregroundStyle(Theme.seal)
                        .frame(width: 32, height: 32)
                        .background(Theme.seal.opacity(0.10), in: Circle())
                }
                .buttonStyle(PressStyle())
            }
            Button {
                GameFeel.shared.tap()
                onRestore()
            } label: {
                Text("继续抉择")
                    .font(Theme.sans(11.5, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(Theme.commandSurface, in: RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.chip, style: .continuous).stroke(Theme.goldRim.opacity(0.8), lineWidth: 0.8))
            }
            .buttonStyle(.giltPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: 460)
        .background(Theme.folioSurface.opacity(0.97), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous).stroke(Theme.goldRim, lineWidth: 1.0))
        .shadow(color: Theme.shadowLift, radius: 14, y: 5)
    }
}

/// 高速看海 / 快讯模式顶部号外播报条：零暂停零卡顿展示刚发生的已生效历史大事件（绝不代选未决议的玩家抉择）。
struct HistoricalExpressBanner: View {
    let modal: HistoricalEvents.PendingModal
    let onTapOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            PaperTag(text: HistoricalEvents.isProjection(eventId: modal.id) ? "推演" : modal.dateLabel, color: Theme.seal, size: 10)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(modal.title)
                    .font(Theme.serif(13.5))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if !modal.headline.isEmpty {
                    Text(modal.headline)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button {
                onDismiss()
            } label: {
                InkIcon(glyph: .close, size: 13)
                    .foregroundStyle(Theme.ink2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.giltSubtle)
            .accessibilityLabel("关闭历史号外")
        }
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .padding(.vertical, 2)
        .background(Theme.folioSurface.opacity(0.97), in: RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: GiltTokens.Radius.note, style: .continuous).stroke(Theme.goldRim, lineWidth: 0.95))
        .shadow(color: Theme.shadowLift, radius: 12, y: 4)
        .contentShape(Rectangle())
        .onTapGesture { onTapOpen() }
    }
}
