import UIKit
import MetalKit
import CoreText
import LieguojiCore

/// Metal 世界空间曲线舆图标注。
/// 1. `.rg8Unorm` 4096×2048 双通道（R = 锐利正楷墨芯、G = 温润宣纸外晕）硬件 Mipmap 字形图集：
///    相同 16 MB 显存实现 2× 像素面积（容纳 4,000+ 不同汉字永不溢出），复用常驻 CGContext 零堆分配；
/// 2. 片元着色器采用 `fwidth()` 屏幕空间导数自适应抗锯齿（远景凝练不糊、近景锐利如刀）；
/// 3. **真·世界空间二次贝塞尔曲线国名静态烘焙（HOI4 / AoH3 脊线排版）**：
///    每个国家沿 8 邻域距离场深腹脊线（`sx0..sy2`）按弧长均匀排布汉字并自动切线旋转，
///    烘焙进单份静态 GPU 顶点缓冲，拖动缩放时仅投影整名包络并合并可见区段，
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
            // mode == 2: 静态烘焙世界空间曲线国名，GPU 零 CPU 实时计算缩放渐显与 L3/L4 近景宣纸底纹柔化（#191）
            float rawPx = lv.zoomMeta.x * u.scale * p.nameScale;
            float minPx = lv.zoomMeta.y;
            // Country names at the phone's fit scale are often just 6–9 pt.
            // Let the readable part of that range carry full ink. Rivers and
            // mountain ranges retain their longer, quieter reveal.
            bool nation = lv.extra.y > 2.125;
            float fadeIn = nation ? smoothstep(minPx, minPx + 1.15, rawPx)
                                  : clamp((rawPx - minPx) / 3.8, 0.0, 1.0);
            // L3/L4 缩近至州城细部时大国国名柔和隐退；进入近景沙盘都城视角（scale 10→20）时彻底淡化至 3% 轻水印，避免深墨压盖精雕屋顶
            float zoomSoft = rawPx > 46.0 ? max(0.18, 0.92 - (rawPx - 46.0) / 96.0) : 0.92;
            float dioramaFade = (1.0 - smoothstep(10.0, 20.0, u.scale)) * 0.97 + 0.03;
            dioramaFade *= 1.0 - smoothstep(84.0, 112.0, rawPx);
            fill.a = fill.a * p.revealAlpha * fadeIn * zoomSoft * dioramaFade;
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
            half3 colInk   = half3(0.141h, 0.114h, 0.090h); // #241D17 松烟主墨
            half3 colIvory = half3(0.980h, 0.969h, 0.941h); // #FAF7F0 亮宣纸面
            half3 colGold  = half3(0.820h, 0.690h, 0.431h); // #D1B06E 浅鎏金丝
            half3 colBronze= half3(0.459h, 0.357h, 0.180h); // #755B2E 沉古金
            half3 colHi    = half3(0.968h, 0.894h, 0.651h); // 鎏金高光

            float shDist = length(p - float2(0.08, 0.10));
            half shA = half((1.0 - smoothstep(0.64, 0.92, shDist)) * 0.22);
            half3 rgb = colInk;
            half alpha = shA;

            if (emMode == 3 || emMode == 6) {
                // 都城沿用双环，中心用一枚四芒金针，与普通州治的实心圆区分。
                half outer   = half(1.0 - smoothstep(0.92 - aa, 0.92 + aa, dCirc));
                half goldRim = half(1.0 - smoothstep(0.76 - aa, 0.76 + aa, dCirc));
                half center  = half(1.0 - smoothstep(0.60 - aa, 0.60 + aa, dCirc));
                float2 q = abs(p);
                float tip = max(q.x, q.y) + 2.05 * min(q.x, q.y);
                half needle = half(1.0 - smoothstep(0.46 - aa, 0.46 + aa, tip));
                rgb = mix(colInk, colGold, goldRim);
                rgb = mix(rgb, colInk, center);
                rgb = mix(rgb, colHi, needle);
                alpha = max(alpha, outer);
            } else if (emMode == 4 || emMode == 7) {
                // 统一州治/都会圆点：纤细墨圈 + 温润亮宣纸芯 + 沉古金小轴心（全剧本一致，绝不再现方圆割裂）
                half outer = half(1.0 - smoothstep(0.76 - aa, 0.76 + aa, dCirc));
                half ivory = half(1.0 - smoothstep(0.56 - aa, 0.56 + aa, dCirc));
                half core  = half(1.0 - smoothstep(0.28 - aa, 0.28 + aa, dCirc));
                rgb = mix(rgb, colInk, outer);
                rgb = mix(rgb, colIvory, ivory);
                rgb = mix(rgb, colBronze, core);
                alpha = max(alpha, outer);
            } else {
                // mode == 5 郡县小点：极简轻雅墨圈 + 亮宣微心
                half outer = half(1.0 - smoothstep(0.68 - aa, 0.68 + aa, dCirc));
                half ivory = half(1.0 - smoothstep(0.42 - aa, 0.42 + aa, dCirc));
                rgb = mix(rgb, colInk, outer);
                rgb = mix(rgb, colIvory, ivory);
                alpha = max(alpha, outer);
            }
            float finalA = float(alpha) * aMaster;
            if (finalA <= 0.004) discard_fragment();
            return float4(float3(rgb), finalA);
        }
        if (in.extra.y > 0.5 && in.extra.y < 1.5) {
            // 实际宽高比下的圆角距离场，避免窄进度条与长数字两端被裁掉。
            float aspect = abs(in.extra.x);
            bool plate = in.extra.x > 0.0;
            float2 extent = float2(aspect, 1.0);
            float radius = min(plate ? 0.78 : 0.92, aspect);
            float2 d = abs(in.uv * 2.0 - 1.0) * extent - extent + radius;
            float sd = length(max(d, float2(0.0))) + min(max(d.x, d.y), 0.0) - radius;
            float aa = max(0.012, 0.65 * fwidth(sd));
            float a = (1.0 - smoothstep(-aa, aa, sd)) * aMaster;
            float rim = plate ? smoothstep(-0.145, -0.020, sd) * 0.28 : 0.0;
            float sheen = plate ? smoothstep(0.0, 1.0, 1.0 - in.uv.y) * 0.036 : 0.0;
            float3 baseRgb = min(float3(1.0), in.fill.rgb + sheen);
            return float4(mix(baseRgb, float3(0.54, 0.44, 0.30), rim), a);
        }
        float4 smp = atlas.sample(s, in.uv);
        // v15.0.0：屏幕空间导数自适应抗锯齿（fwidth），任意缩放倍率下皆锐利通透、零糊块！
        float fw = clamp(fwidth(smp.r) * 1.10, 0.05, 0.24);
        // Counter the loss of narrow Kai strokes in the smallest mip levels.
        float threshold = in.extra.y > 2.125 ? 0.315 : (in.extra.y < 0.5 ? 0.365 : 0.42);
        float ink = smoothstep(threshold - fw, threshold + fw, smp.r);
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
    private let cityPool = MapBufferPool()
    private let troopPool = MapBufferPool()
    private var scratchVerts: [LabelVertex] = []
    private let bakedNationPool = MapBufferPool()
    private var bakedNationBuffer: MTLBuffer? { bakedNationPool.buffer }
    private var bakedNationDirty: Bool = true
    /// 国名记录实际烘焙字框，山海记录整条注记。均在生成顶点时取得，不回读 GPU。
    private struct WorldInk {
        let box: MapLODLayout.ScreenRect
        let em, minPx: Float
    }
    private struct RegionalRun {
        let vertices: Range<Int>
        let box: MapLODLayout.ScreenRect
    }
    private var nationInk: [WorldInk] = []
    private struct NationRun {
        let index: Int
        let text: String
        let vertices: Range<Int>
        let ink: WorldInk
    }
    private var nationRuns: [NationRun] = []
    private var acceptedNations: [RegionalRun] = []
    private var nationGrid = MapLODLayout.SpatialGrid()
    private var annotationLayout = MapAnnotationLayout()
    private var annotationFrame: TroopFrame?
    private var projectionDirty = true
    private(set) var obstacleRevision: UInt64 = 0
    var labelHUD = MapHUDLayout() {
        didSet { if oldValue != labelHUD { annotationFrame = nil } }
    }
    var nationPicker: CellPicker?
    private var nationMap: WorldMap?
    private struct NationFit {
        let owner: Int
        let brief: String
        let briefEm: Float
    }
    private var macroInk: [(vertices: Range<Int>, ink: WorldInk)] = []
    private var macroRuns: [RegionalRun] = []
    private var detailRuns: [RegionalRun] = []
    private var bakedGeoBuffer: MTLBuffer?
    private var bakedGeoRegionKey: String = ""
    private var savedProjection: RegionalProjection?
    private var bakedGeoDirty: Bool = false
    /// v42.1.8 真实地理山川水系分层注记（后台一次性从 HistoricalGazetteer 筛选与拟合河线，世界切换即时失效旧任务）
    private var geoGeneration: UInt64 = 0
    private var geoCancellation: CancellationFlag?
    private var geoRevision: UInt64 = 0
    private var geoHistoricalYear: Int? = nil
    private var geoRequestedKey: RegionalFeatureLabels.RequestKey? = nil
    private var geoCompletedKey: RegionalFeatureLabels.RequestKey? = nil
    private var preparedRegionalFeatures: RegionalFeatureLabels.PreparedSet? = nil
    private var geoDetailGlyphs: [String: (entries: [GlyphEntry], totalAdv: Float)] = [:]
    private var geoTextGrid = MapLODLayout.SpatialGrid(cellSize: 64)
    private var macroOpacity: Float = 1
    private var summitSource: (elevation: [Int16], sites: [Float], edges: [WorldMap.Edge])?
    private var summitCancellation: CancellationFlag?
    private var terrainLabels = MetalLabelTerrain()
    /// 后台山川水系标注就绪回调（可选供 MapRenderer 在静止画面主动触发一帧刷新）
    var onGeoLabelsReady: (() -> Void)? = nil
    /// 仅在地标批次重建后接收已上传的实例。平移和缩放不回读 Metal 缓冲区。
    var landmarkInstances: [MapRenderer.GPULandmarkInstance] = [] {
        didSet { rebuildLandmarkViewport() }
    }
    private var landmarkViewport: LandmarkViewport?
    private func rebuildLandmarkViewport() {
        landmarkViewport = LandmarkViewport(landmarkInstances, width: mapWidth, height: mapHeight) {
            ($0.worldPos, $0.reserved)
        }
        cityFrame = nil
    }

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
        var fit: NationFit?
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
    private var nationalMotionEnds: CFTimeInterval = 0
    private var cityItems: [CityItem] = []
    private var cityOrder = MapLODLayout.CityLabelOrder()
    private var tierIndex = CityLabelIndex()
    private var cityViewport = CityViewport(points: [], width: 0, height: 0)
    private var mapWidth: Float = 1600
    private var mapHeight: Float = 900
    private var troopGlyphCache = TroopGlyphCache<(entries: [GlyphEntry], widthEm: Float)>()
    // 城市图层仅依赖镜头、选区、地名和显示设置。军团、天气与时间推进不改变它。
    private struct CityFrame: Equatable {
        let basis: SIMD4<Float>
        let cx, cy, scale, width, height, iconScale, nameScale, reveal: Float
        let selection: Int?
        let names, icons, summits: Bool
        let layout: MapLODLayout.NationLabelLayout
        let density: MapLODLayout.LegendDensity
        let lod: MapLODLayout.ZoomLOD
        let geoRevision: UInt64
    }
    var palaceCenter: SIMD2<Float>? {
        didSet { if oldValue != palaceCenter { cityFrame = nil } }
    }
    private var models: [SettlementLayout.Instance] = []
    // Key by the original city for ownership and selection. Project the
    // name from its actual dry site, including after the camera rotates.
    private var modelLabels: [SIMD2<Float>: Int] = [:]
    var lensBounds: CGRect? {
        didSet { if oldValue != lensBounds { cityFrame = nil; projectionDirty = true } }
    }
    private var precinctAnchors = Set<SIMD2<Float>>()
    /// Correct only display coordinates. Game actions and identity use the original site.
    var lakeCenters: [SIMD2<Float>: SIMD2<Float>] = [:] {
        didSet { if oldValue != lakeCenters { cityFrame = nil } }
    }
    func setSettlementModels(_ items: [SettlementLayout.Instance], precincts: Set<SIMD2<Float>> = []) {
        guard models != items || precinctAnchors != precincts else { return }
        models = items
        precinctAnchors = precincts
        modelLabels.removeAll(keepingCapacity: true)
        for i in items.indices { modelLabels[items[i].anchor] = i }
        cityFrame = nil
    }
    private func footprint(_ item: SettlementLayout.Instance, at center: SIMD2<Float>, scale: Float,
                           basis: SIMD4<Float>) -> MapLODLayout.SettlementFootprint? {
        let k = item.factor
        let rise: Float = item.shape == 3 ? 1 : 0.91 + Float((item.variation >> 3) % 7) * 0.025
        let roof: Float = precinctAnchors.contains(item.anchor) ? 3.0 : 2.35
        var half = item.half
        if item.shape == 3 { half.y = max(half.y, 4 * k) } // outer gate
        let quay = item.bank.map { bank in
            let lane = item.quayLane(to: bank)
            return (offset: bank.point - item.center, outward: bank.outward, sea: bank.sea,
                    factor: k*bank.quayScale, start: lane.start - item.center, bend: lane.bend - item.center)
        }
        return .init(center: center, half: half, turn: item.quarterTurn, grade: item.grade,
                     height: roof * rise * k, scale: scale, basis: basis, landing: quay)
    }
    private var cityFrame: CityFrame?
    private(set) var drawnEmblems = SettlementLayout.Emblems()
    private var cityVertexCount = 0
    private var cityNeedsFrame = false
    private var cityTextGrid = MapLODLayout.SpatialGrid()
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
    var portraitOverview = PortraitMapOverview.normal {
        didSet {
            guard portraitOverview != oldValue else { return }
            cityFrame = nil
            drawnEmblems.clear()
            if portraitOverview.nameLimit != oldValue.nameLimit {
                projectionDirty = true
                overviewNationIndices.removeAll(keepingCapacity: true)
            }
            clearTroopBadges()
        }
    }
    private var overviewNationIndices = [Int]()
    var selectedProvince: Int? = nil {
        didSet { if selectedProvince != oldValue { projectionDirty = true } }
    }
    var revealAlpha: Float = 1.0
    /// v16.0.0：手势拖屏/双指缩放/惯性滑行期间严格禁止 CoreText 光栅化与 16MB Mipmap 全图重建，锁定满帧丝滑手感！
    var isInteracting: Bool = false
    private var blitUnavailable = false
    var hasDirtyMipmaps: Bool { atlasDirtyMipmaps && !blitUnavailable }

    var isAnimating: Bool {
        let now = CACurrentMediaTime()
        return cityNeedsFrame || now < nationalMotionEnds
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
        // v16.0.0/v39.1.9：预热数字、兵力/舰队军情前缀及 AI 战术调试视图字形，运行中零 CoreText 阻塞与零图集重建
        for ch in "0123456789.×万千亿+-·[]T: 合艘战退集守援征行海夺补巡航粮港★护中结待撤维修复封锁炮击正面进攻跨陆外环警戒驰防泊抢滩运在打△" { _ = ensureGlyph(ch) }
    }

    // MARK: - World Setup (Viewport-Independent!)

    func setWorld(map: WorldMap, fullNames: Bool, animated: Bool) {
        clearTroopBadges()
        summitCancellation?.cancel()
        summitCancellation = nil
        terrainLabels = MetalLabelTerrain()
        summitSource = (map.elevation, map.sites, map.edges)
        cityFrame = nil
        self.fullNames = fullNames
        let newProjection = map.meta.regionalMapRegion.flatMap { RegionalProjection(region: $0) }
        savedProjection = newProjection
        self.mapWidth = map.width
        self.mapHeight = map.height
        // An editor change may have uploaded its new batch just before setWorld.
        // Index those same instances against the new dimensions.
        rebuildLandmarkViewport()
        if let region = newProjection?.region, region != .custom {
            bakedGeoRegionKey = region.rawValue
        }
        self.bakedGeoDirty = true
        setNations(map: map, animated: animated)
        setCities(map: map)
        scheduleRegionalGeoFeatures()
    }

    private func prepareSummitsIfNeeded() {
        guard let source = summitSource else { return }
        summitSource = nil
        let token = CancellationFlag()
        summitCancellation = token
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let labels = MetalLabelTerrain(elevation: source.elevation, sites: source.sites, edges: source.edges,
                cells: { (Int($0.a), Int($0.b)) }, cancelled: { token.isCancelled }) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.summitCancellation === token else { return }
                self.summitCancellation = nil
                self.terrainLabels = labels
                self.cityFrame = nil
                if !labels.isEmpty { self.onGeoLabelsReady?() }
            }
        }
    }

    /// v42.1.8 按推演纪年更新历史山川水系名（可选接口；离主线程一次性准备并按年缓存）
    func setHistoricalYear(_ year: Int?) {
        guard geoHistoricalYear != year else { return }
        geoHistoricalYear = year
        if savedProjection != nil {
            scheduleRegionalGeoFeatures()
        }
    }

    /// v39.1.0：按当前真实地理分区更新名山大川、大洋海峡静态烘焙注记（非真实历史底图则自动清空）
    func setHistoricalRegion(_ currentRegion: String) {
        let regionRaw = savedProjection?.region.rawValue ?? currentRegion
        if bakedGeoRegionKey == regionRaw && !bakedGeoDirty { return }
        bakedGeoRegionKey = regionRaw
        bakedGeoDirty = true
        if regionRaw.isEmpty || regionRaw == HistoricalRegion.custom.rawValue {
            geoGeneration &+= 1
            geoCancellation?.cancel()
            geoCancellation = nil
            geoRequestedKey = nil
            geoCompletedKey = nil
            preparedRegionalFeatures = nil
            geoDetailGlyphs.removeAll(keepingCapacity: true)
            geoRevision &+= 1
            cityFrame = nil
            bakedGeoBuffer = nil
            macroInk.removeAll(keepingCapacity: true)
            bakedGeoDirty = false
        } else if savedProjection != nil {
            scheduleRegionalGeoFeatures()
        }
    }

    /// 一次性离主线程准备当前战区山川水系标注；世界/区域切换立即递增 generation 丢弃过期回调。
    private func scheduleRegionalGeoFeatures() {
        let targetKey: RegionalFeatureLabels.RequestKey?
        if let region = savedProjection?.region, region != .custom, mapWidth > 10, mapHeight > 10 {
            targetKey = RegionalFeatureLabels.RequestKey(
                region: region,
                width: Int(mapWidth.rounded()),
                height: Int(mapHeight.rounded()),
                year: geoHistoricalYear
            )
        } else {
            targetKey = nil
        }

        if targetKey == geoRequestedKey {
            return
        }

        geoGeneration &+= 1
        geoCancellation?.cancel()
        geoCancellation = nil
        let generation = geoGeneration
        geoRequestedKey = targetKey
        geoCompletedKey = nil
        preparedRegionalFeatures = nil
        geoDetailGlyphs.removeAll(keepingCapacity: true)
        geoRevision &+= 1
        cityFrame = nil
        bakedGeoDirty = true

        guard let key = targetKey else { return }
        if let cached = RegionalFeatureLabels.cached(for: key) {
            preparedRegionalFeatures = cached
            geoCompletedKey = key
            geoRevision &+= 1
            bakedGeoDirty = true
            cityFrame = nil
            return
        }

        let flag = CancellationFlag()
        geoCancellation = flag
        RegionalFeatureLabels.prepareAsync(key: key, cancellation: flag) { [weak self] prepared in
            guard let self, self.geoGeneration == generation, self.geoRequestedKey == key else { return }
            self.geoCancellation = nil
            self.preparedRegionalFeatures = prepared
            self.geoCompletedKey = key
            self.geoRevision &+= 1
            self.bakedGeoDirty = true
            self.cityFrame = nil
            self.cityNeedsFrame = true
            self.onGeoLabelsReady?()
        }
    }

    private struct GeoFeatureSpec {
        enum Kind { case ocean, sea, strait, mountain, river }
        let name: String
        let kind: Kind
        let lon0: Double, lat0: Double
        let lon1: Double, lat1: Double
        let lon2: Double, lat2: Double
    }

    private static let worldGeoFeatures: [GeoFeatureSpec] = [
        // 四大洋与主要海域（淡青黛水墨）
        .init(name: "太平洋", kind: .ocean, lon0: 142, lat0: 16, lon1: 168, lat1: 12, lon2: -158, lat2: 8),
        .init(name: "大西洋", kind: .ocean, lon0: -52, lat0: 26, lon1: -36, lat1: 24, lon2: -20, lat2: 20),
        .init(name: "印度洋", kind: .ocean, lon0: 62, lat0: -12, lon1: 78, lat1: -16, lon2: 94, lat2: -14),
        .init(name: "北冰洋", kind: .ocean, lon0: -20, lat0: 76, lon1: 40, lat1: 78, lon2: 100, lat2: 76),
        .init(name: "地中海", kind: .sea, lon0: 1.5, lat0: 38.2, lon1: 14.5, lat1: 35.8, lon2: 28.5, lat2: 34.4),
        .init(name: "黑海", kind: .sea, lon0: 29.8, lat0: 43.2, lon1: 34.5, lat1: 43.4, lon2: 39.2, lat2: 42.8),
        .init(name: "波罗的海", kind: .sea, lon0: 16.5, lat0: 55.6, lon1: 19.6, lat1: 58.2, lon2: 21.8, lat2: 61.2),
        .init(name: "北海", kind: .sea, lon0: 0.5, lat0: 56.2, lon1: 3.4, lat1: 56.8, lon2: 6.4, lat2: 56.0),
        .init(name: "日本海", kind: .sea, lon0: 131.5, lat0: 37.8, lon1: 134.8, lat1: 40.5, lon2: 137.8, lat2: 43.2),
        .init(name: "东海", kind: .sea, lon0: 123.5, lat0: 27.6, lon1: 125.6, lat1: 29.4, lon2: 127.6, lat2: 31.0),
        .init(name: "黄海", kind: .sea, lon0: 121.8, lat0: 34.5, lon1: 123.4, lat1: 36.2, lon2: 124.5, lat2: 37.8),
        .init(name: "渤海", kind: .sea, lon0: 118.6, lat0: 38.6, lon1: 119.8, lat1: 39.2, lon2: 121.0, lat2: 39.8),
        .init(name: "南海", kind: .sea, lon0: 110.5, lat0: 12.2, lon1: 113.8, lat1: 15.6, lon2: 116.8, lat2: 19.0),
        .init(name: "红海", kind: .sea, lon0: 35.5, lat0: 25.0, lon1: 38.2, lat1: 20.5, lon2: 40.8, lat2: 16.0),
        .init(name: "波斯湾", kind: .sea, lon0: 49.4, lat0: 28.4, lon1: 51.8, lat1: 26.8, lon2: 54.4, lat2: 25.8),
        .init(name: "阿拉伯海", kind: .sea, lon0: 58.0, lat0: 14.5, lon1: 64.5, lat1: 15.5, lon2: 70.5, lat2: 14.2),
        .init(name: "孟加拉湾", kind: .sea, lon0: 84.5, lat0: 13.5, lon1: 89.0, lat1: 15.0, lon2: 93.2, lat2: 14.0),
        .init(name: "加勒比海", kind: .sea, lon0: -81.0, lat0: 15.5, lon1: -74.0, lat1: 15.0, lon2: -67.0, lat2: 14.8),
        .init(name: "濑户内海", kind: .sea, lon0: 131.8, lat0: 33.9, lon1: 133.4, lat1: 34.2, lon2: 134.9, lat2: 34.4),
        // 关键海峡与水道
        .init(name: "英吉利海峡", kind: .strait, lon0: -4.2, lat0: 49.7, lon1: -1.4, lat1: 50.1, lon2: 1.4, lat2: 50.8),
        .init(name: "直布罗陀海峡", kind: .strait, lon0: -6.4, lat0: 35.9, lon1: -5.4, lat1: 36.0, lon2: -4.3, lat2: 36.1),
        .init(name: "台湾海峡", kind: .strait, lon0: 118.2, lat0: 23.4, lon1: 119.3, lat1: 24.4, lon2: 120.2, lat2: 25.4),
        .init(name: "朝鲜海峡", kind: .strait, lon0: 128.0, lat0: 33.8, lon1: 129.3, lat1: 34.6, lon2: 130.6, lat2: 35.3),
        .init(name: "马六甲海峡", kind: .strait, lon0: 99.6, lat0: 4.2, lon1: 101.4, lat1: 2.6, lon2: 103.4, lat2: 1.3),
        // 世界与华夏名山高原（古褐赭石水墨）
        .init(name: "喜马拉雅山脉", kind: .mountain, lon0: 76.5, lat0: 32.8, lon1: 85.0, lat1: 28.4, lon2: 94.0, lat2: 28.2),
        .init(name: "昆仑山脉", kind: .mountain, lon0: 78.5, lat0: 36.2, lon1: 86.5, lat1: 36.4, lon2: 94.5, lat2: 35.8),
        .init(name: "天山山脉", kind: .mountain, lon0: 74.5, lat0: 41.8, lon1: 82.0, lat1: 42.8, lon2: 90.0, lat2: 43.2),
        .init(name: "祁连山脉", kind: .mountain, lon0: 95.8, lat0: 39.2, lon1: 99.4, lat1: 38.4, lon2: 102.6, lat2: 37.4),
        .init(name: "秦岭", kind: .mountain, lon0: 105.8, lat0: 34.0, lon1: 108.4, lat1: 33.9, lon2: 111.0, lat2: 33.7),
        .init(name: "太行山脉", kind: .mountain, lon0: 113.2, lat0: 35.8, lon1: 114.1, lat1: 37.8, lon2: 115.2, lat2: 39.8),
        .init(name: "大兴安岭", kind: .mountain, lon0: 118.6, lat0: 44.2, lon1: 121.0, lat1: 47.6, lon2: 123.5, lat2: 51.2),
        .init(name: "青藏高原", kind: .mountain, lon0: 82.0, lat0: 32.8, lon1: 89.0, lat1: 32.5, lon2: 96.0, lat2: 32.2),
        .init(name: "蒙古高原", kind: .mountain, lon0: 98.0, lat0: 46.2, lon1: 105.0, lat1: 46.5, lon2: 112.0, lat2: 45.8),
        .init(name: "阿尔卑斯山脉", kind: .mountain, lon0: 6.4, lat0: 45.4, lon1: 10.2, lat1: 46.6, lon2: 14.2, lat2: 47.0),
        .init(name: "乌拉尔山脉", kind: .mountain, lon0: 59.2, lat0: 53.0, lon1: 59.6, lat1: 59.0, lon2: 61.5, lat2: 65.0),
        .init(name: "高加索山脉", kind: .mountain, lon0: 39.6, lat0: 43.8, lon1: 43.4, lat1: 42.6, lon2: 47.6, lat2: 41.2),
        .init(name: "安第斯山脉", kind: .mountain, lon0: -76.0, lat0: -8.0, lon1: -70.0, lat1: -20.0, lon2: -70.5, lat2: -36.0),
        .init(name: "落基山脉", kind: .mountain, lon0: -118.0, lat0: 52.0, lon1: -111.0, lat1: 44.0, lon2: -106.0, lat2: 36.0),
        .init(name: "撒哈拉大漠", kind: .mountain, lon0: -6.0, lat0: 23.0, lon1: 9.0, lat1: 23.8, lon2: 24.0, lat2: 22.8),
        // 大江大河（淡靛青水墨）
        .init(name: "长江", kind: .river, lon0: 105.2, lat0: 29.4, lon1: 112.4, lat1: 30.2, lon2: 119.8, lat2: 31.8),
        .init(name: "黄河", kind: .river, lon0: 106.5, lat0: 38.4, lon1: 111.5, lat1: 36.2, lon2: 117.6, lat2: 36.8),
        .init(name: "黑龙江", kind: .river, lon0: 122.4, lat0: 52.8, lon1: 127.8, lat1: 49.8, lon2: 134.2, lat2: 48.2),
        .init(name: "伏尔加河", kind: .river, lon0: 42.0, lat0: 56.2, lon1: 46.8, lat1: 52.4, lon2: 47.4, lat2: 47.2),
        .init(name: "多瑙河", kind: .river, lon0: 12.2, lat0: 48.6, lon1: 18.8, lat1: 46.4, lon2: 26.8, lat2: 44.4),
        .init(name: "尼罗河", kind: .river, lon0: 31.2, lat0: 29.6, lon1: 32.4, lat1: 23.5, lon2: 32.5, lat2: 17.5),
        .init(name: "恒河", kind: .river, lon0: 78.8, lat0: 27.6, lon1: 83.2, lat1: 25.6, lon2: 88.2, lat2: 24.2),
        .init(name: "密西西比河", kind: .river, lon0: -92.5, lat0: 42.5, lon1: -90.2, lat1: 36.8, lon2: -90.8, lat2: 30.8)
    ]

    private func rebuildBakedGeoBufferIfNeeded() {
        guard bakedGeoDirty else { return }
        bakedGeoDirty = false
        cityFrame = nil
        macroInk.removeAll(keepingCapacity: true)
        guard !bakedGeoRegionKey.isEmpty,
              let region = HistoricalRegion(rawValue: bakedGeoRegionKey),
              region != .custom,
              mapWidth > 10, mapHeight > 10 else {
            bakedGeoBuffer = nil
            return
        }
        scratchVerts.removeAll(keepingCapacity: true)

        // 新版真实区域投影历史局：优先使用后台已一次性筛好的地名志远景宏观层（大山系/高原/平原/大洋大海）
        if savedProjection != nil {
            if let prepared = preparedRegionalFeatures, !prepared.macro.isEmpty {
                for entry in prepared.macro {
                    let s = entry.spine
                    let spine = Spine2D(x0: s.x0, y0: s.y0, x1: s.x1, y1: s.y1, x2: s.x2, y2: s.y2)
                    let isOcean = entry.kind == .sea && entry.text.hasSuffix("洋")
                    let r: Float, g: Float, b: Float, alpha: Float, halo: Float
                    switch entry.kind {
                    case .sea:
                        r = isOcean ? 0.16 : 0.17
                        g = isOcean ? 0.34 : 0.36
                        b = isOcean ? 0.43 : 0.45
                        alpha = isOcean ? 0.46 : 0.44
                        halo = isOcean ? 0.62 : 0.64
                    case .landform:
                        r = 0.27; g = 0.19; b = 0.11
                        alpha = 0.50; halo = 0.78
                    default:
                        r = 0.16; g = 0.33; b = 0.45
                        alpha = 0.44; halo = 0.66
                    }
                    emitCurvedWorldText(
                        entry.text,
                        spine: spine,
                        worldEm: entry.worldEm,
                        minPx: entry.minPx,
                        fillR: r, fillG: g, fillB: b,
                        alpha: alpha,
                        haloStrength: halo, regional: true
                    )
                }
                if !scratchVerts.isEmpty {
                    let byteLen = scratchVerts.count * MemoryLayout<LabelVertex>.stride
                    bakedGeoBuffer = device.makeBuffer(bytes: scratchVerts, length: byteLen, options: .storageModeShared)
                } else {
                    bakedGeoBuffer = nil
                }
                return
            }
            // 后台地名志仍在构建中：先留空等待就绪回调，避免重复烘焙旧静态表
            if geoCompletedKey != geoRequestedKey {
                bakedGeoBuffer = nil
                return
            }
            // 地名志缺失或当前战区无宏观条目时：用同一 RegionalProjection 稳妥回退静态世界山海表
        }

        let w = Double(mapWidth), h = Double(mapHeight)
        let padX = mapWidth * 0.04, padY = mapHeight * 0.05
        func project(_ lon: Double, _ lat: Double) -> (x: Double, y: Double)? {
            if let savedProjection { return savedProjection.point(lon: lon, lat: lat, width: w, height: h) }
            return HistoricalBasemaps.project(lon: lon, lat: lat, region: region, width: w, height: h)
        }
        for feat in Self.worldGeoFeatures {
            // 防止跨日界线太平洋在世界全图外错拉
            if feat.lon0 > 120 && feat.lon2 < -120 && savedProjection?.region != .eastAsiaJapan { continue }
            guard let p0 = project(feat.lon0, feat.lat0), let p1 = project(feat.lon1, feat.lat1),
                  let p2 = project(feat.lon2, feat.lat2) else { continue }
            let x0 = Float(p0.x), y0 = Float(p0.y)
            let x1 = Float(p1.x), y1 = Float(p1.y)
            let x2 = Float(p2.x), y2 = Float(p2.y)
            guard x1 >= padX && x1 <= mapWidth - padX && y1 >= padY && y1 <= mapHeight - padY else { continue }
            let span = hypot(x2 - x0, y2 - y0)
            let minSpan: Float = feat.kind == .strait ? 16.0 : (feat.kind == .river ? 28.0 : 34.0)
            guard span >= minSpan && span <= mapWidth * 0.78 else { continue }

            // 确保从左到右阅读
            let spine = (x0 <= x2)
                ? Spine2D(x0: x0, y0: y0, x1: x1, y1: y1, x2: x2, y2: y2)
                : Spine2D(x0: x2, y0: y2, x1: x1, y1: y1, x2: x0, y2: y0)

            let charCount = max(2, feat.name.count)
            let maxEm: Float
            let minPx: Float
            let r: Float, g: Float, b: Float, alpha: Float
            switch feat.kind {
            case .ocean:
                maxEm = 18.0; minPx = 7.5
                r = 0.16; g = 0.34; b = 0.43; alpha = 0.46
            case .sea:
                maxEm = 12.5; minPx = 7.0
                r = 0.17; g = 0.36; b = 0.45; alpha = 0.44
            case .strait:
                maxEm = 7.6; minPx = 8.2
                r = 0.18; g = 0.37; b = 0.46; alpha = 0.42
            case .mountain:
                maxEm = 10.8; minPx = 8.0
                r = 0.25; g = 0.17; b = 0.10; alpha = 0.56
            case .river:
                maxEm = 8.8; minPx = 8.4
                r = 0.16; g = 0.32; b = 0.44; alpha = 0.46
            }
            let worldEm = min(maxEm, max(4.2, span / Float(charCount) * 0.46))
            emitCurvedWorldText(
                feat.name,
                spine: spine,
                worldEm: worldEm,
                minPx: minPx,
                fillR: r, fillG: g, fillB: b,
                alpha: alpha,
                haloStrength: feat.kind == .mountain ? 0.78 : 0.62, regional: true
            )
        }
        if !scratchVerts.isEmpty {
            let byteLen = scratchVerts.count * MemoryLayout<LabelVertex>.stride
            bakedGeoBuffer = device.makeBuffer(bytes: scratchVerts, length: byteLen, options: .storageModeShared)
        } else {
            bakedGeoBuffer = nil
        }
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
        // LabelBox units are ten times the font point unit (also used by
        // NativeView). Older snapshots without a spine use the same extent.
        let halfW = max(unit * 1.4, box.width * (unit * 10) * 0.46)
        return Spine2D(
            x0: box.x - ca * halfW, y0: box.y - sa * halfW,
            x1: box.x, y1: box.y,
            x2: box.x + ca * halfW, y2: box.y + sa * halfW
        )
    }

    func setNations(map: WorldMap, animated: Bool) {
        let unit = Float(MapLayers.fontUnit)
        var fresh: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float, fit: NationFit?)] = []
        nationMap = map
        fresh.reserveCapacity(map.meta.labels.count)
        // A separated island or enclave may have its own box. Choose the
        // largest available interior once, independently of the current pan.
        var main = [Int: Int]()
        for (i, box) in map.meta.labels.enumerated() where map.meta.nations.indices.contains(box.nation) {
            if let j = main[box.nation] {
                let other = map.meta.labels[j]
                if other.width * other.height >= box.width * box.height { continue }
            }
            main[box.nation] = i
        }
        for (i, box) in map.meta.labels.enumerated() where main[box.nation] == i {
            let n = map.meta.nations[box.nation]
            let shown = MapLayers.stateLabel(n.name, full: fullNames)
            guard !shown.isEmpty else { continue }
            func fittedEm(_ text: String) -> Float {
                let width = max(0.6, measureTextEmWidth(text))
                let size = MapLayers.labelFontSize(box: box, emWidth: width, emHeight: 1.05) * unit
                // A global map on a phone can shrink to 0.20×. Lift the old
                // 25–40pt ceiling only where both axes of the interior permit.
                let room = min(box.width * 10 * unit / width, box.height * 10 * unit / 1.05)
                return max(size, min(52, size * 2.20, room))
            }
            let size = fittedEm(shown)
            let spine = makeSpine(box: box, unit: unit)
            // The compact form comes from the same catalog as the user's short-name setting.
            // No clipping, prefix extraction or arbitrary shortening of an unknown name.
            let brief = MapLayers.stateLabel(n.name, full: false)
            let compact = !brief.isEmpty && brief != shown && brief.count < shown.count ? brief : ""
            let compactSize = compact.isEmpty ? size : fittedEm(compact)
            let fit = NationFit(owner: box.nation, brief: compact, briefEm: compactSize)
            fresh.append((shown, box.x, box.y, size, box.angle ?? 0, spine, 5.1, fit))
        }
        applyNationItems(fresh, animated: animated)
    }

    func setGroups(_ groups: [GroupLabel], animated: Bool) {
        let unit = Float(MapLayers.fontUnit)
        var fresh: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float, fit: NationFit?)] = []
        nationMap = nil
        fresh.reserveCapacity(groups.count)
        for g in groups {
            guard !g.name.isEmpty else { continue }
            let emW = measureTextEmWidth(g.name)
            let size = MapLayers.labelFontSize(box: g.box, emWidth: max(0.6, emW), emHeight: 1.05)
            let spine = makeSpine(box: g.box, unit: unit)
            fresh.append((g.name, g.box.x, g.box.y, size * unit, g.box.angle ?? 0, spine, 5.8, nil))
        }
        applyNationItems(fresh, animated: animated)
    }

    private func applyNationItems(_ freshRaw: [(text: String, x: Float, y: Float, mapEm: Float, angle: Float, spine: Spine2D, minPt: Float, fit: NationFit?)], animated: Bool) {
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
                        animStart: now, animDuration: 0, minPoints: f.minPt, alpha: 1, fit: f.fit
                    ))
                } else {
                    let dur: CFTimeInterval = animated ? 0.35 : 0
                    next.append(NationItem(
                        text: f.text,
                        x: curPos.x, y: curPos.y, mapEm: curPos.em, angle: curPos.angle,
                        targetX: f.x, targetY: f.y, targetEm: f.mapEm, targetAngle: f.angle,
                        startX: curPos.x, startY: curPos.y, startEm: curPos.em, startAngle: curPos.angle,
                        startSpine: curPos.spine, targetSpine: f.spine,
                        animStart: now, animDuration: dur, minPoints: f.minPt, alpha: 1, fit: f.fit
                    ))
                }
            } else {
                next.append(NationItem(
                    text: f.text,
                    x: f.x, y: f.y, mapEm: f.mapEm, angle: f.angle,
                    targetX: f.x, targetY: f.y, targetEm: f.mapEm, targetAngle: f.angle,
                    startX: f.x, startY: f.y, startEm: f.mapEm, startAngle: f.angle,
                    startSpine: f.spine, targetSpine: f.spine,
                    animStart: now, animDuration: 0, minPoints: f.minPt, alpha: 1, fit: f.fit
                ))
            }
        }
        if !overviewNationIndices.isEmpty {
            let previousVisible = Set(overviewNationIndices)
            var remapped = [Int]()
            remapped.reserveCapacity(overviewNationIndices.count)
            for (newIdx, match) in matches.enumerated() {
                if let oldIdx = match.reuse, previousVisible.contains(oldIdx) {
                    remapped.append(newIdx)
                }
            }
            overviewNationIndices = remapped
        }
        nationItems = next
        nationalMotionEnds = next.reduce(0.0) { end, item in
            item.animDuration > 0 ? max(end, item.animStart + item.animDuration) : end
        }
        cityFrame = nil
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
        drawnEmblems.clear()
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
            neighbours: for ox in -radius...radius {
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
                            if reqScale >= (c.isCapital ? 5.2 : 14.0) { break neighbours }
                        }
                    }
                }
            }
            if c.isCapital { reqScale = min(reqScale, 5.2) }
            let idx = placed.count
            placed.append((c.x, c.y, c.halfWPx, c.halfHPx))
            grid[cellKey(gx, gy), default: []].append(idx)
            let tier: MapLODLayout.CityTier = c.isCapital ? .capital : (c.isSeat ? .provinceSeat : .county)
            result.append(CityItem(text: c.text, chars: Array(c.text), x: c.x, y: c.y, isCapital: c.isCapital, tier: tier, province: c.province, revealScale: reqScale, priority: c.priority,
                                   cachedTotalAdv: Self.estimateTextEmWidth(c.text)))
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
        tierIndex = CityLabelIndex(result.map { ($0.tier, $0.province) })
        cityViewport = CityViewport(points: result.map { (Double($0.x), Double($0.y)) },
                                    width: Double(map.width), height: Double(map.height))
        cityTextGrid = MapLODLayout.SpatialGrid()
        cityFrame = nil
        cityNeedsFrame = false
        cityPreferredAnchors.removeAll(keepingCapacity: true)
        cityStickyIds.removeAll(keepingCapacity: true)
        cityLabelAlphas.removeAll(keepingCapacity: true)
        lastCityDrawTime = 0
    }

    func visibleNationSnapshot() -> [String: Float] {
        var out: [String: Float] = [:]
        for (idx, n) in nationItems.enumerated() where n.alpha > 0.01 {
            if !overviewNationIndices.contains(idx) { continue }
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
            cityFrame = nil
            bakedGeoDirty = true
            troopGlyphCache.removeAll(keepingCapacity: true)
            geoDetailGlyphs.removeAll(keepingCapacity: true)
            for i in cityItems.indices {
                cityItems[i].cachedGlyphs = nil
                cityItems[i].cachedTotalAdv = Self.estimateTextEmWidth(cityItems[i].text)
            }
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
                    .strokeWidth: 8.5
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
    func flushMipmapsIfNeeded(commandBuffer: MTLCommandBuffer, now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        guard atlasDirtyMipmaps, !isInteracting else { return false }
        let elapsed = now - lastMipmapFlushAt
        guard lastMipmapFlushAt == 0 || dirtyGlyphCount >= 16 || elapsed >= 0.28 else { return false }
        dirtyGlyphCount = 0
        lastMipmapFlushAt = now
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            // Wait for a real redraw. Repeated allocation failures must not wake an idle map.
            blitUnavailable = true
            return false
        }
        blitUnavailable = false
        blit.generateMipmaps(for: atlasTexture)
        blit.endEncoding()
        atlasDirtyMipmaps = false
        return true
    }

    // A blit recorded into an uncommitted frame never reaches the GPU.
    func retryMipmapFlush() {
        atlasDirtyMipmaps = true
        lastMipmapFlushAt = 0
    }

    /// 距离下一次合并 Mipmap 刷新所需的等待时间（0 表示下一帧即可立即刷）。
    func mipmapFlushDelay(now: CFTimeInterval = CACurrentMediaTime()) -> CFTimeInterval {
        guard atlasDirtyMipmaps, !isInteracting else { return 0 }
        if lastMipmapFlushAt == 0 || dirtyGlyphCount >= 16 { return 0 }
        return max(0, 0.28 - (now - lastMipmapFlushAt))
    }

    // MARK: - Curved World-Space Bezier Emission (HOI4 / AoH3 Spine Typography)

    private static func enclosing(_ first: MapLODLayout.ScreenRect?, _ next: MapLODLayout.ScreenRect) -> MapLODLayout.ScreenRect {
        guard let first else { return next }
        return .init(minX: min(first.minX, next.minX), maxX: max(first.maxX, next.maxX),
                     minY: min(first.minY, next.minY), maxY: max(first.maxY, next.maxY))
    }

    /// 沿 3 点二次贝塞尔脊线逐字按弧长均匀排布并切线旋转，输出世界坐标顶点。
    private func emitCurvedWorldText(
        _ text: String,
        spine: Spine2D,
        worldEm: Float,
        minPx: Float,
        fillR: Float, fillG: Float, fillB: Float,
        alpha: Float,
        haloStrength: Float,
        regional: Bool = false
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
        guard !entries.isEmpty, entries.count == text.count else { return }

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

        // Leave the unused ends of a long spine empty. Tracking follows the
        // lettering rather than the territorial span.
        let count = entries.count
        let letterSpacingEm: Float = regional ? 0.08 : (count <= 3 ? 0.055 : 0.028)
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

        let textMode: Float = regional ? 2 : 2.25
        let firstVertex = scratchVerts.count
        var bounds: MapLODLayout.ScreenRect?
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
                let box = MapLODLayout.ScreenRect(
                    minX: min(p00.0, p10.0, p01.0, p11.0), maxX: max(p00.0, p10.0, p01.0, p11.0),
                    minY: min(p00.1, p10.1, p01.1, p11.1), maxY: max(p00.1, p10.1, p01.1, p11.1))
                if regional {
                    bounds = Self.enclosing(bounds, box)
                } else {
                    nationInk.append(WorldInk(box: box, em: effEm, minPx: minPx))
                }

                let v00 = LabelVertex(worldX: p00.0, worldY: p00.1, pxX: 0, pxY: 0, uvX: g.u0, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: textMode, worldEm: effEm, minPx: minPx)
                let v10 = LabelVertex(worldX: p10.0, worldY: p10.1, pxX: 0, pxY: 0, uvX: g.u1, uvY: g.v0, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: textMode, worldEm: effEm, minPx: minPx)
                let v01 = LabelVertex(worldX: p01.0, worldY: p01.1, pxX: 0, pxY: 0, uvX: g.u0, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: textMode, worldEm: effEm, minPx: minPx)
                let v11 = LabelVertex(worldX: p11.0, worldY: p11.1, pxX: 0, pxY: 0, uvX: g.u1, uvY: g.v1, fillR: fillR, fillG: fillG, fillB: fillB, alpha: alpha, haloA: haloStrength, mode: textMode, worldEm: effEm, minPx: minPx)

                scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
                scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
            }
            cursorS += advW + letterSpacingEm * effEm
        }
        if let bounds {
            macroInk.append((firstVertex..<scratchVerts.count, WorldInk(box: bounds, em: effEm, minPx: minPx)))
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
        let aspect = (hPx > 4 ? wPx : -wPx) / hPx
        let x0 = cxPx - wPx * 0.5, x1 = cxPx + wPx * 0.5
        let y0 = cyPx - hPx * 0.5, y1 = cyPx + hPx * 0.5
        let v00 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y0, uvX: 0, uvY: 0, fillR: r, fillG: g, fillB: b, alpha: a, haloA: aspect, mode: 1, worldEm: 0, minPx: 0)
        let v10 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y0, uvX: 1, uvY: 0, fillR: r, fillG: g, fillB: b, alpha: a, haloA: aspect, mode: 1, worldEm: 0, minPx: 0)
        let v01 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x0, pxY: y1, uvX: 0, uvY: 1, fillR: r, fillG: g, fillB: b, alpha: a, haloA: aspect, mode: 1, worldEm: 0, minPx: 0)
        let v11 = LabelVertex(worldX: worldX, worldY: worldY, pxX: x1, pxY: y1, uvX: 1, uvY: 1, fillR: r, fillG: g, fillB: b, alpha: a, haloA: aspect, mode: 1, worldEm: 0, minPx: 0)
        scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
        scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
    }

    // MARK: - Shared map annotations

    /// Called before the first type pass. A hidden HUD, a change of overlay,
    /// or a changed roster must never reuse obstacles from the preceding frame.
    func beginAnnotations(camera: MapCamera, viewport: CGSize, icon: Float, revision: UInt64,
                          markers: Bool, military: Bool, numbers: Bool) -> Bool {
        let frame = TroopFrame(camera: camera, viewport: viewport, iconPixels: icon, reveal: revealAlpha,
                               individuals: markers, totals: military, priorityOnly: numbers,
                               interacting: labelHUD.visible, revision: revision, glyphGeneration: geoRevision)
        if annotationFrame == frame && annotationLayout.currentHUD == labelHUD { return false }
        if annotationFrame?.camera != camera || annotationFrame?.viewport != viewport {
            projectionDirty = true
        }
        annotationFrame = frame
        annotationLayout.begin()
        return true
    }

    func refreshAnnotationHUD(viewport: CGSize) {
        annotationFrame = nil
        annotationLayout.begin()
        endAnnotations(viewport: viewport)
    }

    func allowsFloat(_ rect: CGRect) -> Bool {
        annotationLayout.allowsFloat(rect)
    }

    func markUnit(x: Float, y: Float, size: Float, viewport: CGSize, badge: Bool) {
        annotationLayout.marker(x: x, y: y, size: size, viewport: viewport, badge: badge)
    }

    func endAnnotations(viewport: CGSize) {
        if annotationLayout.finish(viewport: viewport, chrome: labelHUD) {
            projectionDirty = true
            cityFrame = nil
            troopFrame = nil
        }
    }

    /// Test glyph interiors only when the political geometry changes. The
    /// picker is shared with the map, but ownership comes from the latest map.
    private func fitsTerritory(_ owner: Int, from start: Int, relaxed: Bool = false) -> Bool {
        guard let map = nationMap, let picker = nationPicker else { return true }
        func owns(_ x: Float, _ y: Float) -> Bool {
            guard let i = picker.cell(atX: x, y: y), map.province.indices.contains(i),
                  map.elevation.indices.contains(i), map.isLand(i) else { return false }
            let province = Int(map.province[i])
            return map.meta.provinces.indices.contains(province) && map.meta.provinces[province].nation == owner
        }
        var insideCount = 0, totalCount = 0
        for i in start..<nationInk.count {
            let glyph = nationInk[i], box = glyph.box
            let x = (box.minX + box.maxX) * 0.5, y = (box.minY + box.maxY) * 0.5
            if relaxed {
                totalCount += 1
                if owns(x, y) { insideCount += 1 }
                continue
            }
            let d = glyph.em * 0.28
            if !owns(x, y) || !owns(x-d, y) || !owns(x+d, y) || !owns(x, y-d) || !owns(x, y+d) { return false }
        }
        if relaxed {
            return MapClutterPolicy.nationTerritoryAccepts(insideCount: insideCount, totalCount: totalCount, relaxed: true)
        }
        return true
    }

    private func bakeNationRuns(now: CFTimeInterval) {
        enum FitMode { case strict, relaxed, fallback }
        nationRuns.removeAll(keepingCapacity: true)
        scratchVerts.removeAll(keepingCapacity: true)
        nationInk.removeAll(keepingCapacity: true)
        for (idx, item) in nationItems.enumerated() {
            let st = currentNationState(item, now: now)
            func emit(_ text: String, em: Float, mode: FitMode) -> Bool {
                let vertexStart = scratchVerts.count
                let halfSpan = em * Float(text.count + 1) * 0.6
                let lines = MapLODLayout.buildNationLabelLines(
                    text: text, centerX: st.x, centerY: st.y, angle: st.angle, worldEm: em,
                    spineX0: mode == .fallback ? st.x - halfSpan : st.spine.x0, spineY0: st.spine.y0,
                    spineX1: st.spine.x1, spineY1: st.spine.y1,
                    spineX2: mode == .fallback ? st.x + halfSpan : st.spine.x2, spineY2: st.spine.y2,
                    layout: mode == .fallback ? .horizontal : labelLayout)
                nationInk.removeAll(keepingCapacity: true)
                for ln in lines {
                    let before = scratchVerts.count
                    emitCurvedWorldText(ln.text,
                        spine: Spine2D(x0: ln.x0, y0: ln.y0, x1: ln.x1, y1: ln.y1, x2: ln.x2, y2: ln.y2),
                        worldEm: em * ln.emScale, minPx: item.minPoints,
                        fillR: 0.105, fillG: 0.076, fillB: 0.052, alpha: item.alpha, haloStrength: 0.82)
                    guard scratchVerts.count > before else {
                        scratchVerts.removeSubrange(vertexStart...)
                        return false
                    }
                }
                guard let first = nationInk.first else { return false }
                if mode != .fallback, let fit = item.fit, !fitsTerritory(fit.owner, from: 0, relaxed: mode == .relaxed) {
                    scratchVerts.removeSubrange(vertexStart...)
                    return false
                }
                var box = first.box, smallest = first.em
                for ink in nationInk.dropFirst() {
                    box = Self.enclosing(box, ink.box)
                    smallest = min(smallest, ink.em)
                }
                nationRuns.append(.init(index: idx, text: text, vertices: vertexStart..<scratchVerts.count,
                                        ink: .init(box: box, em: smallest, minPx: first.minPx)))
                return true
            }
            func trySizes(_ text: String, base: Float) {
                if emit(text, em: base, mode: .strict) || emit(text, em: base * 0.87, mode: .strict)
                    || emit(text, em: base * 0.72, mode: .strict) || emit(text, em: base * 0.87, mode: .relaxed) { return }
                _ = emit(text, em: base * 0.72, mode: .relaxed)
            }
            let runStart = nationRuns.count
            let base = st.em * nameScale
            trySizes(item.text, base: base)
            if let fit = item.fit, !fit.brief.isEmpty {
                let brief = fit.briefEm * nameScale
                trySizes(fit.brief, base: brief)
                if nationRuns.count == runStart {
                    _ = emit(fit.brief, em: brief * 0.68, mode: .fallback)
                }
            } else if nationRuns.count == runStart {
                _ = emit(item.text, em: base * 0.68, mode: .fallback)
            }
        }
        nationInk.removeAll(keepingCapacity: true)
    }

    private func projectNationRuns(camera: MapCamera, viewport: CGSize) {
        let previous = Set(overviewNationIndices)
        let priorRuns = Set(acceptedNations.map { $0.vertices.lowerBound })
        overviewNationIndices.removeAll(keepingCapacity: true)
        acceptedNations.removeAll(keepingCapacity: true)
        nationGrid.clear()
        let scale = Float(camera.scale)
        if let lens = lensBounds, !lens.isEmpty, !lens.isInfinite, !lens.isNull {
            nationGrid.insert(.init(minX: Float(lens.minX), maxX: Float(lens.maxX),
                                    minY: Float(lens.minY), maxY: Float(lens.maxY)))
        }
        if let selectedProvince, let nearby = tierIndex.visible(scale: 0, selection: selectedProvince) {
            for idx in nearby {
                let city = cityItems[idx], anchor = SIMD2(city.x, city.y)
                let origin = modelLabels[anchor].map { models[$0].center } ?? lakeCenters[anchor] ?? anchor
                let pt = camera.toScreen(x: Double(origin.x), y: Double(origin.y),
                                         viewport: (Double(viewport.width), Double(viewport.height)))
                let x = Float(pt.x), y = Float(pt.y)
                nationGrid.insert(.init(minX: x-22, maxX: x+22, minY: y-18, maxY: y+18))
            }
        }
        var seen = Set<String>()
        let safe = annotationLayout.safeRect
        let portraitFit = portraitOverview.active && viewport.height > viewport.width
        func place(_ run: NationRun, edgeBleed: Bool) -> Bool {
            let raw = run.ink.em * scale
            let wasVisible = previous.contains(run.index)
            let minPx = MountainClusterPolicy.pinchMinPixelThreshold(
                baseMinPx: run.ink.minPx, wasVisible: wasVisible, interacting: isInteracting)
            guard raw > minPx, raw < 176 else { return false }
            let box = MapAnnotationLayout.screenBounds(run.ink.box, camera: camera, viewport: viewport)
            if !edgeBleed && portraitFit && (box.minY < safe.minY + 4 || box.maxY > safe.maxY - 4) { return false }
            // A few points of entry hysteresis protect a complete name on a
            // moving edge. Its position stays fixed to the territorial spine.
            guard annotationLayout.allowsNation(box, padding: wasVisible ? 0 : 4, allowEdgeBleed: edgeBleed),
                  !nationGrid.overlaps(box), seen.insert(run.text).inserted else { return false }
            nationGrid.insert(box)
            acceptedNations.append(.init(vertices: run.vertices, box: box))
            overviewNationIndices.append(run.index)
            return true
        }
        // Both variants are baked and territory-checked. Never let an almost
        // transparent full title occupy a slot that could hold a clear short name.
        // Group runs per nation and preserve already-visible nations first so
        // stationary war updates cannot blink a displayed title out and back.
        var groups: [(title: NationRun, brief: NationRun?)] = []
        groups.reserveCapacity(nationRuns.count)
        var i = 0
        while i < nationRuns.count {
            let title = nationRuns[i]
            i += 1
            if i < nationRuns.count, nationRuns[i].index == title.index {
                groups.append((title, nationRuns[i]))
                i += 1
            } else {
                groups.append((title, nil))
            }
        }
        func tryGroup(_ group: (title: NationRun, brief: NationRun?)) {
            if portraitOverview.limitsNames && acceptedNations.count >= portraitOverview.nameLimit { return }
            guard let brief = group.brief else {
                if !place(group.title, edgeBleed: false) { _ = place(group.title, edgeBleed: true) }
                return
            }
            let preferBrief = MapAnnotationLayout.prefersBrief(title: group.title.ink.em * scale,
                brief: brief.ink.em * scale, hadBrief: priorRuns.contains(brief.vertices.lowerBound))
            for edgeBleed in [false, true] {
                if place(preferBrief ? brief : group.title, edgeBleed: edgeBleed)
                    || place(preferBrief ? group.title : brief, edgeBleed: edgeBleed) { break }
            }
        }
        if !previous.isEmpty {
            for group in groups where previous.contains(group.title.index) {
                tryGroup(group)
            }
        }
        for group in groups where !previous.contains(group.title.index) {
            tryGroup(group)
        }
        if !previous.isEmpty && acceptedNations.count > 1 {
            let order = acceptedNations.indices.sorted { overviewNationIndices[$0] < overviewNationIndices[$1] }
            acceptedNations = order.map { acceptedNations[$0] }
            overviewNationIndices = order.map { overviewNationIndices[$0] }
        }
        cityFrame = nil
        projectionDirty = false
    }

    func drawNations(
        encoder: MTLRenderCommandEncoder,
        commandBuffer: MTLCommandBuffer,
        uniforms: inout MapRenderer.Uniforms,
        camera: MapCamera,
        viewport: CGSize,
        now: CFTimeInterval
    ) {
        if portraitOverview.showsRegionalNames && revealAlpha > 0.01 { rebuildBakedGeoBufferIfNeeded() }
        guard revealAlpha > 0.01, !nationItems.isEmpty else {
            acceptedNations.removeAll(keepingCapacity: true)
            overviewNationIndices.removeAll(keepingCapacity: true)
            nationGrid.clear()
            projectionDirty = true
            return
        }
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1)
        let animating = now < nationalMotionEnds
        if animating || bakedNationDirty || (bakedNationBuffer == nil && !nationRuns.isEmpty) {
            bakeNationRuns(now: now)
            projectionDirty = true
            bakedNationDirty = animating
            if !submit(pool: bakedNationPool, encoder: encoder, commandBuffer: commandBuffer,
                       uniforms: &uniforms, params: &params, drawCount: 0) {
                nationRuns.removeAll(keepingCapacity: true)
                bakedNationDirty = true
            }
        }
        if projectionDirty { projectNationRuns(camera: camera, viewport: viewport) }
        guard !acceptedNations.isEmpty, let buffer = bakedNationBuffer else { return }
        bindBuffer(buffer, encoder: encoder, uniforms: &uniforms, params: &params)
        var start = 0, end = 0
        for run in acceptedNations {
            if run.vertices.lowerBound != end {
                if end > start { encoder.drawPrimitives(type: .triangle, vertexStart: start, vertexCount: end-start) }
                start = run.vertices.lowerBound
            }
            end = run.vertices.upperBound
        }
        if end > start { encoder.drawPrimitives(type: .triangle, vertexStart: start, vertexCount: end-start) }
        bakedNationPool.recordRead(in: commandBuffer)
    }

    // MARK: - Render Pass 2: v17.7.0 4-Level LOD Adaptive Vector City Emblems + 8-Direction Smart Zero-Overlap Labels

    private func emitCityEmblem(worldX: Float, worldY: Float, radiusPx: Float, mode: Float, alpha: Float,
                                province: Int, projected: SIMD2<Float>) {
        let half = radiusPx * 1.08
        // Match labelFragment's outer ink circles, not the whole glyph quad.
        let rim: Float = mode == 6 ? 0.92 : (mode == 7 ? 0.76 : 0.68)
        if alpha > 0.004 { drawnEmblems.add(province,at:projected,radius:half*rim) }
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
        showSummits: Bool = false,
        armyObstacles: [MapLODLayout.ScreenRect] = []
    ) {
        // Only a successful submission during this frame can obscure regional names.
        hasTroopBadges = false
        siegeMarkerFrame = nil
        cityNeedsFrame = false
        let hasCities = (showCities || showIcons) && !cityItems.isEmpty
        let summits = showSummits && showCities && legendDensity != .minimal && camera.scale > 5.5
        if summits { prepareSummitsIfNeeded() }
        let hasRegional = portraitOverview.showsRegionalNames && ((!macroInk.isEmpty && bakedGeoBuffer != nil) ||
            (showCities && preparedRegionalFeatures?.detail.isEmpty == false) || (summits && !terrainLabels.isEmpty))
        guard revealAlpha > 0.01, hasCities || hasRegional else {
            drawnEmblems.clear()
            macroRuns.removeAll(keepingCapacity: true)
            detailRuns.removeAll(keepingCapacity: true)
            resetCityTextGrid()
            geoTextGrid.clear()
            for box in annotationLayout.masks { cityTextGrid.insert(box) }
            for run in acceptedNations { cityTextGrid.insert(run.box) }
            if cityFrame != nil || !cityStickyIds.isEmpty {
                cityFrame = nil
                cityStickyIds.removeAll(keepingCapacity: true)
                cityLabelAlphas.removeAll(keepingCapacity: true)
            }
            return
        }

        let now = CACurrentMediaTime()
        let dt = lastCityDrawTime > 0 ? Float(min(0.12, max(0.008, now - lastCityDrawTime))) : 0.016
        lastCityDrawTime = now

        let scale = Float(camera.scale)
        let vpW = Float(viewport.width)
        let vpH = Float(viewport.height)
        let halfScreenW = vpW * 0.5
        let halfScreenH = vpH * 0.5
        let e = camera.halfExtents(width: Double(vpW), height: Double(vpH))
        let cullPad = min(64 as Float, max(16 as Float, 120 / max(0.5, scale)))
        let halfW = Float(e.x) + cullPad
        let halfH = Float(e.y) + cullPad
        let b = SIMD4<Float>(camera.basis)
        func project(_ x: Float, _ y: Float) -> SIMD2<Float> {
            SIMD2(halfScreenW + (b.x*x - b.y*y)*scale, halfScreenH + (b.y*x + b.x*y)*scale*b.z)
        }
        let cx = Float(camera.centerX), cy = Float(camera.centerY)

        // 1) 4 级缩放 LOD（内置滞回带防边界闪烁）
        let lod = MapLODLayout.ZoomLOD.resolve(scale: scale, previous: currentLOD)
        currentLOD = lod
        let frame = CityFrame(basis: b, cx: cx, cy: cy, scale: scale, width: vpW, height: vpH,
                              iconScale: iconScale, nameScale: nameScale, reveal: revealAlpha,
                              selection: selectedProvince, names: showCities, icons: showIcons,
                              summits: summits,
                              layout: labelLayout, density: legendDensity, lod: lod,
                              geoRevision: geoRevision)
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1.0)
        if cityFrame == frame {
            if cityVertexCount == 0 { return }
            if let buffer = cityPool.buffer {
                drawBuffer(buffer, count: cityVertexCount, pool: cityPool, encoder: encoder,
                           commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
                return
            }
        }
        cityFrame = nil
        drawnEmblems.begin(camera,width:vpW,height:vpH)
        resetCityTextGrid()
        geoTextGrid.clear()
        macroRuns.removeAll(keepingCapacity: true)
        detailRuns.removeAll(keepingCapacity: true)
        scratchVerts.removeAll(keepingCapacity: true)
        var needsLayout = false

        // 2) 用当前实际字框，包含国名双行、缩字和过渡帧。投影与 clip() 的旋转和俯仰一致。
        var preoccupied = [MapLODLayout.ScreenRect]()
        preoccupied.reserveCapacity(acceptedNations.count + annotationLayout.markers.count + 16)
        for box in annotationLayout.masks {
            preoccupied.append(box)
            cityTextGrid.insert(box)
            geoTextGrid.insert(box)
        }
        for box in annotationLayout.markers {
            preoccupied.append(box)
            geoTextGrid.insert(box)
        }
        for box in armyObstacles {
            preoccupied.append(box)
            geoTextGrid.insert(box)
        }
        for run in acceptedNations {
            preoccupied.append(run.box)
            cityTextGrid.insert(run.box)
            geoTextGrid.insert(run.box)
        }
        if let lens = lensBounds, !lens.isEmpty, lens.intersects(CGRect(origin:.zero, size:viewport)) {
            let box = MapLODLayout.ScreenRect(minX: Float(lens.minX), maxX: Float(lens.maxX),
                                              minY: Float(lens.minY), maxY: Float(lens.maxY))
            preoccupied.append(box)
            cityTextGrid.insert(box)
        }
        func projectedInk(_ ink: WorldInk) -> MapLODLayout.ScreenRect? {
            let box = ink.box
            guard ink.em * scale > ink.minPx, box.maxX >= cx - halfW, box.minX <= cx + halfW,
                  box.maxY >= cy - halfH, box.minY <= cy + halfH else { return nil }
            let p = project((box.minX + box.maxX) * 0.5 - cx, (box.minY + box.maxY) * 0.5 - cy)
            let dx = (box.maxX - box.minX) * scale * 0.5
            let dy = (box.maxY - box.minY) * scale * 0.5
            let w = abs(b.x * dx) + abs(b.y * dy) + 1.5
            let h = (abs(b.y * dx) + abs(b.x * dy)) * abs(b.z) + 1.5
            guard p.x + w >= 0, p.x - w <= vpW, p.y + h >= 0, p.y - h <= vpH else { return nil }
            guard p.x - w >= 0, p.x + w <= vpW, p.y - h >= 0, p.y + h <= vpH else { return nil }
            return .init(minX: p.x-w, maxX: p.x+w, minY: p.y-h, maxY: p.y+h)
        }
        var boundsByCity: [SIMD2<Float>: MapLODLayout.ScreenRect] = [:]
        if portraitOverview.showsHarbours && showIcons && !landmarkInstances.isEmpty && HarbourDetail.opacity(at: camera.scale) > 0.02 {
            let k = HarbourDetail.landmarkScale(scale)
            let center = SIMD2(cx, cy)
            let blend = HarbourPin.blend(scale)
            func reserve(_ feature: MapRenderer.GPULandmarkInstance) {
                let delta = feature.worldPos + feature.reserved * blend - center
                if abs(delta.x) > halfW || abs(delta.y) > halfH { return }
                let box = HarbourDetail.footprint(anchor: project(delta.x, delta.y), offset: feature.offset,
                                                  radius: feature.radius, magnification: k)
                if box.maxX < 0 || box.minX > vpW || box.maxY < 0 || box.minY > vpH { return }
                cityTextGrid.insert(box)
                if showCities {
                    preoccupied.append(box)
                    let prior = boundsByCity[feature.worldPos] ?? box
                    boundsByCity[feature.worldPos] = .init(minX: min(box.minX, prior.minX), maxX: max(box.maxX, prior.maxX),
                                                          minY: min(box.minY, prior.minY), maxY: max(box.maxY, prior.maxY))
                }
            }
            if let visible = landmarkViewport?.candidates(x: cx, y: cy, halfWidth: halfW, halfHeight: halfH, blend: blend) {
                for i in visible { reserve(landmarkInstances[i]) }
            } else {
                for feature in landmarkInstances { reserve(feature) }
            }
        }

        // 3) 筛选视锥内城池并按 v19.0.0 高倍缩放门槛绘制统一圆形微章（远中景通透不挡视角！）
        var candidates = [MapLODLayout.CityCandidate]()
        candidates.reserveCapacity(min(cityItems.count, 240))
        func fontSize(_ c: CityItem) -> Float {
            if c.isCapital { return portraitOverview.active ? 8.8 : min(12.6, max(9.8, 9.2 + scale * 0.65)) }
            return c.tier == .provinceSeat
                ? min(11.0, max(8.8, 8.4 + scale * 0.44))
                : min(10.0, max(8.2, 7.8 + scale * 0.34))
        }

        // The opening view may carry a few capital dots and names. Retain
        // that small set as the ordinary emblem fade catches up after zooming in.
        let showFew = portraitOverview.active || (portraitOverview.limitsNames && scale < 0.98)
        var farCapitalSlots = legendDensity == .minimal ? 1 : (vpW < 500 ? 3 : 5)
        func emblemAlpha(_ c: CityItem, selected: Bool) -> Float {
            let normal = MapLODLayout.cityEmblemAlpha(tier: c.tier, scale: scale, selected: selected)
            return showFew && c.isCapital ? max(0.78, normal) : normal
        }
        let displayed = hasCities ? (tierIndex.visible(scale: showFew ? 1 : portraitOverview.cityScale(scale), selection: selectedProvince)
            ?? cityViewport.candidates(x: cx, y: cy, halfWidth: halfW, halfHeight: halfH))
            : (tierIndex.visible(scale: 0, selection: selectedProvince) ?? [])
        for idx in displayed {
            let c = cityItems[idx]
            let isSel = (selectedProvince != nil && c.province == selectedProvince)
            if abs(c.x - cx) > halfW || abs(c.y - cy) > halfH { continue }
            let anchor = SIMD2(c.x,c.y)
            let model = modelLabels[anchor].map { models[$0] }
            let origin = model?.center ?? lakeCenters[anchor] ?? anchor
            let projected = project(origin.x - cx, origin.y - cy)
            let sx = projected.x, sy = projected.y
            // A generous scalar is only a cheap offscreen rejection. Label
            // spacing and troop obstacles use the projected pieces below.
            let margin = model.map { max(24, 9 * $0.factor * scale) } ?? 24
            if !isSel && (sx < -margin || sx > vpW + margin || sy < -margin || sy > vpH + margin) { continue }

            let emFade = emblemAlpha(c, selected: isSel)
            let emblemR = MapLODLayout.adaptiveEmblemRadiusPx(tier: c.tier, scale: scale, iconScale: iconScale)
            let edge = emblemR + 1.5
            let pin = MapLODLayout.ScreenRect(minX: sx-edge, maxX: sx+edge, minY: sy-edge, maxY: sy+edge)
            let pinFits = annotationLayout.allows(pin) && !cityTextGrid.overlaps(pin)
            if !isSel && model == nil && !pinFits { continue }
            if showFew && !isSel {
                guard c.isCapital, farCapitalSlots > 0 else { continue }
                farCapitalSlots -= 1
            }
            if isSel && hasRegional {
                let radius = max(8, emblemR + 3)
                geoTextGrid.insert(.init(minX: sx - radius, maxX: sx + radius, minY: sy - radius, maxY: sy + radius))
            }
            let site = model.flatMap { footprint($0, at: projected, scale: scale, basis: b) }
            if let site {
                cityTextGrid.insert(site.district)
                if let quay = site.waterfront { cityTextGrid.insert(quay) }
            }
            if showIcons && emFade > 0.02 && model == nil && pinFits {
                // 全剧本统一圆点微章（6=统一都城星环, 7=统一州治双环圆点, 5=郡县微点）
                let emMode: Float = (c.tier == .capital) ? 6.0 : (c.tier == .provinceSeat ? 7.0 : 5.0)
                emitCityEmblem(worldX: origin.x, worldY: origin.y, radiusPx: emblemR, mode: emMode,
                               alpha: emFade * revealAlpha, province: c.province, projected: projected)
                // 兵力与军团数的避让对象包含城标本身，即使城名被关闭也保留命中空间。
                cityTextGrid.insert(pin)
                if !c.isCapital && !isSel { preoccupied.append(pin) }
            }

            if showCities {
                // 城名显隐与城标高倍门槛严格对齐：远中景仅显国都，放大至近景（>=2.05）再渐现州治、特写（>=3.20）再现郡县
                if !isSel && emFade <= 0.04 { continue }
                let effReveal = isSel ? 0.0 : c.revealScale
                if !isSel && scale < effReveal * 0.72 && !c.isCapital && lod < .l3Theater { continue }
                let fontPx = fontSize(c)
                let textW = c.cachedTotalAdv * fontPx
                candidates.append(MapLODLayout.CityCandidate(
                    id: idx,
                    screenX: sx,
                    screenY: sy,
                    textWidthPx: textW + 4.0,
                    textHeightPx: fontPx * 1.18,
                    emblemRadiusPx: showIcons ? emblemR : 2.0,
                    tier: c.tier,
                    priority: Float(c.priority),
                    forceShow: isSel,
                    landmarkBounds: boundsByCity[anchor], settlement: site
                ))
            }
        }

        // 4) 8 方位动态网格无重叠城名排布 + 稳态锚点记忆 + 平滑 Alpha 过渡（彻底消灭文字闪烁！）
        var newGlyphBudget = isInteracting ? 0 : 12
        if showCities && !candidates.isEmpty {
            let placed = MapLODLayout.placeLabels(
                candidates: candidates,
                preoccupied: preoccupied,
                viewportWidth: vpW,
                viewportHeight: vpH,
                lod: lod,
                density: legendDensity,
                clearancePx: 6.5,
                preferredAnchors: cityPreferredAnchors,
                stickyIds: cityStickyIds, order: &cityOrder
            )
            var nextSticky = Set<Int>()
            nextSticky.reserveCapacity(placed.count)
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
                    if incomplete {
                        needsLayout = true
                        if !isInteracting { cityNeedsFrame = true }
                        continue
                    }
                    // 字形装好后再以真实字宽做一次避让。
                    needsLayout = true
                    cityNeedsFrame = true
                    if built.count > 1 { adv += spacing * Float(built.count - 1) }
                    cityItems[idx].cachedGlyphs = built
                    cityItems[idx].cachedTotalAdv = adv
                }
                guard let entries = cityItems[idx].cachedGlyphs, !entries.isEmpty else { continue }
                let fontPx = fontSize(c)
                let isSel = (selectedProvince != nil && c.province == selectedProvince)
                let targetFade = emblemAlpha(c, selected: isSel)
                let prevA = cityLabelAlphas[idx] ?? (isSel ? 1.0 : 0.0)
                let smoothA = isSel ? 1.0 : min(targetFade, prevA + fadeStep)
                cityLabelAlphas[idx] = smoothA
                if smoothA < targetFade { cityNeedsFrame = true }
                guard smoothA > 0.02 else { continue }
                cityTextGrid.insert(pl.rect)

                let r: Float = c.isCapital ? 0.305 : 0.141
                let g: Float = c.isCapital ? 0.208 : 0.114
                let b: Float = c.isCapital ? 0.082 : 0.090
                let anchor = SIMD2(c.x,c.y)
                let origin = modelLabels[anchor].map { models[$0].center } ?? lakeCenters[anchor] ?? anchor
                emitGlyphEntries(
                    entries,
                    totalAdv: cityItems[idx].cachedTotalAdv,
                    worldX: origin.x, worldY: origin.y,
                    pxOffsetX: pl.offsetX, pxOffsetY: pl.offsetY,
                    fontSizePx: fontPx,
                    letterSpacingEm: spacing,
                    fillR: r, fillG: g, fillB: b,
                    alpha: smoothA * revealAlpha,
                    haloStrength: showFew ? 0.55 : 0.82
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

        // 5) 山海整名与国名、点选、城名等实占范围相交即让位。近景江河接着排在同一网格中。
        cityVertexCount = scratchVerts.count
        // 大山系在近景变成横跨整屏的水印。淡出后切换到同一地名志、同一地理锚点的小字。
        let compactNames = showCities && savedProjection != nil && preparedRegionalFeatures?.macro.isEmpty == false
        macroOpacity = compactNames ? 1 - MetalLabelTerrain.fade(scale, from: 5.5, to: 8) : 1
        if portraitOverview.showsRegionalNames && bakedGeoBuffer != nil && macroOpacity > 0.02 {
            for label in macroInk {
                guard let box = projectedInk(label.ink), !cityTextGrid.overlaps(box), !geoTextGrid.overlaps(box) else { continue }
                macroRuns.append(RegionalRun(vertices: label.vertices, box: box))
                geoTextGrid.insert(box)
            }
        }
        if portraitOverview.showsRegionalNames, showCities, savedProjection != nil, let features = preparedRegionalFeatures {
            emitDetailRegionalGeoLabels(
                features.detail, compact: scale > 8 ? features.macro : [],
                cx: cx, cy: cy,
                halfW: halfW, halfH: halfH,
                scale: scale,
                vpW: vpW, vpH: vpH,
                project: project,
                newGlyphBudget: &newGlyphBudget,
                needsLayout: &needsLayout
            )
        }
        if summits && scale > 6 && !terrainLabels.isEmpty {
            emitSummits(cx: cx, cy: cy, halfW: halfW, halfH: halfH, scale: scale,
                        vpW: vpW, vpH: vpH, project: project)
        }

        // 上传一次。先画城名与城徽，江河共享同一缓冲区的后半段，等军牌实际落位再决定是否绘制。
        let uploaded = submit(pool: cityPool, encoder: encoder, commandBuffer: commandBuffer,
                              uniforms: &uniforms, params: &params, drawCount: cityVertexCount)
        if !uploaded {
            drawnEmblems.clear()
            detailRuns.removeAll(keepingCapacity: true)
        }
        if uploaded && !cityNeedsFrame && !needsLayout {
            cityFrame = frame
        }
    }

    /// 无地名的山顶只用地形图的空心三角记号，沿用山口墨色。点选仍落在原地图地块。
    private func emitSummits(cx: Float, cy: Float, halfW: Float, halfH: Float, scale: Float,
                             vpW: Float, vpH: Float, project: (Float, Float) -> SIMD2<Float>) {
        guard let symbol = glyphs["△"] ?? (isInteracting ? nil : ensureGlyph("△")) else { return }
        var remaining = legendDensity == .detailed ? 10 : 6
        let entries = [symbol]
        terrainLabels.visible(x: cx, y: cy, halfWidth: halfW, halfHeight: halfH) { peak in
            let fade = MetalLabelTerrain.summitAlpha(at: scale, elevation: peak.elevation)
            guard fade > 0.03 else { return true }
            let p = project(peak.x - cx, peak.y - cy)
            guard p.x >= 12, p.x <= vpW - 12, p.y >= 12, p.y <= vpH - 12 else { return true }
            let box = MapLODLayout.ScreenRect(minX: p.x - 11, maxX: p.x + 11, minY: p.y - 11, maxY: p.y + 11)
            guard !geoTextGrid.overlaps(box), !cityTextGrid.overlaps(box) else { return true }
            let start = scratchVerts.count
            emitGlyphEntries(entries, totalAdv: symbol.advanceEm, worldX: peak.x, worldY: peak.y,
                             pxOffsetX: 0, pxOffsetY: 0, fontSizePx: 15, letterSpacingEm: 0,
                             fillR: 0.30, fillG: 0.21, fillB: 0.13, alpha: fade * 0.78 * revealAlpha,
                             haloStrength: 0.92)
            if scratchVerts.count > start {
                detailRuns.append(.init(vertices: start..<scratchVerts.count, box: box))
                geoTextGrid.insert(box)
                remaining -= 1
            }
            return remaining > 0
        }
    }

    /// v42.1.8 近景江河/湖泊/海域/海峡分级避让绘制：
    /// - 先避让国名、选区、山海与城池，再由 drawRegionalLabels 按当帧军牌实占范围筛选。
    /// - 河流沿 `RegionalFeatureLabels` 拟合的真实局部河线切线逐字排布，旋转视角自动保持左→右正向可读。
    private func emitDetailRegionalGeoLabels(
        _ detail: [RegionalFeatureLabels.Entry],
        compact: [RegionalFeatureLabels.Entry],
        cx: Float, cy: Float,
        halfW: Float, halfH: Float,
        scale: Float,
        vpW: Float, vpH: Float,
        project: (Float, Float) -> SIMD2<Float>,
        newGlyphBudget: inout Int,
        needsLayout: inout Bool
    ) {
        guard scale >= 1.15 else { return }
        let dioramaFade = 1 - 0.18 * MetalLabelTerrain.fade(scale, from: 12, to: 22)

        let maxVisible = max(8, Int((26.0 * legendDensity.budgetMultiplier).rounded()))
        var placedCount = 0

        for i in 0..<(detail.count + compact.count) {
            guard placedCount < maxVisible else { break }
            let entry = i < detail.count ? detail[i] : compact[i - detail.count]
            guard scale >= entry.minScale else { continue }
            let fadeIn = entry.isMacro ? MetalLabelTerrain.fade(scale, from: 8, to: 10)
                : MetalLabelTerrain.fade(scale, from: entry.minScale, to: entry.minScale + 0.55)
            guard fadeIn > 0.02 else { continue }
            let pad: Float = entry.hasPath ? max(24, entry.spine.span * 0.6) : 0
            if abs(entry.x - cx) > halfW + pad || abs(entry.y - cy) > halfH + pad { continue }

            let spacingEm: Float = entry.kind == .river ? 0.14 : 0.07
            let glyphBundle: (entries: [GlyphEntry], totalAdv: Float)
            if let cached = geoDetailGlyphs[entry.id] {
                glyphBundle = cached
            } else {
                var built: [GlyphEntry] = []
                built.reserveCapacity(entry.text.count)
                var adv: Float = 0
                var incomplete = false
                for ch in entry.text {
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
                if incomplete {
                    needsLayout = true
                    if !isInteracting { cityNeedsFrame = true }
                    continue
                }
                guard !built.isEmpty else { continue }
                if built.count > 1 { adv += spacingEm * Float(built.count - 1) }
                let bundle = (entries: built, totalAdv: adv)
                geoDetailGlyphs[entry.id] = bundle
                glyphBundle = bundle
                needsLayout = true
                cityNeedsFrame = true
            }

            let r: Float, g: Float, b: Float, baseAlpha: Float, haloStrength: Float, fontPx: Float
            switch entry.kind {
            case .river:
                r = 0.15; g = 0.33; b = 0.46
                baseAlpha = 0.72; haloStrength = 0.84
                fontPx = min(10.8, max(8.2, 7.6 + scale * 0.48))
            case .lake, .sea, .strait:
                r = 0.16; g = 0.35; b = 0.46
                baseAlpha = 0.68; haloStrength = 0.80
                fontPx = min(11.0, max(8.2, 7.8 + scale * 0.46))
            case .landform, .pass:
                r = 0.30; g = 0.21; b = 0.13
                baseAlpha = 0.68; haloStrength = 0.82
                fontPx = min(11.2, max(8.4, 8.0 + scale * 0.44))
            default:
                r = 0.22; g = 0.24; b = 0.26
                baseAlpha = 0.62; haloStrength = 0.78
                fontPx = min(10.4, max(8.2, 7.6 + scale * 0.42))
            }
            let alpha = baseAlpha * fadeIn * dioramaFade * revealAlpha
            guard alpha > 0.02 else { continue }

            let anchorScreen = project(entry.x - cx, entry.y - cy)
            guard anchorScreen.x.isFinite && anchorScreen.y.isFinite else { continue }

            let totalW = glyphBundle.totalAdv * fontPx
            let firstVertex = scratchVerts.count
            var drewCurved = false

            if entry.hasPath {
                let s = entry.spine
                var p0 = project(s.x0 - cx, s.y0 - cy)
                let p1 = project(s.x1 - cx, s.y1 - cy)
                var p2 = project(s.x2 - cx, s.y2 - cy)
                if p0.x > p2.x { swap(&p0, &p2) }

                let steps = 12
                var arcLen = [Float](repeating: 0, count: steps + 1)
                var prev = p0
                for i in 1...steps {
                    let t = Float(i) / Float(steps)
                    let u = 1.0 - t
                    let cur = u * u * p0 + 2 * u * t * p1 + t * t * p2
                    arcLen[i] = arcLen[i - 1] + hypot(cur.x - prev.x, cur.y - prev.y)
                    prev = cur
                }
                let curveLen = arcLen[steps]
                // 整串（含原字距）放不下就水平排，不能让末几个字都被夹到曲线端点。
                if curveLen.isFinite && curveLen >= max(18.0, totalW) {
                    var effSpacingEm = spacingEm
                    let count = glyphBundle.entries.count
                    let gaps = Float(max(0, count - 1))
                    if count > 1 && curveLen > totalW * 1.18 {
                        let baseRawW = totalW - spacingEm * gaps * fontPx
                        let idealW = min(curveLen * 0.82, max(totalW, baseRawW * 1.48))
                        let extra = (idealW - baseRawW) / Float(count - 1) / max(1.0, fontPx)
                        effSpacingEm = max(spacingEm, min(0.38, extra))
                    }
                    let effTotalW = totalW + (effSpacingEm - spacingEm) * gaps * fontPx
                    let startS = max(0, (curveLen - effTotalW) * 0.5)

                    @inline(__always)
                    func sampleScreenCurve(atArc sRaw: Float) -> (pt: SIMD2<Float>, ca: Float, sa: Float) {
                        let clamped = max(0, min(curveLen, sRaw))
                        var lo = 0
                        while lo < steps - 1 && arcLen[lo + 1] < clamped { lo += 1 }
                        let seg = max(1e-5, arcLen[lo + 1] - arcLen[lo])
                        let frac = max(0, min(1, (clamped - arcLen[lo]) / seg))
                        let t = (Float(lo) + frac) / Float(steps)
                        let u = 1.0 - t
                        let pt = u * u * p0 + 2 * u * t * p1 + t * t * p2
                        var tangent = 2 * u * (p1 - p0) + 2 * t * (p2 - p1)
                        let len = max(1e-5, hypot(tangent.x, tangent.y))
                        tangent /= len
                        if tangent.x < 0 { tangent = -tangent }
                        let ang = max(-0.74, min(0.74, atan2(tangent.y, tangent.x)))
                        return (pt, cos(ang), sin(ang))
                    }

                    struct PendingGlyph {
                        let g: GlyphEntry
                        let q00: SIMD2<Float>
                        let q10: SIMD2<Float>
                        let q01: SIMD2<Float>
                        let q11: SIMD2<Float>
                        let box: MapLODLayout.ScreenRect
                    }

                    var pending: [PendingGlyph] = []
                    pending.reserveCapacity(count)
                    var cursorS = startS
                    var blocked = false
                    let margin: Float = 3.5

                    for g in glyphBundle.entries {
                        let advW = g.advanceEm * fontPx
                        if g.u1 > g.u0 {
                            let sample = sampleScreenCurve(atArc: cursorS + advW * 0.5)
                            let qw = g.widthEm * fontPx
                            let qh = g.heightEm * fontPx
                            let bx = g.bearingXEm * fontPx
                            let lx0 = -advW * 0.5 - bx
                            let lx1 = lx0 + qw
                            let ly0 = -qh * 0.5
                            let ly1 = qh * 0.5
                            let ca = sample.ca, sa = sample.sa

                            @inline(__always)
                            func toScreen(_ lx: Float, _ ly: Float) -> SIMD2<Float> {
                                SIMD2(sample.pt.x + lx * ca - ly * sa, sample.pt.y + lx * sa + ly * ca)
                            }
                            let q00 = toScreen(lx0, ly0)
                            let q10 = toScreen(lx1, ly0)
                            let q01 = toScreen(lx0, ly1)
                            let q11 = toScreen(lx1, ly1)
                            let minX = min(min(q00.x, q10.x), min(q01.x, q11.x)) - margin
                            let maxX = max(max(q00.x, q10.x), max(q01.x, q11.x)) + margin
                            let minY = min(min(q00.y, q10.y), min(q01.y, q11.y)) - margin
                            let maxY = max(max(q00.y, q10.y), max(q01.y, q11.y)) + margin

                            if minX < 4 || maxX > vpW - 4 || minY < 4 || maxY > vpH - 4 {
                                blocked = true
                                break
                            }
                            let rect = MapLODLayout.ScreenRect(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
                            if cityTextGrid.overlaps(rect) || geoTextGrid.overlaps(rect) {
                                blocked = true
                                break
                            }
                            pending.append(PendingGlyph(g: g, q00: q00, q10: q10, q01: q01, q11: q11, box: rect))
                        }
                        cursorS += advW + effSpacingEm * fontPx
                    }

                    if !blocked && !pending.isEmpty {
                        var bounds: MapLODLayout.ScreenRect?
                        for item in pending {
                            geoTextGrid.insert(item.box)
                            bounds = Self.enclosing(bounds, item.box)
                            let o00 = item.q00 - anchorScreen
                            let o10 = item.q10 - anchorScreen
                            let o01 = item.q01 - anchorScreen
                            let o11 = item.q11 - anchorScreen
                            let v00 = LabelVertex(worldX: entry.x, worldY: entry.y, pxX: o00.x, pxY: o00.y, uvX: item.g.u0, uvY: item.g.v0, fillR: r, fillG: g, fillB: b, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                            let v10 = LabelVertex(worldX: entry.x, worldY: entry.y, pxX: o10.x, pxY: o10.y, uvX: item.g.u1, uvY: item.g.v0, fillR: r, fillG: g, fillB: b, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                            let v01 = LabelVertex(worldX: entry.x, worldY: entry.y, pxX: o01.x, pxY: o01.y, uvX: item.g.u0, uvY: item.g.v1, fillR: r, fillG: g, fillB: b, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                            let v11 = LabelVertex(worldX: entry.x, worldY: entry.y, pxX: o11.x, pxY: o11.y, uvX: item.g.u1, uvY: item.g.v1, fillR: r, fillG: g, fillB: b, alpha: alpha, haloA: haloStrength, mode: 0, worldEm: 0, minPx: 0)
                            scratchVerts.append(v00); scratchVerts.append(v10); scratchVerts.append(v01)
                            scratchVerts.append(v01); scratchVerts.append(v10); scratchVerts.append(v11)
                        }
                        if let bounds {
                            detailRuns.append(RegionalRun(vertices: firstVertex..<scratchVerts.count, box: bounds))
                        }
                        placedCount += 1
                        drewCurved = true
                    } else if blocked {
                        continue
                    }
                }
            }

            if !drewCurved {
                let hw = totalW * 0.5 + 4.0
                let hh = fontPx * 0.62 + 3.5
                let minX = anchorScreen.x - hw
                let maxX = anchorScreen.x + hw
                let minY = anchorScreen.y - hh
                let maxY = anchorScreen.y + hh
                guard minX >= 4 && maxX <= vpW - 4 && minY >= 4 && maxY <= vpH - 4 else { continue }
                let rect = MapLODLayout.ScreenRect(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
                if cityTextGrid.overlaps(rect) || geoTextGrid.overlaps(rect) { continue }
                geoTextGrid.insert(rect)
                emitGlyphEntries(
                    glyphBundle.entries,
                    totalAdv: glyphBundle.totalAdv,
                    worldX: entry.x, worldY: entry.y,
                    pxOffsetX: 0, pxOffsetY: 0,
                    fontSizePx: fontPx,
                    letterSpacingEm: spacingEm,
                    fillR: r, fillG: g, fillB: b,
                    alpha: alpha,
                    haloStrength: haloStrength
                )
                if scratchVerts.count > firstVertex {
                    detailRuns.append(RegionalRun(vertices: firstVertex..<scratchVerts.count, box: rect))
                }
                placedCount += 1
            }
        }
    }

    // MARK: - Render Pass 3: GPU Troop Count Pills & Commander Flags (120Hz Zero-Lag Lock!)

    struct TroopBadgeInput {
        let key: String
        let worldX: Float
        let worldY: Float
        let spreadPxX: Float
        let spreadPxY: Float
        let sx: Float
        let sy: Float
        var text: String
        var ratio: Float
        let nationColor: RGB?
        let priority: Int

        var barColor: RGB {
            if ratio < 0.25 { return RGB(0.84, 0.24, 0.18) }
            if ratio < 0.48 { return RGB(0.88, 0.68, 0.22) }
            return nationColor ?? RGB(0.32, 0.66, 0.36)
        }
    }
    private var troopOccupiedGrid = MapLODLayout.SpatialGrid(cellSize: 36)
    private var singleBadgeHits: [(rect: CGRect, key: String)] = []
    private var aboveLastFrame = Set<String>()
    private var aboveThisFrame = Set<String>()
    private var hasTroopBadges = false
    var troopLayout = TroopSummaryLayout()
    struct TroopFrame: Equatable {
        let camera: MapCamera
        let viewport: CGSize
        let iconPixels, reveal: Float
        let individuals, totals, priorityOnly, interacting: Bool
        let revision, glyphGeneration: UInt64
        var clusterRadius: Float = 24
    }
    private var troopFrame: TroopFrame?
    private var troopVertexCount = 0

    // Even with an unchanged camera, new city placements can displace the pills.
    private func resetCityTextGrid() {
        obstacleRevision &+= 1
        troopFrame = nil
        siegeMarkerFrame = nil
        cityTextGrid.clear()
    }

    func clearTroopBadges(retainingSides: Bool = false) {
        if retainingSides { swap(&aboveLastFrame, &aboveThisFrame) }
        else { aboveLastFrame.removeAll(keepingCapacity: true) }
        aboveThisFrame.removeAll(keepingCapacity: true)
        singleBadgeHits.removeAll(keepingCapacity: true)
        troopFrame = nil
        siegeMarkerFrame = nil
        troopVertexCount = 0
        hasTroopBadges = false
        troopOccupiedGrid.clear()
        troopLayout.clear()
    }

    // A returned frame needs projection and layout. A cache hit still binds and
    // draws the same vertices, keeping taps and regional occlusion in lockstep.
    func beginTroopPass(individuals: Bool, totals: Bool, priorityOnly: Bool, revision: UInt64,
                        encoder: MTLRenderCommandEncoder, commandBuffer: MTLCommandBuffer,
                        uniforms: inout MapRenderer.Uniforms, camera: MapCamera,
                        viewport: CGSize, iconPixels: Float) -> TroopFrame? {
        guard revealAlpha > 0.95, individuals || totals || priorityOnly else { clearTroopBadges(); return nil }
        let frame = TroopFrame(camera: camera, viewport: viewport, iconPixels: iconPixels, reveal: revealAlpha,
                               individuals: individuals, totals: totals, priorityOnly: priorityOnly, interacting: isInteracting,
                               revision: revision, glyphGeneration: troopGlyphCache.generation,
                               clusterRadius: totals ? troopLayout.clusterRadius : 24)
        if frame == troopFrame, troopVertexCount > 0, let buffer = troopPool.buffer {
            var params = PassParams(revealAlpha: revealAlpha, nameScale: 1)
            drawBuffer(buffer, count: troopVertexCount, pool: troopPool, encoder: encoder,
                       commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
            hasTroopBadges = true
            return nil
        }
        clearTroopBadges(retainingSides: true)
        return frame
    }

    // 军标和数字分开占位。未显示兵力、靠近边缘的军标也不能被邻军的数字盖住。
    // 调用方使用和点选相同的当帧坐标、散开量与选中尺寸。
    func reserveTroopMarker(x: Float, y: Float, size: Float, viewport: CGSize) {
        let w = Float(viewport.width), h = Float(viewport.height)
        guard size.isFinite, size > 0, x.isFinite, y.isFinite, w.isFinite, h.isFinite else { return }
        let halfW = size * 0.58, halfH = size * 0.5
        let left = max(0, x - halfW), right = min(w, x + halfW)
        let top = max(0, y - halfH), bottom = min(h, y + halfH)
        guard left < right, top < bottom else { return }
        troopOccupiedGrid.insert(.init(minX: left, maxX: right, minY: top, maxY: bottom))
    }

    private var siegeMarkerFrame: TroopFrame?
    var combatObstacles: TroopFrame? {
        hasTroopBadges ? (troopFrame ?? annotationFrame) : (siegeMarkerFrame ?? annotationFrame)
    }

    /// Even when the player hides numbers or no badge made the LOD cut,
    /// reserve the actual siege markers for the defence and pressure labels.
    /// This frame never advertises badge hit targets or cached glyph vertices.
    func reserveUnbadgedSieges(_ markers: [SiegeMarker.Projection], camera: MapCamera,
                               viewport: CGSize, icon iconSize: @autoclosure () -> Float, revision: UInt64) {
        siegeMarkerFrame = nil
        guard !hasTroopBadges, !markers.isEmpty else { return }
        let icon = iconSize()
        let vp = (width: Double(viewport.width), height: Double(viewport.height))
        for projection in markers {
            guard let spread = projection.offset else { continue }
            let point = camera.toScreen(x: Double(projection.position.x), y: Double(projection.position.y), viewport: vp)
            let size = projection.selected ? icon * 1.3 : icon
            reserveTroopMarker(x: Float(point.x) + spread.x * size, y: Float(point.y) + spread.y * size,
                               size: size, viewport: viewport)
            if siegeMarkerFrame == nil {
                siegeMarkerFrame = TroopFrame(camera: camera, viewport: viewport, iconPixels: icon, reveal: revealAlpha,
                                              individuals: false, totals: false, priorityOnly: false, interacting: isInteracting,
                                              revision: revision, glyphGeneration: troopGlyphCache.generation)
            }
        }
    }

    func overlapsTroops(_ rect: CGRect) -> Bool {
        guard combatObstacles != nil else { return false }
        let area = rect.insetBy(dx: -2, dy: -2)
        guard !area.isNull, !area.isInfinite, !area.isEmpty else { return false }
        let box = MapLODLayout.ScreenRect(minX: Float(area.minX), maxX: Float(area.maxX),
                                          minY: Float(area.minY), maxY: Float(area.maxY))
        return troopOccupiedGrid.overlaps(box) || cityTextGrid.overlaps(box) || geoTextGrid.overlaps(box)
    }

    func troopGroup(at point: CGPoint, camera: MapCamera, viewport: CGSize) -> [String]? {
        guard hasTroopBadges, let frame = troopFrame, camera == frame.camera, viewport == frame.viewport,
              frame.glyphGeneration == troopGlyphCache.generation,
              point.x.isFinite, point.y.isFinite else { return nil }
        if let group = troopLayout.hit(at: point) { return group }
        guard let hit = singleBadgeHits.first(where: { $0.rect.contains(point) }) else { return nil }
        return [hit.key]
    }

    func drawTroopBadges(
        _ items: [TroopBadgeInput],
        frame: TroopFrame,
        encoder: MTLRenderCommandEncoder,
        commandBuffer: MTLCommandBuffer,
        uniforms: inout MapRenderer.Uniforms
    ) {
        guard revealAlpha > 0.95, !items.isEmpty else { return }
        let individuals = frame.individuals, iconPixels = frame.iconPixels, viewport = frame.viewport
        var complete = true
        let denseRadius = MapAnnotationLayout.denseClusterRadius(
            scale: frame.camera.scale, military: frame.individuals, visibleUnits: items.count)
        let groups = troopLayout.collect(radius: max(frame.clusterRadius, denseRadius))
        guard individuals || frame.priorityOnly || !groups.isEmpty else { return }
        scratchVerts.removeAll(keepingCapacity: true)
        let vpHalfW = Float(viewport.width) * 0.5
        let vpHalfH = Float(viewport.height) * 0.5
        // ensureGlyph can empty the atlas in the middle of a digit run.
        // Never submit or recache UVs from both sides of a rollover.
        let generation = troopGlyphCache.generation
        // 优先选中与交战，再试合计，最后是未被成功合并的普通牌。
        let top = (individuals || frame.priorityOnly) ? items.reduce(0) { max($0, $1.priority) } + 1 : 1
        for phase in stride(from: top, through: individuals ? 0 : 1, by: -1) {
            let priority = max(0, phase - 1)
            let summary = phase == 1
            for i in 0..<(summary ? groups.count : items.count) {
                let index = summary ? groups[i].anchor : i
                if !summary && (items[index].priority != priority || (phase == 0 && troopLayout.contains(index))) { continue }
                var it = items[index]
                if summary {
                    it.text = troopLayout.label(groups[i].count)
                    it.ratio = Float(groups[i].count) / Float(groups[i].capacity)
                }
                let sx = it.sx, sy = it.sy
                let fontPx: Float = 10.5
                let cached: (entries: [GlyphEntry], widthEm: Float)
                if let hit = troopGlyphCache.lookup(it.text) {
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
                    guard generation == troopGlyphCache.generation else {
                        scratchVerts.removeAll(keepingCapacity: true)
                        clearTroopBadges()
                        return
                    }
                    if allReady && !entries.isEmpty {
                        troopGlyphCache.store(it.text, (entries, max(0.5, wEm)))
                    }
                    guard allReady, !entries.isEmpty else { complete = false; continue }
                    cached = (entries, max(0.5, wEm))
                }
                let textW = cached.widthEm * fontPx
                let pillW = max(30, textW + 10)
                let pillH: Float = 16
                let markerSize = it.priority == 2 ? iconPixels * 1.3 : iconPixels
                // A selected neighbour occupies 1.3 times the icon height.
                // Leave room for it even when both armies share the same anchor.
                let clearance = max(iconPixels * 0.65, markerSize * 0.56)
                let padding: Float = summary ? 0 : MapAnnotationLayout.mountainBadgePadding(
                    visibleUnits: items.count, military: frame.individuals, priority: it.priority)
                let extraWidth = max(0, padding - 3)
                let extraHeight = max(0, padding - 2)
                guard let dy = MapLODLayout.placeTroopBadge(
                    x: sx, y: sy, lift: clearance + 9.5 + extraHeight * 0.5,
                    width: pillW + extraWidth, height: pillH + extraHeight,
                    viewportWidth: vpHalfW * 2, viewportHeight: vpHalfH * 2,
                    cities: cityTextGrid, badges: &troopOccupiedGrid, extraTiers: priority,
                    preferAbove: aboveLastFrame.contains(it.key)
                ) else { continue }
                if dy < 0 { aboveThisFrame.insert(it.key) }
                let rect = CGRect(x: CGFloat(sx - pillW * 0.5), y: CGFloat(sy + dy - pillH * 0.5),
                                  width: CGFloat(pillW), height: CGFloat(pillH))
                if summary {
                    troopLayout.placed(groups[i], rect: rect, ids: groups[i].members.map { items[$0].key })
                } else if !it.key.isEmpty {
                    singleBadgeHits.append((rect, it.key))
                }
                let pxX = it.spreadPxX
                let pxY = it.spreadPxY + dy

                // 上方留给兵力数字，下方为独立的兵力刻度。底轨始终保留，便于比较残部。
                emitPill(worldX: it.worldX, worldY: it.worldY, cxPx: pxX, cyPx: pxY, wPx: pillW, hPx: pillH, r: 0.978, g: 0.964, b: 0.935, a: 0.93 * revealAlpha)
                do {
                    let trackW = max(12, pillW - 10)
                    let trackY = pxY + 5.5
                    let barW = max(0.6, trackW * min(1, it.ratio))
                    let barX = pxX - (trackW - barW) * 0.5
                    let bar = it.barColor
                    emitPill(worldX: it.worldX, worldY: it.worldY, cxPx: pxX, cyPx: trackY, wPx: trackW, hPx: 1.8, r: 0.67, g: 0.59, b: 0.45, a: 0.52 * revealAlpha)
                    emitPill(worldX: it.worldX, worldY: it.worldY, cxPx: barX, cyPx: trackY, wPx: barW, hPx: 1.8, r: bar.r * 0.79, g: bar.g * 0.76, b: bar.b * 0.72, a: revealAlpha)
                }
                // 保持与战况批注一致的暖纸底、松烟字，国色只用于纸签下沿的细刻度。
                if !cached.entries.isEmpty {
                    emitGlyphEntries(
                        cached.entries,
                        totalAdv: cached.widthEm,
                        worldX: it.worldX, worldY: it.worldY,
                        pxOffsetX: pxX, pxOffsetY: pxY - 1.35,
                        fontSizePx: fontPx,
                        letterSpacingEm: 0.0,
                        fillR: 0.123, fillG: 0.091, fillB: 0.064,
                        alpha: revealAlpha,
                        haloStrength: 0.0
                    )
                }
            }
        }
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1.0)
        hasTroopBadges = !scratchVerts.isEmpty && submit(pool: troopPool, encoder: encoder,
            commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
        guard hasTroopBadges else { clearTroopBadges(); return }
        troopFrame = frame
        // Partial layouts remain clickable where drawn. Retry missing glyphs next frame.
        troopVertexCount = complete ? scratchVerts.count : 0
    }

    /// 地名按完整名字让开当帧军牌。相邻可见区段合并提交，移动军团无需重排或重传城名和地名。
    private func visibleRanges(_ runs: [RegionalRun], draw: (Range<Int>) -> Void) {
        var start = 0, end = 0
        for run in runs {
            if hasTroopBadges && troopOccupiedGrid.overlaps(run.box) { continue }
            if run.vertices.lowerBound != end {
                if end > start { draw(start..<end) }
                start = run.vertices.lowerBound
            }
            end = run.vertices.upperBound
        }
        if end > start { draw(start..<end) }
    }

    /// 每帧在可选军牌通道之后调用。远景使用原静态缓冲，近景使用城名缓冲尾部。
    func drawRegionalLabels(encoder: MTLRenderCommandEncoder, commandBuffer: MTLCommandBuffer,
                            uniforms: inout MapRenderer.Uniforms) {
        guard revealAlpha > 0.01, !bakedGeoDirty, !macroRuns.isEmpty || !detailRuns.isEmpty else { return }
        var params = PassParams(revealAlpha: revealAlpha, nameScale: 1)
        func draw(_ range: Range<Int>) {
            encoder.drawPrimitives(type: .triangle, vertexStart: range.lowerBound, vertexCount: range.count)
        }
        if !macroRuns.isEmpty, let buffer = bakedGeoBuffer {
            params.revealAlpha = revealAlpha * macroOpacity
            bindBuffer(buffer, encoder: encoder, uniforms: &uniforms, params: &params)
            visibleRanges(macroRuns, draw: draw)
        }
        if !detailRuns.isEmpty, let buffer = cityPool.buffer {
            params.revealAlpha = revealAlpha
            bindBuffer(buffer, encoder: encoder, uniforms: &uniforms, params: &params)
            visibleRanges(detailRuns, draw: draw)
            cityPool.recordRead(in: commandBuffer)
        }
    }

    /// 返回当前活跃国名标签的稳定键与透明度（供 CI `ShotTour` 连续帧国名稳定性校验读取）。
    func nameFrame() -> [String: Float] {
        visibleNationSnapshot()
    }

    @discardableResult
    private func submit(pool: MapBufferPool, encoder: MTLRenderCommandEncoder, commandBuffer: MTLCommandBuffer,
                        uniforms: inout MapRenderer.Uniforms, params: inout PassParams, drawCount: Int? = nil) -> Bool {
        guard !scratchVerts.isEmpty else { return true }
        let byteLen = scratchVerts.count * MemoryLayout<LabelVertex>.stride
        guard let buf = pool.write(device: device, length: byteLen, capacity: max(2048, byteLen * 3 / 2), { b in
            scratchVerts.withUnsafeBytes { raw in
                if let base = raw.baseAddress { memcpy(b.contents(), base, byteLen) }
            }
        }) else { return false }
        let count = drawCount ?? scratchVerts.count
        if count > 0 {
            drawBuffer(buf, count: count, pool: pool, encoder: encoder,
                       commandBuffer: commandBuffer, uniforms: &uniforms, params: &params)
        }
        return true
    }

    private func drawBuffer(_ buf: MTLBuffer, count: Int, pool: MapBufferPool, encoder: MTLRenderCommandEncoder,
                            commandBuffer: MTLCommandBuffer, uniforms: inout MapRenderer.Uniforms, params: inout PassParams) {
        bindBuffer(buf, encoder: encoder, uniforms: &uniforms, params: &params)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
        pool.recordRead(in: commandBuffer)
    }

    private func bindBuffer(_ buf: MTLBuffer, encoder: MTLRenderCommandEncoder,
                            uniforms: inout MapRenderer.Uniforms, params: inout PassParams) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<MapRenderer.Uniforms>.stride, index: 2)
        encoder.setVertexBytes(&params, length: MemoryLayout<PassParams>.stride, index: 3)
        encoder.setFragmentTexture(atlasTexture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
    }
}
