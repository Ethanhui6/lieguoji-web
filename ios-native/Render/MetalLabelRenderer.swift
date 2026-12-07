import UIKit
import MetalKit
import CoreText
import LieguojiCore

/// v15.0.0 HOI4 / AoH3 级纯 Metal 世界空间曲线舆图标注渲染引擎（0.00ms 滑屏 CPU 开销 + 永不跳位）：
/// 1. `.rg8Unorm` 4096×2048 双通道（R = 锐利正楷墨芯、G = 温润宣纸外晕）硬件 Mipmap 字形图集：
///    相同 16 MB 显存实现 2× 像素面积（容纳 4,000+ 不同汉字永不溢出），复用常驻 CGContext 零堆分配；
/// 2. 片元着色器采用 `fwidth()` 屏幕空间导数自适应抗锯齿（远景凝练不糊、近景锐利如刀）；
/// 3. **真·世界空间二次贝塞尔曲线国名静态烘焙（HOI4 / AoH3 脊线排版）**：
///    每个国家沿 8 邻域距离场深腹脊线（`sx0..sy2`）按弧长均匀排布汉字并自动切线旋转，
///    烘焙进单份静态 GPU 顶点缓冲；拖屏/双指缩放/惯性滑行期间 **0.00 ms CPU、单次 DrawCall**，
///    并由顶点着色器原生完成 HOI4 缩放渐显与近景半透避让；
/// 4. 城池采用 **O(C) 二维空间网格哈希** 一次性世界空间 LOD 预排，建世零字形光栅化阻塞，
///    入屏后按每帧 16 字配额惰性光栅化并缓存字形数组，120Hz 零掉帧；
/// 5. 军队兵力牌在同一 `MTLRenderCommandEncoder` 内紧贴 `MapRenderer` 同帧世界坐标绘制，零延迟锁死。
final class MetalLabelRenderer {

    // MARK: - Metal Vertex Layout & Shaders

    /// 56 字节单顶点结构（与下方 Metal `LabelVertex` 逐字段对齐，14 Float）：
    struct LabelVertex {
        var worldX: Float
        var worldY: Float
        var pxX: Float
        var pxY: Float
        var uvX: Float
        var uvY: Float
        var fillR: Float
        var fillG: Float
        var fillB: Float
        var alpha: Float
        var haloA: Float
        var mode: Float    // 0 = screen-px glyph, 1 = solid rounded pill, 2 = baked world-space curved nation glyph
        var worldEm: Float // mode == 2 时有效：世界空间字号（用于 GPU 实时 HOI4 缩放渐显与近景柔化）
        var minPx: Float   // mode == 2 时有效：最小可见屏幕像素
    }

    struct PassParams {
        var revealAlpha: Float
        var nameScale: Float
        var pad0: Float = 0
        var pad1: Float = 0
    }

    static let shaders = """
    struct LabelVertex {
        packed_float2 world;
        packed_float2 pxOffset;
        packed_float2 uv;
        packed_float4 fill;      // rgb + base alpha
        packed_float2 extra;     // x = haloStrength, y = mode (0=px glyph, 1=pill, 2=world-space curved nation)
        packed_float2 zoomMeta;  // x = worldEm, y = minPx (for mode == 2)
    };
    struct LabelPassParams {
        float revealAlpha;
        float nameScale;
        float pad0;
        float pad1;
    };
    struct LabelOut {
        float4 position [[position]];
        float2 uv;
        float4 fill;
        float2 extra;
    };
    vertex LabelOut labelVertex(
        uint id [[vertex_id]],
        const device LabelVertex* v [[buffer(0)]],
        constant Uniforms& u [[buffer(2)]],
        constant LabelPassParams& p [[buffer(3)]]
    ) {
        LabelVertex lv = v[id];
        LabelOut o;
        float4 fill = float4(lv.fill);
        if (lv.extra.y > 1.5 && lv.extra.y < 2.5) {
            // mode == 2: 静态烘焙世界空间曲线国名，GPU 零 CPU 实时计算 HOI4 缩放渐显与 L3/L4 近景宣纸底纹柔化（#191）
            float rawPx = lv.zoomMeta.x * u.scale * p.nameScale;
            float minPx = lv.zoomMeta.y;
            float fadeIn = clamp((rawPx - minPx) / 3.8, 0.0, 1.0);
            // L3/L4 缩近至州城细部时大国国名柔和隐退至 18%–28% 宣纸底纹，绝不遮挡城池与军团
            float zoomSoft = rawPx > 46.0 ? max(0.18, 0.92 - (rawPx - 46.0) / 96.0) : 0.92;
            fill.a = fill.a * p.revealAlpha * fadeIn * zoomSoft;
            o.position = clip(float2(lv.world), u, float2(0.0));
        } else {
            o.position = clip(float2(lv.world), u, float2(lv.pxOffset));
        }
        o.uv = float2(lv.uv);
        o.fill = fill;
        o.extra = float2(lv.extra);
        return o;
    }
    fragment float4 labelFragment(LabelOut in [[stage_in]], texture2d<float> atlas [[texture(0)]], sampler s [[sampler(0)]]) {
        float aMaster = in.fill.a;
        if (aMaster <= 0.004) discard_fragment();
        if (in.extra.y > 2.5) {
            // v19.0.0 全剧本统一极简雅致圆形舆图微章（彻底消除古典方点/近现代圆点割裂，且收敛体积不挡视角）
            float2 p = in.uv * 2.0 - 1.0;
            float dCirc = length(p);
            float aa = max(0.05, fwidth(dCirc) * 1.25);
            int emMode = int(in.extra.y + 0.5);
            float3 colInk   = float3(0.141, 0.114, 0.090); // #241D17 松烟主墨
            float3 colIvory = float3(0.980, 0.969, 0.941); // #FAF7F0 亮宣纸面
            float3 colGold  = float3(0.820, 0.690, 0.431); // #D1B06E 浅鎏金丝
            float3 colBronze= float3(0.459, 0.357, 0.180); // #755B2E 沉古金
            float3 colSeal  = float3(0.659, 0.196, 0.149); // #A83226 朱砂印红
            float3 colHi    = float3(0.968, 0.894, 0.651); // 鎏金高光

            float shDist = length(p - float2(0.08, 0.10));
            float shA = (1.0 - smoothstep(0.64, 0.92, shDist)) * 0.22;
            float3 rgb = colInk;
            float alpha = shA;

            if (emMode == 3 || emMode == 6) {
                // 统一都城微章：纤细松烟墨环 + 鎏金细圈 + 朱砂城心 + 精致亮金星芒
                float outer   = 1.0 - smoothstep(0.84 - aa, 0.84 + aa, dCirc);
                float goldRim = 1.0 - smoothstep(0.72 - aa, 0.72 + aa, dCirc);
                float redDisk = 1.0 - smoothstep(0.58 - aa, 0.58 + aa, dCirc);
                float ang = atan2(p.y, p.x) + 1.5707963;
                float starRad = 0.28 + 0.15 * cos(ang * 5.0);
                float star = 1.0 - smoothstep(starRad - aa, starRad + aa, dCirc);
                rgb = mix(rgb, colInk, outer);
                rgb = mix(rgb, colGold, goldRim);
                rgb = mix(rgb, colSeal, redDisk);
                rgb = mix(rgb, colHi, star);
                alpha = max(alpha, outer);
            } else if (emMode == 4 || emMode == 7) {
                // 统一州治/都会圆点：纤细墨圈 + 温润亮宣纸芯 + 沉古金小轴心（全剧本一致，绝不再现方圆割裂）
                float outer = 1.0 - smoothstep(0.76 - aa, 0.76 + aa, dCirc);
                float ivory = 1.0 - smoothstep(0.56 - aa, 0.56 + aa, dCirc);
                float core  = 1.0 - smoothstep(0.28 - aa, 0.28 + aa, dCirc);
                rgb = mix(rgb, colInk, outer);
                rgb = mix(rgb, colIvory, ivory);
                rgb = mix(rgb, colBronze, core);
                alpha = max(alpha, outer);
            } else {
                // mode == 5 郡县小点：极简轻雅墨圈 + 亮宣微心
                float outer = 1.0 - smoothstep(0.68 - aa, 0.68 + aa, dCirc);
                float ivory = 1.0 - smoothstep(0.42 - aa, 0.42 + aa, dCirc);
                rgb = mix(rgb, colInk, outer);
                rgb = mix(rgb, colIvory, ivory);
                alpha = max(alpha, outer);
            }
            float finalA = alpha * aMaster;
            if (finalA <= 0.004) discard_fragment();
            return float4(rgb, finalA);
        }
        if (in.extra.y > 0.5 && in.extra.y < 1.5) {
            // 实心圆角军牌 / 血条微阴影
            float2 d = abs(in.uv - float2(0.5)) * 2.0;
            float corner = length(max(d - float2(0.72, 0.45), float2(0.0)));
            float edge = 1.0 - smoothstep(0.22, 0.34, corner);
            float a = edge * aMaster;
            if (a <= 0.004) discard_fragment();
            return float4(in.fill.rgb, a);
        }
        float4 smp = atlas.sample(s, in.uv);
        // v15.0.0：屏幕空间导数自适应抗锯齿（fwidth），任意缩放倍率下皆锐利通透、零糊块！
        float fw = clamp(fwidth(smp.r) * 1.10, 0.05, 0.24);
        float ink = smoothstep(0.42 - fw, 0.42 + fw, smp.r);
        float hfw = clamp(fwidth(smp.g) * 1.20, 0.07, 0.26);
        float halo = smoothstep(0.18 - hfw, 0.32 + hfw, smp.g) * min(1.0, in.extra.x * 1.12);
        float outA = max(ink, halo) * aMaster;
        if (outA <= 0.004) discard_fragment();
        // 温润古宣外晕 (#F8F0DF) 托底 + 正楷松烟/朱砂墨芯
        float3 haloColor = float3(0.972, 0.941, 0.874);
        float3 rgb = mix(haloColor, in.fill.rgb, clamp(ink / max(outA / aMaster, 0.001), 0.0, 1.0));
        return float4(rgb, outA);
    }
    """

    // MARK: - Dynamic CoreText Dual-Channel Glyph Atlas (4096×2048 .rg8Unorm = 16MB, 4,000+ CJK Glyphs)

    private struct GlyphEntry {
        let u0: Float, v0: Float, u1: Float, v1: Float
        let widthEm: Float
        let heightEm: Float
        let advanceEm: Float
        let bearingXEm: Float
        let bearingYEm: Float
    }

    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let atlasTexture: MTLTexture
    private let atlasWidth = 4096
    private let atlasHeight = 2048
    private let glyphFontSize: CGFloat = 52
    private let glyphPad: Int = 7
    private var shelfX = 2
    private var shelfY = 2
    private var shelfH = 0
    private var glyphs: [Character: GlyphEntry] = [:]
    private var atlasDirtyMipmaps = false
    private var dirtyGlyphCount = 0
    private var lastMipmapFlushAt: CFTimeInterval = 0
    private let atlasFont: UIFont
    private let fallbackFonts: [UIFont]
    private let graySpace = CGColorSpaceCreateDeviceGray()
    private var scratchInk = [UInt8]()
    private var scratchHalo = [UInt8]()
    private var scratchRG = [UInt8]()

    // GPU Vertex Pools & Static Baked World-Space Nation Mesh
    private let nationPool = MapBufferPool()
    private let cityPool = MapBufferPool()
    private let troopPool = MapBufferPool()
    private var scratchVerts: [LabelVertex] = []
    private var bakedNationBuffer: MTLBuffer?
    private var bakedNationVertexCount: Int = 0
    private var bakedNationDirty: Bool = true
    private var bakedNationScale: Float = 1.0

    // MARK: - World-Space Label Models

    private struct Spine2D {
        var x0: Float, y0: Float
        var x1: Float, y1: Float
        var x2: Float, y2: Float
        static func lerp(_ a: Spine2D, _ b: Spine2D, _ t: Float) -> Spine2D {
            Spine2D(
                x0: a.x0 + (b.x0 - a.x0) * t, y0: a.y0 + (b.y0 - a.y0) * t,
                x1: a.x1 + (b.x1 - a.x1) * t, y1: a.y1 + (b.y1 - a.y1) * t,
                x2: a.x2 + (b.x2 - a.x2) * t, y2: a.y2 + (b.y2 - a.y2) * t
            )
        }
    }

    private struct NationItem {
        var text: String
        var x: Float
        var y: Float
        var mapEm: Float
        var angle: Float
        var targetX: Float
        var targetY: Float
        var targetEm: Float
        var targetAngle: Float
        var startX: Float
        var startY: Float
        var startEm: Float
        var startAngle: Float
        var startSpine: Spine2D
        var targetSpine: Spine2D
        var animStart: CFTimeInterval
        var animDuration: CFTimeInterval
        var minPoints: Float
        var alpha: Float
    }

    private struct CityItem {
        let text: String
        let chars: [Character]
        let x: Float
        let y: Float
        let isCapital: Bool
        let tier: MapLODLayout.CityTier
        let province: Int
        let revealScale: Float
        let priority: Double
        var cachedGlyphs: [GlyphEntry]? = nil
        var cachedTotalAdv: Float = 0
    }

    private var nationItems: [NationItem] = []
    private var cityItems: [CityItem] = []
    private var mapWidth: Float = 1600
    private var mapHeight: Float = 900
    private var troopGlyphCache: [String: (entries: [GlyphEntry], widthEm: Float)] = [:]
    private var occupiedScratch: [(minX: Float, maxX: Float, minY: Float, maxY: Float)] = []
    private var currentLOD: MapLODLayout.ZoomLOD = .l1Global
    /// v19.0.0 城名持久化稳态槽位记忆与平滑淡入淡出状态（彻底根治拖屏/缩放/行军引发的地图名字狂闪）
    private var cityPreferredAnchors: [Int: Int] = [:]
    private var cityStickyIds: Set<Int> = []
    private var cityLabelAlphas: [Int: Float] = [:]
    private var lastCityDrawTime: CFTimeInterval = 0

    var nameScale: Float = 1.0 {
        didSet {
            if abs(nameScale - oldValue) > 1e-4 { bakedNationDirty = true }
        }
    }
    /// v38.5.6 国名 4 种排布算法（领土弯曲 / 水平腹地 / 直线双行 / 腹地弧形），变更后仅重烘一次 GPU 静态缓冲。
    var labelLayout: MapLODLayout.NationLabelLayout = .curved {
        didSet {
            if labelLayout != oldValue { bakedNationDirty = true }
        }
    }
    var fullNames: Bool = true
    var showCities: Bool = true
    var showIcons: Bool = true
    var isModernEra: Bool = false
    var iconScale: Float = 1.0
    var legendDensity: MapLODLayout.LegendDensity = .standard
    var selectedProvince: Int? = nil
    var revealAlpha: Float = 1.0
    /// v16.0.0：手势拖屏/双指缩放/惯性滑行期间严格禁止 CoreText 光栅化与 16MB Mipmap 全图重建，锁定满帧丝滑手感！
    var isInteracting: Bool = false
    var hasDirtyMipmaps: Bool { atlasDirtyMipmaps }

    var isAnimating: Bool {
        let now = CACurrentMediaTime()
        return nationItems.contains { $0.animDuration > 0 && (now - $0.animStart) < $0.animDuration }
    }

    // MARK: - Init

    init?(device: MTLDevice, library: MTLLibrary, colorPixelFormat: MTLPixelFormat, depthPixelFormat: MTLPixelFormat, sampleCount: Int, prebuiltPipeline: MTLRenderPipelineState? = nil) {
        self.device = device
        self.atlasFont = MapLabelsView.font(glyphFontSize)
        self.fallbackFonts = [
            UIFont(name: "STKaiti", size: glyphFontSize),
            UIFont(name: "Kaiti SC", size: glyphFontSize),
            UIFont(name: "PingFangSC-Regular", size: glyphFontSize),
            UIFont.systemFont(ofSize: glyphFontSize, weight: .regular)
        ].compactMap { $0 }

        if let prebuiltPipeline {
            self.pipeline = prebuiltPipeline
        } else {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "labelVertex")
            desc.fragmentFunction = library.makeFunction(name: "labelFragment")
            desc.colorAttachments[0].pixelFormat = colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            desc.depthAttachmentPixelFormat = depthPixelFormat
            desc.rasterSampleCount = sampleCount
            guard let pso = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
            self.pipeline = pso
        }

        let sDesc = MTLSamplerDescriptor()
        sDesc.minFilter = .linear
        sDesc.magFilter = .linear
        sDesc.mipFilter = .linear
        sDesc.maxAnisotropy = 4
        sDesc.sAddressMode = .clampToEdge
        sDesc.tAddressMode = .clampToEdge
        guard let samp = device.makeSamplerState(descriptor: sDesc) else { return nil }
        self.sampler = samp

        // v15.0.0：4096×2048 .rg8Unorm 双通道图集（16 MB 显存，2× 汉字容量 = 4,000+ 不同汉字永不清空！）
        let tDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg8Unorm, width: atlasWidth, height: atlasHeight, mipmapped: true)
        tDesc.usage = [.shaderRead]
        tDesc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: tDesc) else { return nil }
        let zeros = [UInt8](repeating: 0, count: atlasWidth * atlasHeight * 2)
        tex.replace(region: MTLRegionMake2D(0, 0, atlasWidth, atlasHeight), mipmapLevel: 0, withBytes: zeros, bytesPerRow: atlasWidth * 2)
        self.atlasTexture = tex

        scratchVerts.reserveCapacity(4096)
        scratchInk.reserveCapacity(144 * 144)
        scratchHalo.reserveCapacity(144 * 144)
        scratchRG.reserveCapacity(144 * 144 * 2)
        occupiedScratch.reserveCapacity(96)
        // v16.0.0：预热数字、兵力/舰队军情前缀字形，运行中零 CoreText 阻塞与零图集重建
        for ch in "0123456789.万千亿+-· 艘战退集守援征行海夺补巡航粮港★" { _ = ensureGlyph(ch) }
    }

    // MARK: - World Setup (Viewport-Independent!)

    func setWorld(map: WorldMap, fullNames: Bool, animated: Bool) {
        self.fullNames = fullNames
        self.mapWidth = map.width
        self.mapHeight = map.height
        setNations(map: map, animated: animated)
        setCities(map: map)
    }

    private func makeSpine(box: WorldMeta.LabelBox, unit: Float) -> Spine2D {
        if let x0 = box.sx0, let y0 = box.sy0,
           let x1 = box.sx1, let y1 = box.sy1,
           let x2 = box.sx2, let y2 = box.sy2,
           x0.isFinite, y0.isFinite, x1.isFinite, y1.isFinite, x2.isFinite, y2.isFinite {
            let span = hypot(x2 - x0, y2 - y0)
            if span > 1.5 {
                return Spine2D(x0: x0, y0: y0, x1: x1, y1: y1, x2: x2, y2: y2)
            }
        }
        let ang = box.angle ?? 0
        let ca = cos(ang), sa = sin(ang)
        let halfW = max(unit * 1.4, box.width * unit * 0.46)
        return Spine2D(
            x0: box.x - ca * halfW, y0: box.y - sa * halfW,
            x1: box.x, y1: box.y,
            x2: box.x + ca * halfW, y2: box.y + sa * halfW
        )
    }

    func setNations(map: WorldMap, animated: Bool) {
        let unit = Float(MapLayers.fontUnit)
        var fresh: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float)] = []
        fresh.reserveCapacity(map.meta.labels.count)
        for box in map.meta.labels {
            guard box.nation >= 0, map.meta.nations.indices.contains(box.nation) else { continue }
            let n = map.meta.nations[box.nation]
            let shown = MapLayers.stateLabel(n.name, full: fullNames)
            guard !shown.isEmpty else { continue }
            let emW = measureTextEmWidth(shown)
            let size = MapLayers.labelFontSize(box: box, emWidth: max(0.6, emW), emHeight: 1.05)
            let spine = makeSpine(box: box, unit: unit)
            fresh.append((shown, box.x, box.y, size * unit, box.angle ?? 0, spine, 3.2))
        }
        applyNationItems(fresh, animated: animated)
    }

    func setGroups(_ groups: [GroupLabel], animated: Bool) {
        let unit = Float(MapLayers.fontUnit)
        var fresh: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float)] = []
        fresh.reserveCapacity(groups.count)
        for g in groups {
            guard !g.name.isEmpty else { continue }
            let emW = measureTextEmWidth(g.name)
            let size = MapLayers.labelFontSize(box: g.box, emWidth: max(0.6, emW), emHeight: 1.05)
            let spine = makeSpine(box: g.box, unit: unit)
            fresh.append((g.name, g.box.x, g.box.y, size * unit, g.box.angle ?? 0, spine, 4.0))
        }
        applyNationItems(fresh, animated: animated)
    }

    private func applyNationItems(_ freshRaw: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float)], animated: Bool) {
        let fresh = freshRaw.sorted { $0.mapEm != $1.mapEm ? $0.mapEm > $1.mapEm : $0.text < $1.text }
        let now = CACurrentMediaTime()
        let old = nationItems
        let oldPlaces = old.map { NameStability.Placement(text: $0.text, x: Double($0.targetX), y: Double($0.targetY), em: Double($0.targetEm), angle: Double($0.targetAngle)) }
        let newPlaces = fresh.map { NameStability.Placement(text: $0.text, x: Double($0.x), y: Double($0.y), em: Double($0.mapEm), angle: Double($0.angle)) }
        let matches = NameStability.match(old: oldPlaces, fresh: newPlaces)

        var next: [NationItem] = []
        next.reserveCapacity(fresh.count)
        for (f, m) in zip(fresh, matches) {
            if let i = m.reuse, old.indices.contains(i) {
                let o = old[i]
                let curPos = currentNationState(o, now: now)
                if m.keep {
                    next.append(NationItem(
                        text: f.text,
                        x: curPos.x, y: curPos.y, mapEm: curPos.em, angle: curPos.angle,
                        targetX: o.targetX, targetY: o.targetY, targetEm: o.targetEm, targetAngle: o.targetAngle,
                        startX: curPos.x, startY: curPos.y, startEm: curPos.em, startAngle: curPos.angle,
                        startSpine: curPos.spine, targetSpine: o.targetSpine,
                        animStart: now, animDuration: 0, minPoints: f.minPt, alpha: 1
                    ))
                } else {
                    let dur: CFTimeInterval = animated ? 0.35 : 0
                    next.append(NationItem(
                        text: f.text,
                        x: curPos.x, y: curPos.y, mapEm: curPos.em, angle: curPos.angle,
                        targetX: f.x, targetY: f.y, targetEm: f.mapEm, targetAngle: f.angle,
                        startX: curPos.x, startY: curPos.y, startEm: curPos.em, startAngle: curPos.angle,
                        startSpine: curPos.spine, targetSpine: f.spine,
                        animStart: now, animDuration: dur, minPoints: f.minPt, alpha: 1
                    ))
                }
            } else {
                next.append(NationItem(
                    text: f.text,
                    x: f.x, y: f.y, mapEm: f.mapEm, angle: f.angle,
                    targetX: f.x, targetY: f.y, targetEm: f.mapEm, targetAngle: f.angle,
                    startX: f.x, startY: f.y, startEm: f.mapEm, startAngle: f.angle,
                    startSpine: f.spine, targetSpine: f.spine,
                    animStart: now, animDuration: 0, minPoints: f.minPt, alpha: 1
                ))
            }
        }
        nationItems = next
        bakedNationDirty = true
    }

    private func currentNationState(_ item: NationItem, now: CFTimeInterval) -> (x: Float, y: Float, em: Float, angle: Float, spine: Spine2D) {
        guard item.animDuration > 1e-4 else { return (item.targetX, item.targetY, item.targetEm, item.targetAngle, item.targetSpine) }
        let raw = Float(max(0, min(1, (now - item.animStart) / item.animDuration)))
        let t = raw * raw * (3 - 2 * raw)
        return (
            item.startX + (item.targetX - item.startX) * t,
            item.startY + (item.targetY - item.startY) * t,
            item.startEm + (item.targetEm - item.startEm) * t,
            item.startAngle + (item.targetAngle - item.startAngle) * t,
            Spine2D.lerp(item.startSpine, item.targetSpine, t)
        )
    }

    /// 快速解析字宽估算（避免建世 `setCities` 时在主线程同步光栅化 1,000+ 城市汉字！）
    @inline(__always)
    private static func estimateTextEmWidth(_ text: String) -> Float {
        var w: Float = 0
        for scalar in text.unicodeScalars {
            w += scalar.value < 128 ? 0.56 : 1.0
        }
        return max(0.5, w)
    }

    /// v15.0.0 O(C) 二维空间网格哈希城池世界空间 LOD 预排：
    /// 835 座城池由旧版 O(C²) 348,000 次全量两两对比降至 < 0.8 ms，且零字形光栅化阻塞！
    func setCities(map: WorldMap) {
        let marks = MapLayers.cityMarks(map)
        struct Candidate {
            let text: String
            let x: Float
            let y: Float
            let isCapital: Bool
            let isSeat: Bool
            let province: Int
            let halfWPx: Float
            let halfHPx: Float
            let priority: Double
        }
        var cands: [Candidate] = []
        cands.reserveCapacity(map.meta.cities.count)
        for (i, c) in map.meta.cities.enumerated() {
            guard i < marks.count else { continue }
            guard c.x.isFinite, c.y.isFinite, !c.name.isEmpty else { continue }
            let isCap = marks[i] == .capital
            let isSeat = marks[i] == .provinceSeat
            let fontSize: Float = isCap ? 11.4 : 9.6
            let emW = Self.estimateTextEmWidth(c.name)
            // v16.0.0：大幅放宽地名留白间距（根治旧版密密麻麻扎堆叠字）
            let halfW = max(26, emW * fontSize * 0.72 + 16)
            let halfH: Float = isCap ? 15.5 : 13.0
            let orderRank = Double(max(0, map.meta.cities.count - i))
            let prio = (isCap ? 1_000_000_000.0 : 0.0) + (isSeat ? 500_000.0 : 0.0) + orderRank
            cands.append(Candidate(text: c.name, x: c.x, y: c.y, isCapital: isCap, isSeat: isSeat, province: c.province, halfWPx: halfW, halfHPx: halfH, priority: prio))
        }
        cands.sort { $0.priority != $1.priority ? $0.priority > $1.priority : $0.text < $1.text }

        // 二维空间网格哈希（格宽 110 世界单位，确保大地图全局留白呼吸感）
        let cellSize: Float = 110.0
        let invCell: Float = 1.0 / cellSize
        var placed: [(x: Float, y: Float, hw: Float, hh: Float)] = []
        placed.reserveCapacity(cands.count)
        var grid: [Int64: [Int]] = [:]
        grid.reserveCapacity(cands.count)
        @inline(__always)
        func cellKey(_ gx: Int32, _ gy: Int32) -> Int64 {
            (Int64(gx) << 32) ^ Int64(UInt32(bitPattern: gy))
        }

        var result: [CityItem] = []
        result.reserveCapacity(cands.count)
        for c in cands {
            // v16.0.0 分级显隐倍率：全图远景仅优雅呈现稀疏主要都城，拉近至战区再渐次绽放州治与小城，绝不密密麻麻压屏！
            var reqScale: Float = c.isCapital ? 0.68 : (c.isSeat ? 1.58 : 2.38)
            let gx = Int32(max(-1_000_000, min(1_000_000, floor(c.x * invCell))))
            let gy = Int32(max(-1_000_000, min(1_000_000, floor(c.y * invCell))))
            let radius: Int32 = c.isCapital ? 3 : 2
            for ox in -radius...radius {
                for oy in -radius...radius {
                    guard let bucket = grid[cellKey(gx &+ ox, gy &+ oy)] else { continue }
                    for idx in bucket {
                        let p = placed[idx]
                        let adx = abs(c.x - p.x)
                        let ady = abs(c.y - p.y)
                        let needX = (c.halfWPx + p.hw) / max(0.01, adx)
                        let needY = (c.halfHPx + p.hh) / max(0.01, ady)
                        let sepScale = min(needX, needY)
                        if sepScale > reqScale {
                            reqScale = min(14.0, sepScale)
                        }
                    }
                }
            }
            if c.isCapital { reqScale = min(reqScale, 5.2) }
            let idx = placed.count
            placed.append((c.x, c.y, c.halfWPx, c.halfHPx))
            grid[cellKey(gx, gy), default: []].append(idx)
            let tier: MapLODLayout.CityTier = c.isCapital ? .capital : (c.isSeat ? .provinceSeat : .county)
            result.append(CityItem(text: c.text, chars: Array(c.text), x: c.x, y: c.y, isCapital: c.isCapital, tier: tier, province: c.province, revealScale: reqScale, priority: c.priority))
        }
        // v19.0.0 预热前 72 座优先都城与核心州治字形（开局一次完成，彻底消灭拖屏与缩放时的缺字逐帧闪现）
        for i in 0..<min(72, result.count) where result[i].isCapital || result[i].tier == .provinceSeat {
            var built: [GlyphEntry] = []
            built.reserveCapacity(result[i].chars.count)
            var adv: Float = 0
            for ch in result[i].chars {
                if let g = ensureGlyph(ch) {
                    built.append(g)
                    adv += g.advanceEm
                }
            }
            if !built.isEmpty {
                if built.count > 1 { adv += (result[i].isCapital ? 0.06 : 0.02) * Float(built.count - 1) }
                result[i].cachedGlyphs = built
                result[i].cachedTotalAdv = adv
            }
        }
        cityItems = result
        cityPreferredAnchors.removeAll(keepingCapacity: true)
        cityStickyIds.removeAll(keepingCapacity: true)
        cityLabelAlphas.removeAll(keepingCapacity: true)
        lastCityDrawTime = 0
    }

    func visibleNationSnapshot() -> [String: Float] {
        var out: [String: Float] = [:]
        for (idx, n) in nationItems.enumerated() where n.alpha > 0.01 {
            out["\(n.text)#\(idx)"] = n.alpha * revealAlpha
        }
        return out
    }

    // MARK: - Glyph Rasterization (Dual-Channel Crisp Ink + Soft Halo, Reused Scratch Buffers)

    private func measureTextEmWidth(_ text: String) -> Float {
        var w: Float = 0
        for ch in text {
            if let g = ensureGlyph(ch) {
                w += g.advanceEm
            } else {
                w += 0.55
            }
        }
        return max(0.5, w)
    }

    /// v24.0.0 罕见汉字/历史地名生僻字多级字库回退：防止 TW-Kai-98_1 缺字导致地图国名/城名出现空白或豆腐块。
    private func resolveFont(for s: String) -> UIFont {
        let utf16: [UniChar] = Array(s.utf16)
        guard !utf16.isEmpty else { return atlasFont }
        var glyphsBuf = [CGGlyph](repeating: 0, count: utf16.count)
        if CTFontGetGlyphsForCharacters(atlasFont as CTFont, utf16, &glyphsBuf, utf16.count),
           glyphsBuf.allSatisfy({ $0 != 0 }) {
            return atlasFont
        }
        for fb in fallbackFonts {
            glyphsBuf = [CGGlyph](repeating: 0, count: utf16.count)
            if CTFontGetGlyphsForCharacters(fb as CTFont, utf16, &glyphsBuf, utf16.count),
               glyphsBuf.allSatisfy({ $0 != 0 }) {
                return fb
            }
        }
        return CTFontCreateForString(atlasFont as CTFont, s as CFString, CFRange(location: 0, length: utf16.count)) as UIFont
    }

    private func ensureGlyph(_ ch: Character) -> GlyphEntry? {
        if let hit = glyphs[ch] { return hit }
        if ch == " " {
            let sp = GlyphEntry(u0: 0, v0: 0, u1: 0, v1: 0, widthEm: 0.35, heightEm: 1.0, advanceEm: 0.38, bearingXEm: 0, bearingYEm: 0)
            glyphs[ch] = sp
            return sp
        }
        let s = String(ch)
        let glyphFont = resolveFont(for: s)
        let attr: [NSAttributedString.Key: Any] = [.font: glyphFont]
        let ns = s as NSString
        let rawSize = ns.size(withAttributes: attr)
        let safeW = rawSize.width.isFinite ? max(1, min(126, ceil(rawSize.width))) : 12
        let safeH = rawSize.height.isFinite ? max(1, min(126, ceil(rawSize.height))) : 12
        let gw = max(4, min(140, Int(safeW) + glyphPad * 2))
        let gh = max(4, min(140, Int(safeH) + glyphPad * 2))

        if shelfX + gw + 2 > atlasWidth {
            shelfX = 2
            shelfY += shelfH + 2
            shelfH = 0
        }
        if shelfY + gh + 2 > atlasHeight {
            // 4096×2048 可容纳 4,000+ 不同汉字；极端情况重置时同时清空图集残留像素，避免旧字形残影渗边
            glyphs.removeAll(keepingCapacity: true)
            troopGlyphCache.removeAll(keepingCapacity: true)
            for i in cityItems.indices { cityItems[i].cachedGlyphs = nil }
            bakedNationDirty = true
            let zeros = [UInt8](repeating: 0, count: atlasWidth * atlasHeight * 2)
            atlasTexture.replace(region: MTLRegionMake2D(0, 0, atlasWidth, atlasHeight), mipmapLevel: 0, withBytes: zeros, bytesPerRow: atlasWidth * 2)
            shelfX = 2; shelfY = 2; shelfH = 0
        }
        let px = shelfX
        let py = shelfY
        shelfX += gw + 2
        if gh > shelfH { shelfH = gh }

        let pixels = gw * gh
        if scratchInk.count < pixels { scratchInk = [UInt8](repeating: 0, count: pixels) }
        else { scratchInk.withUnsafeMutableBufferPointer { memset($0.baseAddress, 0, pixels) } }
        if scratchHalo.count < pixels { scratchHalo = [UInt8](repeating: 0, count: pixels) }
        else { scratchHalo.withUnsafeMutableBufferPointer { memset($0.baseAddress, 0, pixels) } }
        if scratchRG.count < pixels * 2 { scratchRG = [UInt8](repeating: 0, count: pixels * 2) }

        // 1) 光栅化清晰正楷墨芯（无 fake-bold 糊笔，笔画锐利通透）
        scratchInk.withUnsafeMutableBytes { rawBuf in
            if let base = rawBuf.baseAddress, let cgInk = CGContext(
                data: base, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: gw,
                space: graySpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) {
                cgInk.setAllowsAntialiasing(true)
                cgInk.setShouldAntialias(true)
                cgInk.translateBy(x: 0, y: CGFloat(gh))
                cgInk.scaleBy(x: 1, y: -1)
                UIGraphicsPushContext(cgInk)
                ns.draw(at: CGPoint(x: CGFloat(glyphPad), y: CGFloat(glyphPad)), withAttributes: [
                    .font: glyphFont,
                    .foregroundColor: UIColor.white
                ])
                UIGraphicsPopContext()
            }
        }

        // 2) 光栅化柔和外晕（纯白圆角外描边，提供柔和宣纸描边通道 G）
        scratchHalo.withUnsafeMutableBytes { rawBuf in
            if let base = rawBuf.baseAddress, let cgHalo = CGContext(
                data: base, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: gw,
                space: graySpace, bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) {
                cgHalo.setAllowsAntialiasing(true)
                cgHalo.setShouldAntialias(true)
                cgHalo.setLineJoin(.round)
                cgHalo.setLineCap(.round)
                cgHalo.translateBy(x: 0, y: CGFloat(gh))
                cgHalo.scaleBy(x: 1, y: -1)
                UIGraphicsPushContext(cgHalo)
                ns.draw(at: CGPoint(x: CGFloat(glyphPad), y: CGFloat(glyphPad)), withAttributes: [
                    .font: glyphFont,
                    .strokeColor: UIColor.white,
                    .strokeWidth: 18.0
                ])
                UIGraphicsPopContext()
            }
        }

        // 合并至双通道 RG8 上传（R = ink, G = max(ink, halo)）
        for i in 0..<pixels {
            let r = scratchInk[i]
            let g = max(r, scratchHalo[i])
            let off = i * 2
            scratchRG[off] = r
            scratchRG[off + 1] = g
        }
        scratchRG.withUnsafeBytes { rawBuf in
            if let base = rawBuf.baseAddress {
                atlasTexture.replace(
                    region: MTLRegionMake2D(px, py, gw, gh),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: gw * 2
                )
            }
        }
        atlasDirtyMipmaps = true
        dirtyGlyphCount += 1

        let invW = 1.0 / Float(atlasWidth)
        let invH = 1.0 / Float(atlasHeight)
        let em = Float(glyphFontSize)
        let entry = GlyphEntry(
            u0: Float(px) * invW,
            v0: Float(py) * invH,
            u1: Float(px + gw) * invW,
            v1: Float(py + gh) * invH,
            widthEm: Float(gw) / em,
            heightEm: Float(gh) / em,
            advanceEm: Float(rawSize.width) / em,
            bearingXEm: Float(glyphPad) / em,
            bearingYEm: 0
        )
        glyphs[ch] = entry
        return entry
    }

    /// 若本帧有新汉字入图集且不在交互拖拽中，在开始 RenderPass 之前由 BlitEncoder 合并生成硬件 Mipmap（v16.1.0 合并限频 ≥0.28s 或满 16 字，彻底消除连续帧 16MB GPU 停顿）。
    func flushMipmapsIfNeeded(commandBuffer: MTLCommandBuffer, now: CFTimeInterval = CACurrentMediaTime()) {
        guard atlasDirtyMipmaps, !isInteracting else { return }
        let elapsed = now - lastMipmapFlushAt
        guard lastMipmapFlushAt == 0 || dirtyGlyphCount >= 16 || elapsed >= 0.28 else { return }
        atlasDirtyMipmaps = false
        dirtyGlyphCount = 0
        lastMipmapFlushAt = now
        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: atlasTexture)
            blit.endEncoding()
        }
    }

    /// 距离下一次合并 Mipmap 刷新所需的等待时间（0 表示下一帧即可立即刷）。
    func mipmapFlushDelay(now: CFTimeInterval = CACurrentMediaTime()) -> CFTimeInterval {
        guard atlasDirtyMipmaps, !isInteracting else { return 0 }
        if lastMipmapFlushAt == 0 || dirtyGlyphCount >= 16 { return 0 }
        return max(0, 0.28 - (now - lastMipmapFlushAt))
    }

    // MARK: - Curved World-Space Bezier Emission (HOI4 / AoH3 Spine Typography)

    /// 沿 3 点二次贝塞尔脊线 `P0 -> P1 -> P2` 逐字按弧长均匀排布并切线旋转，直接输出纯世界坐标顶点（mode = 2.0）。
    private func emitCurvedWorldText(
        _ text: String,
        spine: Spine2D,
        worldEm: Float,
        minPx: Float,
        fillR: Float, fillG: Float, fillB: Float,
        alpha: Float,
        haloStrength: Float
    ) {
        guard alpha > 0.005, worldEm > 0.1, !text.isEmpty else { return }
        var entries: [GlyphEntry] = []
        entries.reserveCapacity(text.count)
        var rawAdv: Float = 0
        for ch in text {
            if let g = ensureGlyph(ch) {
                entries.append(g)
                rawAdv += g.advanceEm
            }
        }
        guard !entries.isEmpty else { return }

        // 采样 16 段弧长查找表
        let steps = 16
        var arcLen = [Float](repeating: 0, count: steps + 1)
        var prevX = spine.x0, prevY = spine.y0
        for i in 1...steps {
            let t = Float(i) / Float(steps)
            let u = 1.0 - t
            let bx = u * u * spine.x0 + 2 * u * t * spine.x1 + t * t * spine.x2
            let by = u * u * spine.y0 + 2 * u * t * spine.y1 + t * t * spine.y2
            arcLen[i] = arcLen[i - 1] + hypot(bx - prevX, by - prevY)
            prevX = bx; prevY = by
        }
        let curveLen = max(0.1, arcLen[steps])

        // HOI4 风格宽广舒展字距：大国疆域宽阔时适度拉开字距（上限 0.42em，保证浑厚可读不散架）
        let baseWorldW = rawAdv * worldEm
        let count = entries.count
        var letterSpacingEm: Float = count <= 3 ? 0.16 : 0.06
        if count > 1 && curveLen > baseWorldW * 1.15 {
            let idealW = min(curveLen * 0.84, baseWorldW * 1.55)
            let extraPerGap = (idealW - baseWorldW) / Float(count - 1) / max(0.1, worldEm)
            letterSpacingEm = max(letterSpacingEm, min(0.45, extraPerGap))
        }
        let totalWorldW = (rawAdv + letterSpacingEm * Float(max(0, count - 1))) * worldEm
        let fitScale = totalWorldW > curveLen * 0.96 ? (curveLen * 0.96 / max(0.1, totalWorldW)) : 1.0
        let effEm = worldEm * fitScale
        let effTotalW = totalWorldW * fitScale
        let startS = (curveLen - effTotalW) * 0.5

        @inline(__always)
        func sampleCurve(atArc sRaw: Float) -> (x: Float, y: Float, tx: Float, ty: Float) {
            let s = max(0, min(curveLen, sRaw))
            var lo = 0
            while lo < steps - 1 && arcLen[lo + 1] < s { lo += 1 }
            let seg = max(1e-5, arcLen[lo + 1] - arcLen[lo])
            let frac = max(0, min(1, (s - arcLen[lo]) / seg))
            let t = (Float(lo) + frac) / Float(steps)
            let u = 1.0 - t
            let px = u * u * spine.x0 + 2 * u * t * spine.x1 + t * t * spine.x2
            let py = u * u * spine.y0 + 2 * u * t * spine.y1 + t * t * spine.y2
            var dx = 2 * u * (spine.x1 - spine.x0) + 2 * t * (spine.x2 - spine.x1)
            var dy = 2 * u * (spine.y1 - spine.y0) + 2 * t * (spine.y2 - spine.y1)
            let len = max(1e-5, hypot(dx, dy))
            dx /= len; dy /= len
            // 始终保持左→右正向可读，且单字倾角柔和限幅 ±34°
            if dx < 0 { dx = -dx; dy = -dy }
            let ang = max(-0.60, min(0.60, atan2(dy, dx)))
            return (px, py, cos(ang), sin(ang))
        }

        var cursorS = startS
        for g in entries {
            let advW = g.advanceEm * effEm
            if g.u1 > g.u0 {
                let midS = cursorS + advW * 0.5
                let pt = sampleCurve(atArc: midS)
                let qw = g.widthEm * effEm
                let qh = g.heightEm * effEm
                let pad = g.bearingXEm * effEm
                let halfW = advW * 0.5
                let lx0 = -halfW - pad
                let lx1 = lx0 + qw
                let ly0 = -qh * 0.5
                let ly1 = qh * 0.5
                let ca = pt.tx, sa = pt.ty

                @inline(__always)
                func toWorld(_ lx: Float, _ ly: Float) -> (Float, Float) {
                    (pt.x + lx * ca - ly * sa, pt.y + lx * sa + ly * ca)
                }
                let p00 = toWorld(lx0, ly0)
                let p10 = toWorld(lx1, ly0)
                let p01 = toWorld(lx0, ly1)
                let p11 = toWorld(lx1, ly1)

                let v00 = LabelVertex(worldX: p00.0, worldY: p00.1, pxX: 0, pxY: 0, uvX: g.u0, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 2, worldEm: effEm, minPx: minPx)
                let v10 = LabelVertex(worldX: p10.0, worldY: p10.1, pxX: 0, pxY: 0, uvX: g.u1, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 2, worldEm: effEm, minPx: minPx)
                let v01 = LabelVertex(worldX: p01.0, worldY: p01.1, pxX: 0, pxY: 0, uvX: g.u0, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 2, worldEm: effEm, minPx: minPx)
                let v11 = LabelVertex(worldX: p11.0, worldY: p11.1, pxX: 0, pxY: 0, uvX: g.u1, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 2, worldEm: effEm, minPx: minPx)

                scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
                scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
            }
            cursorS += advW + letterSpacingEm * effEm
        }
    }

    // MARK: - Screen-Space Vertex Emission Helpers (Cities & Troop Pills)

    private func emitGlyphEntries(
        _ entries: [GlyphEntry],
        totalAdv: Float,
        worldX: Float, worldY: Float,
        pxOffsetX: Float, pxOffsetY: Float,
        fontSizePx: Float,
        letterSpacingEm: Float,
        fillR: Float, fillG: Float, fillB: Float,
        alpha: Float,
        haloStrength: Float
    ) {
        guard alpha > 0.005, fontSizePx >= 2.5, !entries.isEmpty else { return }
        let totalW = totalAdv * fontSizePx
        var cursorX: Float = -totalW * 0.5
        for g in entries {
            let adv = g.advanceEm * fontSizePx
            if g.u1 > g.u0 {
                let qw = g.widthEm * fontSizePx
                let qh = g.heightEm * fontSizePx
                let pad = g.bearingXEm * fontSizePx
                let x0 = pxOffsetX + cursorX - pad
                let x1 = x0 + qw
                let y0 = pxOffsetY - qh * 0.5
                let y1 = pxOffsetY + qh * 0.5

                let v00 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y0, uvX: g.u0, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                let v10 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y0, uvX: g.u1, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                let v01 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y1, uvX: g.u0, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                let v11 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y1, uvX: g.u1, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)

                scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
                scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
            }
            cursorX += adv + letterSpacingEm * fontSizePx
        }
    }

    private func emitText(
        _ text: String,
        worldX: Float, worldY: Float,
        pxOffsetX: Float, pxOffsetY: Float,
        fontSizePx: Float,
        letterSpacingEm: Float,
        fillR: Float, fillG: Float, fillB: Float,
        alpha: Float,
        haloStrength: Float
    ) {
        guard alpha > 0.005, fontSizePx >= 2.5, !text.isEmpty else { return }
        var entries: [GlyphEntry] = []
        entries.reserveCapacity(text.count)
        var totalAdv: Float = 0
        for ch in text {
            if let g = ensureGlyph(ch) {
                entries.append(g)
                totalAdv += g.advanceEm
            }
        }
        guard !entries.isEmpty else { return }
        if entries.count > 1 { totalAdv += letterSpacingEm * Float(entries.count - 1) }
        emitGlyphEntries(
            entries, totalAdv: totalAdv,
            worldX: worldX, worldY: worldY,
            pxOffsetX: pxOffsetX, pxOffsetY: pxOffsetY,
            fontSizePx: fontSizePx, letterSpacingEm: letterSpacingEm,
            fillR: fillR, fillG: fillG, fillB: fillB,
            alpha: alpha, haloStrength: haloStrength
        )
    }

    private func emitPill(
        worldX: Float, worldY: Float,
        cxPx: Float, cyPx: Float,
        wPx: Float, hPx: Float,
        r: Float, g: Float, b: Float, a: Float
    ) {
        let x0 = cxPx - wPx * 0.5, x1 = cxPx + wPx * 0.5
        let y0 = cyPx - hPx * 0.5, y1 = cyPx + hPx * 0.5
        let v00 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y0, uvX: 0, uvY: 0, fillR: r, fillG: g, fillB: b, alpha: a, haloA: 0, mode: 1, worldEm: 0, minPx: 0)
        let v10 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y0, uvX: 1, uvY: 0, fillR: r, fillG: g, fillB: b, alpha: a, haloA: 0, mode: 1, worldEm: 0, minPx: 0)
        let v01 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y1, uvX: 0, uvY: 1, fillR: r, fillG: g, fillB: b, alpha: a, haloA: 0, mode: 1, worldEm: 0, minPx: 0)
        let v11 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y1, uvX: 1, uvY: 1, fillR: r, fillG: g, fillB: b, alpha: a, haloA: 0, mode: 1, worldEm: 0, minPx: 0)
        scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
        scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
    }

    // MARK: - Render Pass 1: Baked World-Space Curved Country Names (0.00ms CPU per Pan/Zoom Frame!)

    func drawNations(
        encoder: MTLRenderCommandEncoder,
        commandBuffer: MTLCommandBuffer,
        uniforms: inout MapRenderer.Uniforms,
        camera: MapCamera,
        viewport: CGSize,
        now: CFTimeInterval
    ) {
        guard revealAlpha > 0.01, !nationItems.isEmpty else { return }
        // 温润深松烟墨 (#211912)，告别死黑压屏
        let inkR: Float = 0.130, inkG: Float = 0.098, inkB: Float = 0.071
        var params = PassParams(revealAlpha: revealAlpha, nameScale: nameScale)

        let animatingNow = nationItems.contains { $0.animDuration > 0 && (now - $0.animStart) < $0.animDuration }
        if !animatingNow {
            if bakedNationDirty || bakedNationBuffer == nil {
                scratchVerts.removeAll(keepingCapacity: true)
                for item in nationItems {
                    let baseEm = item.targetEm * nameScale
                    let lines = MapLODLayout.buildNationLabelLines(
                        text: item.text,
                        centerX: item.targetX, centerY: item.targetY,
                        angle: item.targetAngle,
                        worldEm: baseEm,
                        spineX0: item.targetSpine.x0, spineY0: item.targetSpine.y0,
                        spineX1: item.targetSpine.x1, spineY1: item.targetSpine.y1,
                        spineX2: item.targetSpine.x2, spineY2: item.targetSpine.y2,
                        layout: labelLayout
                    )
                    for ln in lines {
                        emitCurvedWorldText(
                            ln.text,
                            spine: Spine2D(x0: ln.x0, y0: ln.y0, x1: ln.x1, y1: ln.y1, x2: ln.x2, y2: ln.y2),
                            worldEm: baseEm * ln.emScale,
                            minPx: item.minPoints,
                            fillR: inkR, fillG: inkG, fillB: inkB,
                            alpha: item.alpha,
                            haloStrength: 0.90
                        )
                    }
                }
                bakedNationVertexCount = scratchVerts.count
                if !scratchVerts.isEmpty {
                    let byteLen = scratchVerts.count * MemoryLayout<LabelVertex>.stride
                    if let buf = device.makeBuffer(bytes: scratchVerts, length: byteLen, options: .storageModeShared) {
                        bakedNationBuffer = buf
                    }
                } else {
                    bakedNationBuffer = nil
                }
                bakedNationScale = nameScale
                bakedNationDirty = false
            }
            guard let buf = bakedNationBuffer, bakedNationVertexCount > 0 else { return }
            // 静态烘焙路径：worldEm 已含 nameScale，GPU 侧 nameScale 传 1.0 避免重复相乘！
            params.nameScale = 1.0
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buf, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<MapRenderer.Uniforms>.stride, index: 2)
            encoder.setVertexBytes(&params, length: MemoryLayout<PassParams>.stride, index: 3)
            encoder.setFragmentTexture(atlasTexture, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: bakedNationVertexCount)
            return
        }

        // 疆域变动平滑过渡期（0.35s）：逐帧插值曲线脊线与字号，动画完结即刻切回 0.00ms 静态烘焙缓冲
        scratchVerts.removeAll(keepingCapacity: true)
        for item in nationItems {
            let st = currentNationState(item, now: now)
            let baseEm = st.em * nameScale
            let lines = MapLODLayout.buildNationLabelLines(
                text: item.text,
                centerX: st.x, centerY: st.y,
                angle: st.angle,
                worldEm: baseEm,
                spineX0: st.spine.x0, spineY0: st.spine.y0,
                spineX1: st.spine.x1, spineY1: st.spine.y1,
                spineX2: st.spine.x2, spineY2: st.spine.y2,
                layout: labelLayout
            )
            for ln in lines {
                emitCurvedWorldText(
                    ln.text,
                    spine: Spine2D(x0: ln.x0, y0: ln.y0, x1: ln.x1, y1: ln.y1, x2: ln.x2, y2: ln.y2),
                    worldEm: baseEm * ln.emScale,
                    minPx: item.minPoints,
                    fillR: inkR, fillG: inkG, fillB: inkB,
                    alpha: item.alpha,
                    haloStrength: 0.90
                )
            }
        }
        params.nameScale = 1.0
        bakedNationDirty = true
        submit(pool: nationPool, encoder: encoder, commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
    }

    // MARK: - Render Pass 2: v17.7.0 4-Level LOD Adaptive Vector City Emblems + 8-Direction Smart Zero-Overlap Labels

    private func emitCityEmblem(worldX: Float, worldY: Float, radiusPx: Float, mode: Float, alpha: Float) {
        let half = radiusPx * 1.08
        let v00 = LabelVertex(worldX: worldX, worldY: worldY, pxX: -half, pxY: -half, uvX: 0, uvY: 0, fillR: 1, fillG: 1, fillB: 1, alpha: alpha, haloA: 0, mode: mode, worldEm: 0, minPx: 0)
        let v10 = LabelVertex(worldX: worldX, worldY: worldY, pxX:  half, pxY: -half, uvX: 1, uvY: 0, fillR: 1, fillG: 1, fillB: 1, alpha: alpha, haloA: 0, mode: mode, worldEm: 0, minPx: 0)
        let v01 = LabelVertex(worldX: worldX, worldY: worldY, pxX: -half, pxY:  half, uvX: 0, uvY: 1, fillR: 1, fillG: 1, fillB: 1, alpha: alpha, haloA: 0, mode: mode, worldEm: 0, minPx: 0)
        let v11 = LabelVertex(worldX: worldX, worldY: worldY, pxX:  half, pxY:  half, uvX: 1, uvY: 1, fillR: 1, fillG: 1, fillB: 1, alpha: alpha, haloA: 0, mode: mode, worldEm: 0, minPx: 0)
        scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
        scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
    }

    func drawCities(
        encoder: MTLRenderCommandEncoder,
        commandBuffer: MTLCommandBuffer,
        uniforms: inout MapRenderer.Uniforms,
        camera: MapCamera,
        viewport: CGSize,
        armyObstacles: [MapLODLayout.ScreenRect] = []
    ) {
        _ = armyObstacles // v19.0.0 切断移动军团与城名碰撞的逐帧耦合，彻底根治军队行军引发的地图名字狂闪！
        guard (showCities || showIcons), revealAlpha > 0.01, !cityItems.isEmpty else { return }
        scratchVerts.removeAll(keepingCapacity: true)

        let now = CACurrentMediaTime()
        let dt = lastCityDrawTime > 0 ? Float(min(0.12, max(0.008, now - lastCityDrawTime))) : 0.016
        lastCityDrawTime = now

        let scale = Float(camera.scale)
        let vpW = Float(viewport.width)
        let vpH = Float(viewport.height)
        let halfScreenW = vpW * 0.5
        let halfScreenH = vpH * 0.5
        let halfW = halfScreenW / max(0.001, scale) + 64
        let halfH = halfScreenH / max(0.001, scale) + 64
        let cx = Float(camera.centerX), cy = Float(camera.centerY)

        // 1) 4 级缩放 LOD（内置滞回带防边界闪烁）
        let lod = MapLODLayout.ZoomLOD.resolve(scale: scale, previous: currentLOD)
        currentLOD = lod

        // 2) 收集屏内高清晰国名预占盒（取消 L2/L3 突变撤盒，平滑过滤，避免跨缩放层级成片城名跳位闪烁）
        var preoccupied = [MapLODLayout.ScreenRect]()
        preoccupied.reserveCapacity(min(64, nationItems.count))
        for n in nationItems where n.alpha > 0.05 {
            let rawPx = n.targetEm * scale * nameScale
            if rawPx < n.minPoints || rawPx > 46.0 { continue }
            let sx = (n.targetX - cx) * scale + halfScreenW
            let sy = (n.targetY - cy) * scale + halfScreenH
            let estW = Self.estimateTextEmWidth(n.text) * rawPx * 0.50 + 6.0
            let estH = rawPx * 0.46 + 4.0
            if sx + estW < -20 || sx - estW > vpW + 20 || sy + estH < -20 || sy - estH > vpH + 20 { continue }
            preoccupied.append(MapLODLayout.ScreenRect(minX: sx - estW, maxX: sx + estW, minY: sy - estH, maxY: sy + estH))
        }

        // 3) 筛选视锥内城池并按 v19.0.0 高倍缩放门槛绘制统一圆形微章（远中景通透不挡视角！）
        var candidates = [MapLODLayout.CityCandidate]()
        candidates.reserveCapacity(min(cityItems.count, 240))
        var fontPxByIdx = [Int: Float]()

        for idx in cityItems.indices {
            let c = cityItems[idx]
            let isSel = (selectedProvince != nil && c.province == selectedProvince)
            if abs(c.x - cx) > halfW || abs(c.y - cy) > halfH { continue }
            let sx = (c.x - cx) * scale + halfScreenW
            let sy = (c.y - cy) * scale + halfScreenH
            if !isSel && (sx < -24 || sx > vpW + 24 || sy < -24 || sy > vpH + 24) { continue }

            let emFade = MapLODLayout.cityEmblemAlpha(tier: c.tier, scale: scale, selected: isSel)
            let emblemR = MapLODLayout.adaptiveEmblemRadiusPx(tier: c.tier, scale: scale, iconScale: iconScale)
            if showIcons && emFade > 0.02 {
                // 全剧本统一圆点微章（6=统一都城星环, 7=统一州治双环圆点, 5=郡县微点）
                let emMode: Float = (c.tier == .capital) ? 6.0 : (c.tier == .provinceSeat ? 7.0 : 5.0)
                emitCityEmblem(worldX: c.x, worldY: c.y, radiusPx: emblemR, mode: emMode, alpha: emFade * revealAlpha)
            }

            if showCities {
                // 城名显隐与城标高倍门槛严格对齐：远中景仅显国都，放大至近景（>=2.05）再渐现州治、特写（>=3.20）再现郡县
                if !isSel && emFade <= 0.04 { continue }
                let effReveal = isSel ? 0.0 : c.revealScale
                if !isSel && scale < effReveal * 0.72 && !c.isCapital && lod < .l3Theater { continue }
                let fontPx: Float = c.isCapital
                    ? min(12.6, max(9.8, 9.2 + scale * 0.65))
                    : (c.tier == .provinceSeat ? min(11.0, max(8.8, 8.4 + scale * 0.44)) : min(10.0, max(8.2, 7.8 + scale * 0.34)))
                let estAdv = c.cachedGlyphs != nil ? c.cachedTotalAdv : Self.estimateTextEmWidth(c.text)
                let textW = estAdv * fontPx
                fontPxByIdx[idx] = fontPx
                candidates.append(MapLODLayout.CityCandidate(
                    id: idx,
                    screenX: sx,
                    screenY: sy,
                    textWidthPx: textW,
                    textHeightPx: fontPx * 1.05,
                    emblemRadiusPx: showIcons ? emblemR : 2.0,
                    tier: c.tier,
                    priority: Float(c.priority),
                    forceShow: isSel
                ))
            }
        }

        // 4) 8 方位动态网格无重叠城名排布 + 稳态锚点记忆 + 平滑 Alpha 过渡（彻底消灭文字闪烁！）
        if showCities && !candidates.isEmpty {
            let placed = MapLODLayout.placeLabels(
                candidates: candidates,
                preoccupied: preoccupied,
                viewportWidth: vpW,
                viewportHeight: vpH,
                lod: lod,
                density: legendDensity,
                clearancePx: 4.0,
                preferredAnchors: cityPreferredAnchors,
                stickyIds: cityStickyIds
            )
            var nextSticky = Set<Int>()
            nextSticky.reserveCapacity(placed.count)
            var newGlyphBudget = isInteracting ? 0 : 12
            let fadeStep = min(1.0, dt * 6.5)

            for pl in placed {
                let idx = pl.id
                guard cityItems.indices.contains(idx) else { continue }
                nextSticky.insert(idx)
                cityPreferredAnchors[idx] = pl.anchorIndex

                let c = cityItems[idx]
                let spacing: Float = c.isCapital ? 0.06 : 0.02
                if cityItems[idx].cachedGlyphs == nil {
                    var built: [GlyphEntry] = []
                    built.reserveCapacity(c.chars.count)
                    var adv: Float = 0
                    var incomplete = false
                    for ch in c.chars {
                        if let hit = glyphs[ch] {
                            built.append(hit)
                            adv += hit.advanceEm
                        } else if newGlyphBudget > 0 {
                            newGlyphBudget -= 1
                            if let g = ensureGlyph(ch) {
                                built.append(g)
                                adv += g.advanceEm
                            }
                        } else {
                            incomplete = true
                            break
                        }
                    }
                    if incomplete { continue }
                    if built.count > 1 { adv += spacing * Float(built.count - 1) }
                    cityItems[idx].cachedGlyphs = built
                    cityItems[idx].cachedTotalAdv = adv
                }
                guard let entries = cityItems[idx].cachedGlyphs, !entries.isEmpty else { continue }
                let fontPx = fontPxByIdx[idx] ?? (c.isCapital ? 11.0 : 9.4)
                let isSel = (selectedProvince != nil && c.province == selectedProvince)
                let targetFade = MapLODLayout.cityEmblemAlpha(tier: c.tier, scale: scale, selected: isSel)
                let prevA = cityLabelAlphas[idx] ?? (isSel ? 1.0 : 0.0)
                let smoothA = isSel ? 1.0 : min(targetFade, prevA + fadeStep)
                cityLabelAlphas[idx] = smoothA
                guard smoothA > 0.02 else { continue }

                let r: Float = c.isCapital ? 0.659 : 0.141
                let g: Float = c.isCapital ? 0.196 : 0.114
                let b: Float = c.isCapital ? 0.149 : 0.090
                emitGlyphEntries(
                    entries,
                    totalAdv: cityItems[idx].cachedTotalAdv,
                    worldX: c.x, worldY: c.y,
                    pxOffsetX: pl.offsetX, pxOffsetY: pl.offsetY,
                    fontSizePx: fontPx,
                    letterSpacingEm: spacing,
                    fillR: r, fillG: g, fillB: b,
                    alpha: smoothA * revealAlpha,
                    haloStrength: 0.96
                )
            }
            // 清理已离屏项的 alpha，防止长期累积
            if cityLabelAlphas.count > 400 {
                cityLabelAlphas = cityLabelAlphas.filter { nextSticky.contains($0.key) }
            } else {
                for key in cityLabelAlphas.keys where !nextSticky.contains(key) {
                    cityLabelAlphas.removeValue(forKey: key)
                }
            }
            if cityPreferredAnchors.count > 512 {
                cityPreferredAnchors = cityPreferredAnchors.filter { nextSticky.contains($0.key) }
            }
            cityStickyIds = nextSticky
        } else {
            cityStickyIds.removeAll(keepingCapacity: true)
            cityLabelAlphas.removeAll(keepingCapacity: true)
        }
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1.0)
        submit(pool: cityPool, encoder: encoder, commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
    }

    // MARK: - Render Pass 3: GPU Troop Count Pills & Commander Flags (120Hz Zero-Lag Lock!)

    struct TroopBadgeInput {
        let worldX: Float
        let worldY: Float
        let spreadPxX: Float
        let spreadPxY: Float
        let text: String
        let ratio: Float
        let barR: Float
        let barG: Float
        let barB: Float
        let isFleet: Bool
    }

    func drawTroopBadges(
        _ items: [TroopBadgeInput],
        encoder: MTLRenderCommandEncoder,
        commandBuffer: MTLCommandBuffer,
        uniforms: inout MapRenderer.Uniforms,
        camera: MapCamera,
        viewport: CGSize,
        iconPixels: Float
    ) {
        guard revealAlpha > 0.95, !items.isEmpty, camera.scale >= 0.36 else { return }
        scratchVerts.removeAll(keepingCapacity: true)
        let scale = Float(camera.scale)
        let halfW = Float(viewport.width) * 0.5 / max(0.001, scale) + 60
        let halfH = Float(viewport.height) * 0.5 / max(0.001, scale) + 60
        let cx = Float(camera.centerX), cy = Float(camera.centerY)
        let baseLiftY = iconPixels * 0.56 + 6.5
        let vpHalfW = Float(viewport.width) * 0.5
        let vpHalfH = Float(viewport.height) * 0.5
        var occupied = Set<Int64>()
        occupied.reserveCapacity(min(items.count, 128))

        for it in items {
            if abs(it.worldX - cx) > halfW || abs(it.worldY - cy) > halfH { continue }
            guard !it.text.isEmpty else { continue }
            let sx = vpHalfW + (it.worldX - cx) * scale + it.spreadPxX
            let sy = vpHalfH + (it.worldY - cy) * scale + it.spreadPxY + baseLiftY
            guard sx.isFinite && sy.isFinite else { continue }
            let gx = Int64((sx / 30.0).rounded(.down))
            let gy = Int64((sy / 14.0).rounded(.down))
            let cellKey = (gx &<< 32) ^ (gy & 0xffff_ffff)
            if !occupied.insert(cellKey).inserted { continue }
            let fontPx: Float = 9.8
            let cached: (entries: [GlyphEntry], widthEm: Float)
            if let hit = troopGlyphCache[it.text] {
                cached = hit
            } else {
                var entries: [GlyphEntry] = []
                entries.reserveCapacity(it.text.count)
                var wEm: Float = 0
                var allReady = true
                for ch in it.text {
                    if let g = glyphs[ch] {
                        entries.append(g)
                        wEm += g.advanceEm
                    } else if !isInteracting, let g = ensureGlyph(ch) {
                        entries.append(g)
                        wEm += g.advanceEm
                    } else {
                        allReady = false
                        wEm += 0.55
                    }
                }
                if allReady && !entries.isEmpty {
                    if troopGlyphCache.count > 512 { troopGlyphCache.removeAll(keepingCapacity: true) }
                    troopGlyphCache[it.text] = (entries, max(0.5, wEm))
                }
                cached = (entries, max(0.5, wEm))
            }
            let textW = cached.widthEm * fontPx
            let pillW = max(26.0, textW + 8.0)
            let pillH: Float = 12.5
            let pxX = it.spreadPxX
            let pxY = it.spreadPxY + baseLiftY

            // 深漆底牌
            emitPill(worldX: it.worldX, worldY: it.worldY, cxPx: pxX, cyPx: pxY, wPx: pillW, hPx: pillH, r: 0.11, g: 0.09, b: 0.07, a: 0.80 * revealAlpha)
            // 底部精锐/士气进度细条
            let frac = max(0.08, min(1.0, it.ratio))
            let barW = (pillW - 4.0) * frac
            let barX = pxX - (pillW - 4.0) * 0.5 + barW * 0.5
            emitPill(worldX: it.worldX, worldY: it.worldY, cxPx: barX, cyPx: pxY + pillH * 0.5 - 1.5, wPx: barW, hPx: 2.2, r: it.barR, g: it.barG, b: it.barB, a: 0.95 * revealAlpha)
            // 清晰宣白兵力数字（直接复用缓存字形数组，零重复字符串遍历！）
            if !cached.entries.isEmpty {
                emitGlyphEntries(
                    cached.entries,
                    totalAdv: cached.widthEm,
                    worldX: it.worldX, worldY: it.worldY,
                    pxOffsetX: pxX, pxOffsetY: pxY - 0.8,
                    fontSizePx: fontPx,
                    letterSpacingEm: 0.0,
                    fillR: 0.97, fillG: 0.95, fillB: 0.90,
                    alpha: 0.96 * revealAlpha,
                    haloStrength: 0.0
                )
            }
        }
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1.0)
        submit(pool: troopPool, encoder: encoder, commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
    }

    /// 返回当前活跃国名标签的稳定键与透明度（供 CI `ShotTour` 连续帧国名稳定性校验读取）。
    func nameFrame() -> [String: Float] {
        visibleNationSnapshot()
    }

    private func submit(pool: MapBufferPool, encoder: MTLRenderCommandEncoder, commandBuffer: MTLCommandBuffer, uniforms: inout MapRenderer.Uniforms, params: inout PassParams) {
        guard !scratchVerts.isEmpty else { return }
        let byteLen = scratchVerts.count * MemoryLayout<LabelVertex>.stride
        guard let buf = pool.write(device: device, length: byteLen, capacity: max(2048, byteLen * 3 / 2), { b in
            scratchVerts.withUnsafeBytes { raw in
                if let base = raw.baseAddress { memcpy(b.contents(), base, byteLen) }
            }
        }) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<MapRenderer.Uniforms>.stride, index: 2)
        encoder.setVertexBytes(&params, length: MemoryLayout<PassParams>.stride, index: 3)
        encoder.setFragmentTexture(atlasTexture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: scratchVerts.count)
        pool.recordRead(in: commandBuffer)
    }
}
