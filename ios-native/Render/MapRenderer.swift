import UIKit
import MetalKit
import LieguojiCore

/// v16.4.0：三缓冲环形池（3-Slot Triple-Buffered Ring Pool），彻底消除 120Hz ProMotion 连续两帧未完工时的 CPU-GPU 竞态重分配抖动。
final class MapBufferPool {
    private struct Slot {
        let buffer: MTLBuffer
        var lastRead: MTLCommandBuffer?
    }

    private var slots: [Slot?] = [nil, nil, nil]
    private var current = 0
    var buffer: MTLBuffer? { slots[current]?.buffer }

    func write(device: MTLDevice, length: Int, capacity: Int? = nil, _ fill: (MTLBuffer) -> Void) -> MTLBuffer? {
        let safeLength = max(16, length)
        let allocLength = max(safeLength, capacity ?? safeLength)
        let count = slots.count
        var chosenIndex = (current + 1) % count
        // 优先挑选任意一个 GPU 已读完且容量足够的空闲槽位，实现真正的 0 分配复用
        for step in 1..<count {
            let idx = (current + step) % count
            if let slot = slots[idx], slot.buffer.length >= safeLength,
               slot.lastRead == nil || slot.lastRead?.status == .completed || slot.lastRead?.status == .error {
                chosenIndex = idx
                break
            }
        }
        let buffer: MTLBuffer
        if let slot = slots[chosenIndex], slot.buffer.length >= safeLength,
           slot.lastRead == nil || slot.lastRead?.status == .completed || slot.lastRead?.status == .error {
            buffer = slot.buffer
        } else {
            guard let replacement = device.makeBuffer(length: allocLength, options: .storageModeShared) else { return nil }
            buffer = replacement
        }
        fill(buffer)
        slots[chosenIndex] = Slot(buffer: buffer, lastRead: nil)
        current = chosenIndex
        return buffer
    }

    func recordRead(in command: MTLCommandBuffer) {
        slots[current]?.lastRead = command
    }

    func reset() {
        slots = [nil, nil, nil]
        current = 0
    }
}

/// Hardcore single-pass Metal map renderer (Claude lean architecture):
/// sea texture → land cells (1-multiply seasonal tint) → war ink wash & flip sweep →
/// province lines → rivers → ornaments / relief → state borders → city/fort/port icons →
/// carved-lacquer armies & fleets → parchment multiply → precomputed geometric antique scroll mount.
/// Zero offscreen render targets, zero per-pixel noise/SDF heaters, zero dead pipelines.
final class MapRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let cellPipeline: MTLRenderPipelineState
    /// 开卷: GPU generation reveal (sea veil → shore-to-peak ink → state wash from capitals).
    private let revealPipeline: MTLRenderPipelineState
    private let veilPipeline: MTLRenderPipelineState
    /// 易主逐顶点平滑渐变（LieguojiCore.LandFade）。
    private let fadePipeline: MTLRenderPipelineState
    private var previousColors: MTLBuffer?
    private(set) var landFade = LandFade()
    private var fadeOnRecolor = false
    /// 统一单调渲染时钟（秒）。
    let clockStart = CACurrentMediaTime()
    func clock(_ t: CFTimeInterval = CACurrentMediaTime()) -> Float { Float(t - clockStart) }
    /// 本帧时刻（draw 开头取一次，各图层共用；同事务拖拽缩放时由 MapView 钉住同一时刻，确保军队与兵力数字 0px 错位）。
    private(set) var frameTime: CFTimeInterval = CACurrentMediaTime()
    var pinnedFrameTime: CFTimeInterval?
    private var fading: Bool { previousColors != nil && landFade.fading(at: clock()) }
    /// 某顶点此刻显示的陆地颜色（CI 逐帧记录用）。
    func displayedLand(_ v: Int, at t: Float) -> SIMD3<Float> { landFade.shown(v, at: t) }
    /// CI 测量：整帧编码、战争晕染编码、GPU 执行、实际上屏间隔、易主重着色（毫秒）。
    final class FrameProbe { var encode = [Double](), wash = [Double](), gpu = [Double](), presented = [Double](), recolor = [Double](); var lastPresent: CFTimeInterval = 0 }
    static var frameProbe: FrameProbe?
    /// 战争晕染：GPU 墨场（Render/Ink.swift）与易主扫色（Render/Wash.swift）。
    let sweepPipeline: MTLRenderPipelineState
    let inkPipes: InkPipelines
    var ink: InkField?
    var sweep: FlipSweep?
    var washTopology: WashTopology?
    var washBuilding = 0
    var washFrame = WashFrame.empty
    var washEpoch = 0
    var sweepMeshCache: (revision: Int, vertices: MTLBuffer, indices: MTLBuffer, count: Int)?
    let sweepVertexPool = MapBufferPool()
    let sweepIndexPool = MapBufferPool()
    var washCaptures: [Int: (nation: Int, armies: [SIMD2<Float>], time: Float)] = [:]
    var washRegimes: [Int: Float] = [:]
    var washOld: [Float] = []

    private let flatPipeline: MTLRenderPipelineState
    private let riverPipeline: MTLRenderPipelineState
    private let coloredPipeline: MTLRenderPipelineState
    private let deskPipeline: MTLRenderPipelineState
    private let seaPipeline: MTLRenderPipelineState
    private let reliefTilePipeline: MTLRenderPipelineState
    private let multiplyPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    /// v16.3.0：纯 Metal GPU Instanced 战火/围城/封锁/登陆特效管线与零缓冲全屏四季大气管线（彻底取代百层 CoreAnimation 离屏合成）
    private let gpuFxPipeline: MTLRenderPipelineState
    private let gpuWeatherPipeline: MTLRenderPipelineState
    struct GPUFxInstance {
        var worldPos: SIMD2<Float>
        var extra: SIMD2<Float>
        var color: SIMD4<Float>
        var params: SIMD4<Float> // x=kind, y=radiusPx, z=phase, w=intensity
    }
    struct GPUWeatherUniforms {
        var mode: Float
        var intensity: Float
        var time: Float
        var scale: Float
        var viewport: SIMD2<Float>
        var wind: SIMD2<Float>
    }
    private let gpuFxPool = MapBufferPool()
    private var gpuFxBuffer: MTLBuffer?
    private var gpuFxCount: Int = 0
    private var gpuWeatherMode: Float = 0
    private var gpuWeatherIntensity: Float = 0
    private var gpuWeatherActive: Bool = false
    var hasActiveGPUFx: Bool {
        if display.reducedMapFX ?? true { return false }
        return gpuFxCount > 0 || (gpuWeatherActive && gpuWeatherMode > 0.5 && gpuWeatherIntensity > 0.01)
    }
    /// v14.0.0：纯 Metal 世界空间国名/城名/军牌渲染器（零滑屏飘移、与羊皮纸光照原生融合、120Hz 锁死军队）
    let metalLabels: MetalLabelRenderer?
    var troopBadgeTexts: [String: String] = [:]
    var troopBadgeRatios: [String: Float] = [:]
    var troopBadgeColors: [String: RGB] = [:]
    var showTroopBadges = true
    private let landDepthState: MTLDepthStencilState?
    private let seaDepthState: MTLDepthStencilState?
    private let noDepthState: MTLDepthStencilState?
    /// 当前激活的真实地理分区（用于流式挂载 HotPack v6 `ReliefTiles/{region}.lgtr` 8K–16K 卫星地貌瓦片）。
    var activeHistoricalRegion: String = ""
    private var loadedUnitEra: String = ""
    private var loadedUnitRootPath: String = ""

    /// Army icons grouped by unit type: texture, vertex buffer, count, and pool.
    private var units: [(texture: MTLTexture, buffer: MTLBuffer, count: Int, pool: MapBufferPool)] = []
    let positions: MTLBuffer
    private let vertexCount: Int
    private(set) var indices: MTLBuffer
    private(set) var indexCount: Int
    private var colors: MTLBuffer
    private var provinceLines: (buffer: MTLBuffer, count: Int)?
    private var rivers: (buffer: MTLBuffer, count: Int)?
    private var extraRivers: (buffer: MTLBuffer, count: Int)?
    private var relief: (buffer: MTLBuffer, count: Int)?
    private var outlines: (buffer: MTLBuffer, count: Int)?
    private var icons: (buffer: MTLBuffer, count: Int)?
    private var ornaments: (buffer: MTLBuffer, count: Int)?
    private var fineDetail: (buffer: MTLBuffer, count: Int)?
    private var seaLanes: (buffer: MTLBuffer, count: Int)?
    private var portIcons: (buffer: MTLBuffer, count: Int)?
    private lazy var gridLines: (buffer: MTLBuffer, count: Int)? = {
        var m = ColoredMesh()
        let w = self.map.width, h = self.map.height, ink = RGB(hex: 0x3A3027), width = MapLayers.lineWidth * 0.5
        for i in 1..<12 { let x = w * Float(i) / 12; m.polyline([x, 0, x, h], width: width, ink, alpha: 0.28) }
        for j in 1..<8 { let y = h * Float(j) / 8; m.polyline([0, y, w, y], width: width, ink, alpha: j == 4 ? 0.42 : 0.28) }
        return self.buffer(m.vertices, stride: 6)
    }()
    private var seaLaneKey: [SIMD2<Float>] = []
    private var forts: (buffer: MTLBuffer, count: Int)?
    private var fortKey: [SIMD2<Float>] = []
    private var holyKey: [SIMD2<Float>] = []
    private var seaSource: [UInt8] = []
    private var seaMask: [UInt8] = []
    private var coastRefined = false
    /// 博物馆级御览手卷矢量装裱画框（24 段 Phong 紫檀滚轴 + 碧玉葫芦轴头 + 鎏金回纹包角 + 云锦菱格 + 45° 斜接柔影，任意倍缩放纤毫毕现）。
    private var scrollFrameMesh: (buffer: MTLBuffer, count: Int)?
    private var sea: MTLTexture?
    private let parchment: MTLTexture?
    private let paperDetail: MTLTexture?
    private let sampler: MTLSamplerState?
    private let repeatSampler: MTLSamplerState?
    private let mirrorSampler: MTLSamplerState?
    private(set) var map: WorldMap { didSet { revealFields = nil; revealFieldData = nil; coastInk = nil } }
    private var coastInk: (buffer: MTLBuffer, count: Int)?
    private(set) var nationColors: [RGB]
    private(set) var tint: [Int: RGB] = [:]
    private(set) var fills: [RGB]?
    private(set) var viewKey = ""
    var camera: MapCamera
    var onDraw: ((CFTimeInterval) -> Void)?
    private(set) var mode: MapMode = .political
    private(set) var highlight: Int?
    /// 四时节气相位（0..1，负数表示未启用）；在 CPU 预算出 RGB 系数传入 Uniform，片元零三角函数运算。
    var seasonPhase: Float = -1

    struct Uniforms {
        var viewport: SIMD2<Float>
        var center: SIMD2<Float>
        var scale: Float
        var halfWidth: Float
        var alpha: Float = 1
        var time: Float = 0
        var lighting: Float = 1
        var mapWidth: Float = 1600
        var mapHeight: Float = 900
        var pad: Float = 0
        var iconZoom: Float = 1
        var pad2: Float = 0
        var pad3: Float = 0
        var pad4: Float = 0
        var landTint: SIMD4<Float> = SIMD4(1, 1, 1, 1)
        var seaTint: SIMD4<Float> = SIMD4(1, 1, 1, 1)
        /// CPU 预计算四季权重 `(winter, spring, summer, autumn)`，片元零三角函数运算。
        var seasonWeights: SIMD4<Float> = SIMD4(0, 0, 0, 0)
    }

    /// 跨世界复用的 11 条精简单 Pass Metal 管线、Early-Z 深度状态与共享贴图（启动编译一次，后续切换世界零编译耗时）。
    private struct SharedMetalAssets {
        let deviceID: ObjectIdentifier
        let pixelFormat: MTLPixelFormat
        let depthFormat: MTLPixelFormat
        let sampleCount: Int
        let library: MTLLibrary
        let cellPipeline: MTLRenderPipelineState
        let revealPipeline: MTLRenderPipelineState
        let veilPipeline: MTLRenderPipelineState
        let fadePipeline: MTLRenderPipelineState
        let flatPipeline: MTLRenderPipelineState
        let riverPipeline: MTLRenderPipelineState
        let coloredPipeline: MTLRenderPipelineState
        let deskPipeline: MTLRenderPipelineState
        let seaPipeline: MTLRenderPipelineState
        let reliefTilePipeline: MTLRenderPipelineState
        let multiplyPipeline: MTLRenderPipelineState
        let spritePipeline: MTLRenderPipelineState
        let gpuFxPipeline: MTLRenderPipelineState
        let gpuWeatherPipeline: MTLRenderPipelineState
        let labelPipeline: MTLRenderPipelineState
        let sweepPipeline: MTLRenderPipelineState
        let inkPipes: InkPipelines
        let landDepthState: MTLDepthStencilState?
        let seaDepthState: MTLDepthStencilState?
        let noDepthState: MTLDepthStencilState?
        let parchment: MTLTexture?
        let paperDetail: MTLTexture?
        let sampler: MTLSamplerState?
        let repeatSampler: MTLSamplerState?
        let mirrorSampler: MTLSamplerState?
        let unitTextures: [String: MTLTexture]
    }
    private static var sharedAssets: SharedMetalAssets?

    static let paper = RGB(hex: 0xEDE3CC)
    struct QuadUniforms { var origin: SIMD2<Float>; var size: SIMD2<Float> }

    /// 零 UB 安全 Metal 缓冲构造：当数组为空时绝不传入空指针调用 `makeBuffer(bytes:length:)`，确保全海面或极端地图绝不越界崩溃。
    private static func makeSafeBuffer<T>(device: MTLDevice, _ data: [T], minLength: Int = 16) -> MTLBuffer? {
        let byteCount = data.count * MemoryLayout<T>.stride
        let length = max(minLength, byteCount)
        if byteCount == 0 {
            return device.makeBuffer(length: length, options: .storageModeShared)
        }
        if byteCount == length {
            return data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return nil }
                return device.makeBuffer(bytes: base, length: length, options: .storageModeShared)
            }
        }
        guard let buf = device.makeBuffer(length: length, options: .storageModeShared) else { return nil }
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress { memcpy(buf.contents(), base, byteCount) }
        }
        return buf
    }

    init?(view: MTKView, map: WorldMap, parchmentURL: URL?, unitURL: (String) -> URL? = { _ in nil }) {
        _ = unitURL
        guard let device = view.device, let queue = device.makeCommandQueue() else {
            NSLog("Lieguoji Metal: no rendering device or command queue")
            return nil
        }
        self.device = device; self.queue = queue; self.map = map; self.vertexCount = map.vertices.count / 2
        nationColors = map.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        camera = MapCamera.fit(map: (Double(map.width), Double(map.height)), viewport: (390, 844))
        // v11.0.0：2× MSAA + 16-bit 片上 Early-Z 深度缓冲（storeAction=.dontCare 零 DRAM 写回）+ framebufferOnly：
        // 陆地先绘写深度、海面后绘深度测试剔除 60–80% 陆下无效海面片元，显著降温提帧！
        view.sampleCount = device.supportsTextureSampleCount(2) ? 2 : 1
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth16Unorm
        view.clearDepth = 1.0
        view.framebufferOnly = true

        let devID = ObjectIdentifier(device)
        let assets: SharedMetalAssets
        if let cached = Self.sharedAssets,
           cached.deviceID == devID,
           cached.pixelFormat == view.colorPixelFormat,
           cached.depthFormat == view.depthStencilPixelFormat,
           cached.sampleCount == view.sampleCount {
            assets = cached
        } else {
            do {
                let shaderSource = MapRenderer.shaders + MapRenderer.sweepShaders + InkPipelines.shaders + MetalLabelRenderer.shaders
                let library = try device.makeLibrary(source: shaderSource, options: nil)
                // v17.0.0：MTLBinaryArchive 磁盘二进制管线缓存（按着色器指纹+GPU型号+MSAA哈希索引），
                // 首次启动后台异步落盘，二次冷启动直接加载原生 GPU 机器码管线，管线构建耗时 250–450ms → <10ms！
                let archiveKey: String = {
                    var h: UInt64 = 0xcbf29ce484222325
                    for b in shaderSource.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
                    let env = "|\(device.name)|\(view.colorPixelFormat.rawValue)|\(view.depthStencilPixelFormat.rawValue)|\(view.sampleCount)|v17"
                    for b in env.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
                    return String(format: "%016llx", h)
                }()
                let archiveURL: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                    .appendingPathComponent("LieguojiMetalPipelines-\(archiveKey).metallib")
                var binaryArchive: MTLBinaryArchive? = nil
                var shouldSerializeArchive = false
                #if !targetEnvironment(simulator)
                if let archiveURL {
                    let desc = MTLBinaryArchiveDescriptor()
                    if FileManager.default.fileExists(atPath: archiveURL.path) {
                        desc.url = archiveURL
                        binaryArchive = try? device.makeBinaryArchive(descriptor: desc)
                    }
                    if binaryArchive == nil {
                        let freshDesc = MTLBinaryArchiveDescriptor()
                        if let created = try? device.makeBinaryArchive(descriptor: freshDesc) {
                            binaryArchive = created
                            shouldSerializeArchive = true
                        }
                    }
                }
                #endif
                var recordedDescriptors: [MTLRenderPipelineDescriptor] = []
                enum Blend { case none, alpha, multiply }
                func pipeline(_ vertex: String, _ fragment: String, _ blend: Blend) throws -> MTLRenderPipelineState {
                    let d = MTLRenderPipelineDescriptor()
                    d.vertexFunction = library.makeFunction(name: vertex)
                    d.fragmentFunction = library.makeFunction(name: fragment)
                    d.colorAttachments[0].pixelFormat = view.colorPixelFormat
                    d.depthAttachmentPixelFormat = view.depthStencilPixelFormat
                    d.rasterSampleCount = view.sampleCount
                    let a: MTLRenderPipelineColorAttachmentDescriptor = d.colorAttachments[0]
                    switch blend {
                    case .none: break
                    case .alpha:
                        a.isBlendingEnabled = true
                        a.sourceRGBBlendFactor = .sourceAlpha; a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                        a.sourceAlphaBlendFactor = .one; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                    case .multiply:
                        a.isBlendingEnabled = true
                        a.sourceRGBBlendFactor = .destinationColor; a.destinationRGBBlendFactor = .zero
                        a.sourceAlphaBlendFactor = .zero; a.destinationAlphaBlendFactor = .one
                    }
                    if let binaryArchive {
                        d.binaryArchives = [binaryArchive]
                        if shouldSerializeArchive { recordedDescriptors.append(d) }
                    }
                    return try device.makeRenderPipelineState(descriptor: d)
                }
                let landDSDesc = MTLDepthStencilDescriptor()
                landDSDesc.depthCompareFunction = .always
                landDSDesc.isDepthWriteEnabled = true
                let landDS = device.makeDepthStencilState(descriptor: landDSDesc)
                let seaDSDesc = MTLDepthStencilDescriptor()
                seaDSDesc.depthCompareFunction = .less
                seaDSDesc.isDepthWriteEnabled = false
                let seaDS = device.makeDepthStencilState(descriptor: seaDSDesc)
                let noDSDesc = MTLDepthStencilDescriptor()
                noDSDesc.depthCompareFunction = .always
                noDSDesc.isDepthWriteEnabled = false
                let noDS = device.makeDepthStencilState(descriptor: noDSDesc)

                let loader = MTKTextureLoader(device: device)
                let pTex: MTLTexture? = parchmentURL.flatMap { try? loader.newTexture(URL: $0, options: [.SRGB: false, .generateMipmaps: true]) }
                let dTex: MTLTexture? = Bundle.main.url(forResource: "paper-detail", withExtension: "jpg", subdirectory: "World")
                    .flatMap { try? loader.newTexture(URL: $0, options: [.SRGB: false, .generateMipmaps: true]) }
                let sDesc = MTLSamplerDescriptor()
                sDesc.minFilter = .linear; sDesc.magFilter = .linear; sDesc.mipFilter = .linear
                sDesc.maxAnisotropy = 4
                sDesc.sAddressMode = .clampToEdge; sDesc.tAddressMode = .clampToEdge
                let smp = device.makeSamplerState(descriptor: sDesc)
                let rsDesc = MTLSamplerDescriptor()
                rsDesc.minFilter = .linear; rsDesc.magFilter = .linear; rsDesc.mipFilter = .linear
                rsDesc.maxAnisotropy = 4
                rsDesc.sAddressMode = .repeat; rsDesc.tAddressMode = .repeat
                let rsmp = device.makeSamplerState(descriptor: rsDesc)
                let msDesc = MTLSamplerDescriptor()
                msDesc.minFilter = .linear; msDesc.magFilter = .linear; msDesc.mipFilter = .linear
                msDesc.maxAnisotropy = 4
                msDesc.sAddressMode = .mirrorRepeat; msDesc.tAddressMode = .clampToEdge
                let msmp = device.makeSamplerState(descriptor: msDesc)

                var uTex: [String: MTLTexture] = [:]
                for role in ["infantry", "spear", "shield", "archer", "crossbow", "cavalry", "heavy", "horseArcher", "elite", "elephant", "Fleet", "Transport", "Port", "Merchant"] {
                    let probe = ["Fleet", "Transport", "Port", "Merchant"].contains(role) ? role : (UnitKinds.kinds.first { $0.role.rawValue == role }?.key ?? "Infantry")
                    guard let image = UnitArt.image(probe) else { continue }
                    if let texture = try? loader.newTexture(cgImage: image, options: [.SRGB: false, .generateMipmaps: true]) { uTex[role] = texture }
                    else if let texture = Self.texture(device, image) { uTex[role] = texture }
                }
                uTex["banner"] = uTex["elite"]
                // 4.1 经典雕漆盾牌军牌（内嵌柔和落地柔影，零额外阴影 Pass 渲染开销）
                let plateArt = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.preferredRange = .standard; return f }()).image { ctx in
                    let g = ctx.cgContext
                    func shieldPath(inset d: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPath {
                        let p = CGMutablePath()
                        let l = 10 + d + dx, r = 114 - d + dx, t = 8 + d + dy, midY = 72 - d * 0.15 + dy, b = 116 - d + dy
                        let corner: CGFloat = max(4, 15 - d * 0.65)
                        p.move(to: CGPoint(x: l + corner, y: t))
                        p.addLine(to: CGPoint(x: r - corner, y: t))
                        p.addQuadCurve(to: CGPoint(x: r, y: t + corner), control: CGPoint(x: r, y: t))
                        p.addLine(to: CGPoint(x: r, y: midY))
                        p.addQuadCurve(to: CGPoint(x: 62 + dx, y: b), control: CGPoint(x: r - 2, y: b - 14))
                        p.addQuadCurve(to: CGPoint(x: l, y: midY), control: CGPoint(x: l + 2, y: b - 14))
                        p.addLine(to: CGPoint(x: l, y: t + corner))
                        p.addQuadCurve(to: CGPoint(x: l + corner, y: t), control: CGPoint(x: l, y: t))
                        p.closeSubpath()
                        return p
                    }
                    // 烘焙柔和东南落影（无需额外 GPU 阴影 Pass）
                    g.setFillColor(red: 0.08, green: 0.06, blue: 0.04, alpha: 0.30)
                    g.addPath(shieldPath(inset: -1, dx: 4.5, dy: 5.5)); g.fillPath()
                    g.setFillColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1)
                    g.addPath(shieldPath(inset: 0)); g.fillPath()
                    g.setFillColor(red: 0.68, green: 0.68, blue: 0.68, alpha: 1)
                    g.addPath(shieldPath(inset: 5.5)); g.fillPath()
                    let inner = shieldPath(inset: 8.5)
                    g.saveGState()
                    g.addPath(inner); g.clip()
                    if let grad = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(), colorComponents: [1.0, 1.0, 1.0, 1.0, 0.93, 0.93, 0.93, 1.0, 0.78, 0.78, 0.78, 1.0], locations: [0.0, 0.52, 1.0], count: 3) {
                        g.drawLinearGradient(grad, start: CGPoint(x: 16, y: 12), end: CGPoint(x: 108, y: 112), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    } else {
                        g.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
                    }
                    g.restoreGState()
                    g.setStrokeColor(red: 0.36, green: 0.36, blue: 0.36, alpha: 0.50); g.setLineWidth(1.9)
                    g.addPath(shieldPath(inset: 14.0)); g.strokePath()
                    g.setFillColor(red: 0.34, green: 0.34, blue: 0.34, alpha: 0.60)
                    g.fillEllipse(in: CGRect(x: 27, y: 20, width: 5.5, height: 5.5))
                    g.fillEllipse(in: CGRect(x: 91.5, y: 20, width: 5.5, height: 5.5))
                }.cgImage
                if let plateArt { uTex["0plate"] = (try? loader.newTexture(cgImage: plateArt, options: [.SRGB: false, .generateMipmaps: true])) ?? Self.texture(device, plateArt) }
                let wakeArt = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.preferredRange = .standard; return f }()).image { ctx in
                    let g = ctx.cgContext
                    g.setLineCap(.round)
                    g.setFillColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.24)
                    g.fillEllipse(in: CGRect(x: 10, y: 66, width: 108, height: 42))
                    g.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.72)
                    g.setLineWidth(3.4)
                    g.strokeEllipse(in: CGRect(x: 18, y: 74, width: 92, height: 28))
                    g.setStrokeColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.42)
                    g.setLineWidth(2.0)
                    g.strokeEllipse(in: CGRect(x: 8, y: 68, width: 112, height: 40))
                }.cgImage
                if let wakeArt { uTex["0fleetwake"] = (try? loader.newTexture(cgImage: wakeArt, options: [.SRGB: false, .generateMipmaps: true])) ?? Self.texture(device, wakeArt) }

                assets = SharedMetalAssets(
                    deviceID: devID,
                    pixelFormat: view.colorPixelFormat,
                    depthFormat: view.depthStencilPixelFormat,
                    sampleCount: view.sampleCount,
                    library: library,
                    cellPipeline: try pipeline("cellVertex", "landFragment", .none),
                    revealPipeline: try pipeline("revealVertex", "revealFragment", .none),
                    veilPipeline: try pipeline("quadVertex", "veilFragment", .alpha),
                    fadePipeline: try pipeline("fadeVertex", "landFragment", .none),
                    flatPipeline: try pipeline("flatVertex", "flatFragment", .alpha),
                    riverPipeline: try pipeline("riverVertex", "riverFragment", .alpha),
                    coloredPipeline: try pipeline("coloredVertex", "colorFragment", .alpha),
                    deskPipeline: try pipeline("deskVertex", "deskFragment", .none),
                    seaPipeline: try pipeline("seaVertex", "seaFragment", .none),
                    reliefTilePipeline: try pipeline("seaVertex", "reliefTileFragment", .alpha),
                    multiplyPipeline: try pipeline("seaVertex", "parchmentFragment", .multiply),
                    spritePipeline: try pipeline("spriteVertex", "spriteFragment", .alpha),
                    gpuFxPipeline: try pipeline("gpuFxVertex", "gpuFxFragment", .alpha),
                    gpuWeatherPipeline: try pipeline("gpuWeatherVertex", "gpuWeatherFragment", .alpha),
                    labelPipeline: try pipeline("labelVertex", "labelFragment", .alpha),
                    sweepPipeline: try pipeline("sweepVertex", "sweepFragment", .alpha),
                    inkPipes: try InkPipelines.make(
                        device: device,
                        library: library,
                        mainFormat: view.colorPixelFormat,
                        depthFormat: view.depthStencilPixelFormat,
                        sampleCount: view.sampleCount,
                        binaryArchive: binaryArchive,
                        recordDescriptor: shouldSerializeArchive ? { recordedDescriptors.append($0) } : nil
                    ),
                    landDepthState: landDS,
                    seaDepthState: seaDS,
                    noDepthState: noDS,
                    parchment: pTex,
                    paperDetail: dTex,
                    sampler: smp,
                    repeatSampler: rsmp,
                    mirrorSampler: msmp,
                    unitTextures: uTex
                )
                Self.sharedAssets = assets
                if shouldSerializeArchive, let archive = binaryArchive, let url = archiveURL, !recordedDescriptors.isEmpty {
                    let toCache = recordedDescriptors
                    DispatchQueue.global(qos: .utility).async {
                        // 清理旧版本着色器哈希遗留的过期 .metallib 缓存文件
                        let dir = url.deletingLastPathComponent()
                        if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                            for item in items where item.lastPathComponent.hasPrefix("LieguojiMetalPipelines-") && item != url {
                                try? FileManager.default.removeItem(at: item)
                            }
                        }
                        for desc in toCache {
                            try? archive.addRenderPipelineFunctions(descriptor: desc)
                        }
                        try? archive.serialize(to: url)
                    }
                }
            } catch {
                NSLog("Lieguoji Metal: pipeline setup failed at %dx MSAA: %@", view.sampleCount, error.localizedDescription)
                return nil
            }
        }
        cellPipeline = assets.cellPipeline
        revealPipeline = assets.revealPipeline
        veilPipeline = assets.veilPipeline
        fadePipeline = assets.fadePipeline
        flatPipeline = assets.flatPipeline
        riverPipeline = assets.riverPipeline
        coloredPipeline = assets.coloredPipeline
        deskPipeline = assets.deskPipeline
        seaPipeline = assets.seaPipeline
        reliefTilePipeline = assets.reliefTilePipeline
        multiplyPipeline = assets.multiplyPipeline
        spritePipeline = assets.spritePipeline
        gpuFxPipeline = assets.gpuFxPipeline
        gpuWeatherPipeline = assets.gpuWeatherPipeline
        metalLabels = MetalLabelRenderer(
            device: device,
            library: assets.library,
            colorPixelFormat: view.colorPixelFormat,
            depthPixelFormat: view.depthStencilPixelFormat,
            sampleCount: view.sampleCount,
            prebuiltPipeline: assets.labelPipeline
        )
        metalLabels?.setWorld(map: map, fullNames: true, animated: false)
        sweepPipeline = assets.sweepPipeline
        inkPipes = assets.inkPipes
        landDepthState = assets.landDepthState
        seaDepthState = assets.seaDepthState
        noDepthState = assets.noDepthState
        parchment = assets.parchment
        paperDetail = assets.paperDetail
        sampler = assets.sampler
        repeatSampler = assets.repeatSampler
        mirrorSampler = assets.mirrorSampler
        unitTextures = assets.unitTextures
        loadedUnitEra = UnitArt.activeEra
        loadedUnitRootPath = UnitArt.hotPackEraUnitsRoot?.path ?? ""

        let mesh = CellMesh(map: map)
        guard let p = Self.makeSafeBuffer(device: device, mesh.positions, minLength: 16),
              let i = Self.makeSafeBuffer(device: device, mesh.indices, minLength: 16) else { return nil }
        positions = p; indices = i; indexCount = mesh.indices.count
        let c = CellMesh.colors(map: map, mode: .political, nationColors: nationColors)
        guard let cb = Self.makeSafeBuffer(device: device, c, minLength: 16) else { return nil }
        colors = cb

        let seaDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: max(1, map.seaWidth), height: max(1, map.seaHeight), mipmapped: false)
        seaDescriptor.usage = .shaderRead
        sea = device.makeTexture(descriptor: seaDescriptor)
        seaSource = map.seaRGBA
        super.init()

        let ready = Self.prepared.flatMap { $0.key == MapLayers.key(map) ? $0 : nil }
        Self.prepared = nil
        revealFieldData = ready?.reveal
        provinceLines = buffer(ready?.provinceLines ?? MapLayers.provinceLines(map).vertices, stride: 6)
        if let readyRivers = ready?.rivers, !readyRivers.isEmpty {
            rivers = buffer(readyRivers, stride: 4)
        } else if !map.rivers.isEmpty {
            rivers = buffer(MapLayers.stylizedRiverMesh(from: map.rivers), stride: 4)
        }
        relief = buffer(ready?.relief ?? MapLayers.relief(map).vertices, stride: 6)
        outlines = buffer(ready?.outlines ?? MapLayers.outlines(map).vertices, stride: 6)
        icons = buffer(ready?.icons ?? MapLayers.cityIcons(map).vertices, stride: 6)
        ornaments = buffer(ready?.ornaments ?? MapLayers.ornaments(map).vertices, stride: 6)
        fineDetail = buffer(ready?.fine ?? MapLayers.fineDetail(map).vertices, stride: 6)
        seaMask = ready?.sea ?? MapLayers.waterlines(map)
        if let readyFrame = ready?.scrollFrame, !readyFrame.isEmpty {
            scrollFrameMesh = buffer(readyFrame, stride: 6)
        } else {
            scrollFrameMesh = buffer(MapLayers.scrollFrame(width: map.width, height: map.height).vertices, stride: 6)
        }
        uploadSea()
        if let start = map.meta.economy {
            setArmies(start.armies.filter { $0.troops > 0 }.enumerated().map { ArmySprite(army: $0.offset, x: $0.element.x, y: $0.element.y, unit: $0.element.unit, nation: $0.element.nation, selected: false) }, route: [])
        }
    }

    /// 热更下载完成或切换时代时清理共享管线里的旧兵模贴图缓存，确保新 `EraUnits/` 即刻生效。
    static func invalidateUnitTextureCache() {
        sharedAssets = nil
        UnitArt.clearCache()
    }

    /// 当历史时代切换或 HotPack v6 `EraUnits/` 刚刚挂载时，原地热替换 GPU 兵模贴图（保留盾牌底托与战舰尾浪）。
    @discardableResult
    func reloadUnitTexturesIfNeeded() -> Bool {
        let curEra = UnitArt.activeEra
        let curRoot = UnitArt.hotPackEraUnitsRoot?.path ?? ""
        guard curEra != loadedUnitEra || curRoot != loadedUnitRootPath else { return false }
        loadedUnitEra = curEra
        loadedUnitRootPath = curRoot
        let loader = MTKTextureLoader(device: device)
        var next = unitTextures
        for role in ["infantry", "spear", "shield", "archer", "crossbow", "cavalry", "heavy", "horseArcher", "elite", "elephant", "Fleet", "Transport", "Port", "Merchant"] {
            let probe = ["Fleet", "Transport", "Port", "Merchant"].contains(role) ? role : (UnitKinds.kinds.first { $0.role.rawValue == role }?.key ?? "Infantry")
            guard let image = UnitArt.image(probe, era: curEra) else { continue }
            if let texture = try? loader.newTexture(cgImage: image, options: [.SRGB: false, .generateMipmaps: true]) {
                next[role] = texture
            } else if let texture = Self.texture(device, image) {
                next[role] = texture
            }
        }
        next["banner"] = next["elite"]
        unitTextures = next
        rebuildArmies()
        return true
    }

    private var released = false
    var isReleased: Bool { released }

    /// 世界切换前夕抢先释放高内存瞬态数据（墨场、拓扑、扫色、海面源字节与展卷场），在保留最后一帧静图的同时削平双世界内存尖峰。
    func releaseHeavyTransientResources() {
        ink = nil
        sweep = nil
        washTopology = nil
        sweepMeshCache = nil
        washOld.removeAll(keepingCapacity: false)
        previousColors = nil
        revealFields = nil
        revealFieldData = nil
        revealTerrain = nil
        seaSource.removeAll(keepingCapacity: false)
        seaMask.removeAll(keepingCapacity: false)
        coastInk = nil
        gpuFxBuffer = nil
        gpuFxCount = 0
        gpuFxPool.reset()
        gpuWeatherActive = false
    }

    /// 切换世界卸载旧地图时主动释放重型顶点与墨场缓冲，防止真机内存叠加触发 Jetsam 闪退。
    func releaseResources() {
        released = true
        _ = workRevision.replaceMap()
        onDraw = nil
        onOutlines = nil
        releaseHeavyTransientResources()
        base = nil
        terrainBase = nil
        shade.removeAll(keepingCapacity: false)
        sea = nil
        provinceLines = nil
        rivers = nil
        extraRivers = nil
        relief = nil
        outlines = nil
        icons = nil
        ornaments = nil
        fineDetail = nil
        seaLanes = nil
        portIcons = nil
        forts = nil
        scrollFrameMesh = nil
        route = nil
        simDaysPerSecond = 0
        culledWorldRect = .null
        pathMotions.removeAll(keepingCapacity: false)
        armySprites.removeAll(keepingCapacity: false)
        dying.removeAll(keepingCapacity: false)
        deathDelays.removeAll(keepingCapacity: false)
        routePoints.removeAll(keepingCapacity: false)
        legFrom.removeAll(keepingCapacity: false)
        legTo.removeAll(keepingCapacity: false)
        legLead.removeAll(keepingCapacity: false)
        trajectories.removeAll(keepingCapacity: false)
        smoothSpread.removeAll(keepingCapacity: false)
        stationarySince.removeAll(keepingCapacity: false)
        smoothHeading.removeAll(keepingCapacity: false)
        smoothMoveBlend.removeAll(keepingCapacity: false)
        spread.removeAll(keepingCapacity: false)
        fresh.removeAll(keepingCapacity: false)
        lastEvaluatedSprites.removeAll(keepingCapacity: false)
        troopBadgeTexts.removeAll(keepingCapacity: false)
        troopBadgeRatios.removeAll(keepingCapacity: false)
        troopBadgeColors.removeAll(keepingCapacity: false)
        stableSeeds.removeAll(keepingCapacity: false)
        armyRoleBuffers.removeAll(keepingCapacity: false)
        for pool in unitBufferPool.values { pool.reset() }
        unitBufferPool.removeAll(keepingCapacity: false)
        cachedPlacedSprites.removeAll(keepingCapacity: false)
        cachedPlacedSpritesTime = -1
        armySpritesRevision &+= 1
        units.removeAll(keepingCapacity: false)
        armyRoleBuffers.removeAll(keepingCapacity: false)
        unitBufferPool.removeAll(keepingCapacity: false)
        colorBufferPool.reset()
        prevColorBufferPool.reset()
        sweepVertexPool.reset()
        sweepIndexPool.reset()
        gpuFxPool.reset()
        gpuFxBuffer = nil
        gpuFxCount = 0
        gpuWeatherActive = false
        gpuWeatherMode = 0
        gpuWeatherIntensity = 0
    }

    /// v16.3.0：将交战火光、围城脉冲阵、海港封锁链、两栖抢滩波与宣战闪光全部打包进单个 48B GPU Instance Buffer（彻底替代 UIKit CALayer 离屏合成）。
    func setGPUEffects(_ effects: MapEffects) {
        var instances: [GPUFxInstance] = []
        let cap = min(192, effects.battles.count + effects.sieges.count + effects.blockades.count + effects.landings.count + effects.flashes.count)
        instances.reserveCapacity(cap)

        func stablePhase(_ key: String) -> Float {
            var h: UInt32 = 2166136261
            for b in key.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
            return Float(h & 0xFFFF) / 65536.0 * Float.pi * 2.0
        }

        for b in effects.battles.prefix(48) {
            guard b.x.isFinite, b.y.isFinite else { continue }
            let c: SIMD4<Float> = b.left.map { SIMD4(Float($0.r), Float($0.g), Float($0.b), 1.0) } ?? SIMD4(0.92, 0.34, 0.16, 1.0)
            let isNaval: Float = b.key.hasPrefix("s") ? 1.0 : 0.0
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(b.x), Float(b.y)),
                extra: SIMD2(isNaval, Float(min(1.0, max(0.35, Double(b.leftTroops + b.rightTroops) / 30_000.0)))),
                color: c,
                params: SIMD4(0, 26.0, stablePhase(b.key), 1.0)
            ))
        }
        for s in effects.sieges.prefix(48) {
            guard s.x.isFinite, s.y.isFinite else { continue }
            let prog = Float(max(0.05, min(1.0, s.progress.isFinite ? s.progress : 0.25)))
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(s.x), Float(s.y)),
                extra: SIMD2(prog, 0),
                color: SIMD4(Float(s.r), Float(s.g), Float(s.b), 1.0),
                params: SIMD4(1, 22.0, stablePhase(s.key), 0.95)
            ))
        }
        for bk in effects.blockades.prefix(32) {
            guard bk.x.isFinite, bk.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(bk.x), Float(bk.y)),
                extra: SIMD2(0, 0),
                color: SIMD4(Float(bk.r), Float(bk.g), Float(bk.b), 1.0),
                params: SIMD4(2, 23.0, stablePhase(bk.key), 0.90)
            ))
        }
        for ld in effects.landings.prefix(24) {
            guard ld.x.isFinite, ld.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(ld.x), Float(ld.y)),
                extra: SIMD2(ld.hasFire ? 1.0 : 0.0, 0),
                color: SIMD4(Float(ld.r), Float(ld.g), Float(ld.b), 1.0),
                params: SIMD4(3, 25.0, stablePhase(ld.key), 0.95)
            ))
        }
        for fl in effects.flashes.prefix(24) {
            guard fl.x.isFinite, fl.y.isFinite else { continue }
            instances.append(GPUFxInstance(
                worldPos: SIMD2(Float(fl.x), Float(fl.y)),
                extra: SIMD2(fl.atlasStyle ? 1.0 : 0.0, 0),
                color: SIMD4(Float(fl.r), Float(fl.g), Float(fl.b), 1.0),
                params: SIMD4(4, 30.0, stablePhase(fl.id), 0.85)
            ))
        }

        gpuFxCount = instances.count
        guard !instances.isEmpty else {
            gpuFxBuffer = nil
            return
        }
        let bytes = instances.count * MemoryLayout<GPUFxInstance>.stride
        gpuFxBuffer = gpuFxPool.write(device: device, length: bytes, capacity: max(bytes, 48 * 64)) { buf in
            instances.withUnsafeBytes { raw in
                if let base = raw.baseAddress { memcpy(buf.contents(), base, bytes) }
            }
        }
    }

    /// v16.3.0 / v16.10.0：配置纯 Metal GPU 全屏程序化四季大气参数（0 CAEmitterLayer，自动响应暂停 0-GPU 休眠、低功耗与温控阶梯降强度）。
    func setGPUWeather(seasonPhase phase: Float, zones: [WeatherOverlayView.Zone], active: Bool, reduceMotion: Bool = false, simPaused: Bool = false) {
        let thermalScale = Energy.weatherIntensityScale
        let enabled = active && !simPaused && thermalScale > 0.01 && EffectsView.particles && !Energy.hot && !reduceMotion && phase.isFinite && phase >= 0
        gpuWeatherActive = enabled
        guard enabled else {
            gpuWeatherMode = 0
            gpuWeatherIntensity = 0
            return
        }
        var hasBlizzard = false, hasDrought = false, hasFlood = false
        for z in zones {
            if z.kind == 1 { hasBlizzard = true }
            else if z.kind == 2 { hasDrought = true }
            else if z.kind == 3 { hasFlood = true }
        }
        if hasBlizzard {
            gpuWeatherMode = 6
            gpuWeatherIntensity = 1.0 * thermalScale
        } else if hasFlood {
            gpuWeatherMode = 7
            gpuWeatherIntensity = 0.95 * thermalScale
        } else {
            let p = phase - floor(phase)
            if p < 0.16 || p >= 0.88 {
                gpuWeatherMode = 5; gpuWeatherIntensity = 0.72 * thermalScale // 隆冬飞雪
            } else if p < 0.42 {
                gpuWeatherMode = 1; gpuWeatherIntensity = 0.58 * thermalScale // 仲春花瓣
            } else if p < 0.67 {
                gpuWeatherMode = hasDrought ? 3 : 2
                gpuWeatherIntensity = (hasDrought ? 0.76 : 0.44) * thermalScale // 盛夏/大旱
            } else {
                gpuWeatherMode = 4; gpuWeatherIntensity = 0.62 * thermalScale // 金秋丹枫
            }
        }
    }

    func setTerrain(_ next: WorldMap, refreshSea: Bool) {
        guard next.vertices.count == map.vertices.count, next.cellCount == map.cellCount else { return }
        let work = workRevision.replaceMap()
        workRevision.installColours(work)
        workRevision.installGeometry(work)
        map = next; base = nil; shade = []; terrainBase = nil
        nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        let mesh = CellMesh(map: next)
        if !mesh.indices.isEmpty, let i = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * 4, options: .storageModeShared) { indices = i; indexCount = mesh.indices.count }
        else if mesh.indices.isEmpty { indexCount = 0 }
        provinceLines = buffer(MapLayers.provinceLines(next).vertices, stride: 6)
        rivers = next.rivers.isEmpty ? nil : buffer(MapLayers.stylizedRiverMesh(from: next.rivers), stride: 4)
        relief = buffer(MapLayers.relief(next).vertices, stride: 6)
        outlines = buffer(MapLayers.outlines(next, wide: borderWide).vertices, stride: 6)
        icons = buffer(MapLayers.cityIcons(next).vertices, stride: 6)
        if refreshSea {
            seaSource = next.seaRGBA; seaMask = MapLayers.waterlines(next); uploadSea(); seaLaneKey = []; seaLanes = nil
            ornaments = buffer(MapLayers.ornaments(next).vertices, stride: 6); fineDetail = buffer(MapLayers.fineDetail(next).vertices, stride: 6)
        }
        ink?.terrain = nil
        recolor()
    }

    @discardableResult func setSeaPorts(_ ports: [SIMD2<Float>]) -> Bool {
        guard ports != seaLaneKey else { return false }
        seaLaneKey = ports
        seaLanes = buffer(MapLayers.seaLanes(map, ports: ports.map { (x: $0.x, y: $0.y) }).vertices, stride: 6)
        if ports.isEmpty {
            portIcons = nil
        } else {
            var m = ColoredMesh()
            let u = MapLayers.cityUnit
            let shadow = RGB(hex: 0x1E140A), timber = RGB(0.46, 0.30, 0.17), deck = RGB(0.72, 0.56, 0.37)
            let navy = RGB(0.14, 0.32, 0.48), ivory = RGB(0.98, 0.96, 0.90)
            for p in ports {
                let x = p.x, y = p.y, r = 1.45 * u
                m.disc(x + 0.30 * u, y + 0.35 * u, radius: r * 1.05, shadow, alpha: 0.24, sides: 14)
                m.fill([x - 1.65 * u, y + 0.65 * u, x + 1.65 * u, y + 0.65 * u, x + 1.65 * u, y + 1.25 * u, x - 1.65 * u, y + 1.25 * u], timber, alpha: 0.94)
                m.fill([x - 1.45 * u, y + 0.75 * u, x + 1.45 * u, y + 0.75 * u, x + 1.45 * u, y + 1.05 * u, x - 1.45 * u, y + 1.05 * u], deck, alpha: 0.92)
                m.disc(x, y - 0.10 * u, radius: r, navy, alpha: 0.94, sides: 16)
                m.disc(x, y - 0.10 * u, radius: r * 0.76, ivory, alpha: 0.96, sides: 16)
                m.segment(x, y - 0.68 * u, x, y + 0.44 * u, width: 0.30 * u, navy, alpha: 0.96)
                m.segment(x - 0.46 * u, y - 0.32 * u, x + 0.46 * u, y - 0.32 * u, width: 0.24 * u, navy, alpha: 0.96)
                m.polyline([x - 0.58 * u, y + 0.16 * u, x - 0.34 * u, y + 0.42 * u, x, y + 0.50 * u, x + 0.34 * u, y + 0.42 * u, x + 0.58 * u, y + 0.16 * u], width: 0.26 * u, navy, alpha: 0.96)
            }
            portIcons = buffer(m.vertices, stride: 6)
        }
        return true
    }

    @discardableResult func setExtraRivers(_ paths: [[Float]]) -> Bool {
        guard paths != extraRiverKey else { return false }
        extraRiverKey = paths
        var m = ColoredMesh()
        for p in paths where p.count >= 4 { m.polyline(p, width: 2.6, RGB(0.23, 0.49, 0.6), alpha: 0.92) }
        extraRivers = paths.isEmpty ? nil : buffer(m.vertices, stride: 6)
        return true
    }
    private var extraRiverKey: [[Float]] = []

    private var wonderKey: [SIMD2<Float>] = []
    private var ruinKey: [SIMD2<Float>] = []
    @discardableResult func setForts(_ points: [SIMD2<Float>], holy: [SIMD2<Float>] = [], wonders: [SIMD2<Float>] = [], ruins: [SIMD2<Float>] = []) -> Bool {
        guard points != fortKey || holy != holyKey || wonders != wonderKey || ruins != ruinKey else { return false }
        fortKey = points; holyKey = holy; wonderKey = wonders; ruinKey = ruins
        var m = ColoredMesh()
        let u = MapLayers.cityUnit
        let shadow = RGB(hex: 0x1E140A), ink = RGB(0.18, 0.13, 0.09), wallLit = RGB(0.95, 0.91, 0.82), wallShade = RGB(0.76, 0.70, 0.59), seal = RGB(0.74, 0.18, 0.14)
        func rect(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ c: RGB, alpha: Float = 1) { m.fill([x0, y0, x1, y0, x1, y1, x0, y1], c, alpha: alpha) }
        for p in points {
            let x = p.x + 2.55 * u, y = p.y - 2.35 * u, w = 2.45 * u, h = 1.85 * u, k = w / 5
            rect(x - w / 2 + 0.45 * u, y - h / 2 + 0.50 * u, x + w / 2 + 0.55 * u, y + h / 2 + 0.55 * u, shadow, alpha: 0.28)
            rect(x - w / 2, y - h / 2, x + w / 2, y + h / 2, ink)
            for i in [0, 2, 4] { rect(x - w / 2 + Float(i) * k, y - h / 2 - k * 1.15, x - w / 2 + Float(i + 1) * k, y - h / 2, ink) }
            rect(x - w / 2 + k * 0.52, y - h / 2 + k * 0.52, x, y + h / 2 - k * 0.52, wallLit)
            rect(x, y - h / 2 + k * 0.52, x + w / 2 - k * 0.52, y + h / 2 - k * 0.52, wallShade)
            rect(x - k * 0.48, y + h / 2 - k * 1.85, x + k * 0.48, y + h / 2, ink)
            m.segment(x + w * 0.30, y - h * 0.5 - k * 1.1, x + w * 0.30, y - h * 0.5 - k * 2.7, width: k * 0.35, ink, alpha: 0.95)
            m.fill([x + w * 0.30, y - h * 0.5 - k * 2.7, x + w * 0.30 + k * 1.6, y - h * 0.5 - k * 2.15, x + w * 0.30, y - h * 0.5 - k * 1.6], seal, alpha: 0.96)
        }
        let gold = RGB(0.90, 0.70, 0.24), goldHi = RGB(0.99, 0.92, 0.68), pearl = RGB(0.99, 0.97, 0.91)
        for p in holy {
            let x = p.x - 2.55 * u, y = p.y - 2.35 * u
            m.disc(x + 0.35 * u, y + 0.40 * u, radius: 1.65 * u, shadow, alpha: 0.22, sides: 14)
            m.disc(x, y, radius: 2.05 * u, goldHi, alpha: 0.28, sides: 16)
            for (r, c) in [(1.72 * u, ink), (1.36 * u, gold)] {
                let k = r * 0.34, d = r * 0.70, dk = r * 0.26
                m.fill([x, y - r, x + k, y - k, x + r, y, x + k, y + k, x, y + r, x - k, y + k, x - r, y, x - k, y - k], c, alpha: 1)
                m.fill([x - d, y - d, x, y - dk, x + d, y - d, x + dk, y, x + d, y + d, x, y + dk, x - d, y + d, x - dk, y], c, alpha: 0.92)
            }
            m.disc(x, y, radius: 0.42 * u, pearl, alpha: 0.98, sides: 10)
        }
        // 已建成天下奇观：重檐金顶朱柱古阁印记（单 Pass 矢量，零贴图额外开销）
        for p in wonders {
            let x = p.x, y = p.y - 3.05 * u
            m.disc(x + 0.30 * u, y + 0.35 * u, radius: 1.95 * u, shadow, alpha: 0.24, sides: 14)
            m.disc(x, y, radius: 2.30 * u, goldHi, alpha: 0.26, sides: 16)
            // 底座与朱柱殿身
            rect(x - 1.55 * u, y + 0.55 * u, x + 1.55 * u, y + 1.12 * u, ink, alpha: 0.96)
            rect(x - 1.25 * u, y + 0.65 * u, x + 1.25 * u, y + 0.98 * u, wallLit, alpha: 0.96)
            rect(x - 1.05 * u, y - 0.55 * u, x + 1.05 * u, y + 0.58 * u, seal, alpha: 0.96)
            // 下檐 + 上檐飞角金顶
            m.fill([x - 1.85 * u, y - 0.35 * u, x, y - 1.25 * u, x + 1.85 * u, y - 0.35 * u], ink, alpha: 0.96)
            m.fill([x - 1.52 * u, y - 0.45 * u, x, y - 1.12 * u, x + 1.52 * u, y - 0.45 * u], gold, alpha: 0.98)
            m.fill([x - 1.22 * u, y - 1.12 * u, x, y - 2.05 * u, x + 1.22 * u, y - 1.12 * u], ink, alpha: 0.96)
            m.fill([x - 0.92 * u, y - 1.18 * u, x, y - 1.88 * u, x + 0.92 * u, y - 1.18 * u], goldHi, alpha: 0.98)
            m.disc(x, y - 2.08 * u, radius: 0.34 * u, gold, alpha: 1.0, sides: 10)
        }
        // 已发掘四海古迹秘境：古铜青玉八角星碑
        let bronze = RGB(0.58, 0.43, 0.24), jade = RGB(0.24, 0.56, 0.46)
        for p in ruins {
            let x = p.x + 2.35 * u, y = p.y + 2.25 * u
            m.disc(x + 0.22 * u, y + 0.26 * u, radius: 1.35 * u, shadow, alpha: 0.20, sides: 12)
            let r1 = 1.48 * u, r2 = 1.12 * u
            m.fill([x, y - r1, x + r1, y, x, y + r1, x - r1, y], ink, alpha: 0.92)
            m.fill([x, y - r2, x + r2, y, x, y + r2, x - r2, y], bronze, alpha: 0.96)
            m.disc(x, y, radius: 0.48 * u, jade, alpha: 0.98, sides: 10)
        }
        forts = buffer(m.vertices, stride: 6)
        return true
    }

    private func uploadSea() {
        guard !released, let sea, map.seaWidth > 0, map.seaHeight > 0,
              sea.width == map.seaWidth, sea.height == map.seaHeight,
              seaSource.count == map.seaWidth * map.seaHeight * 4 else { return }
        var bytes = MapPalette.recolorSea(seaSource, from: .warmPaper, to: MapPalette.ocean(display.ocean))
        guard bytes.count == map.seaWidth * map.seaHeight * 4 else { return }
        if display.mapDetail ?? true {
            MapLayers.applySeaWash(width: map.seaWidth, height: map.seaHeight, to: &bytes)
            if seaMask.count == map.seaWidth * map.seaHeight {
                MapLayers.applyWaterlines(seaMask, to: &bytes)
            }
        }
        bytes.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                sea.replace(region: MTLRegionMake2D(0, 0, map.seaWidth, map.seaHeight), mipmapLevel: 0, withBytes: base, bytesPerRow: map.seaWidth * 4)
            }
        }
    }

    func setMap(_ next: WorldMap, replayFast: Bool = false, skipStatic: Bool = false, skipOutlines: Bool = false, animateColors: Bool? = nil) {
        // 硬隔离：setMap 仅用于同一地图网格的疆域/国色更新，严禁跨拓扑传入新世界（否则旧 terrainBase/positions 长度失配会瞬间越界闪退）。
        guard !released, next.vertices.count == map.vertices.count, next.cellCount == map.cellCount else { return }
        let work = workRevision.replaceMap()
        let noStatic = replayFast || skipStatic
        let doFade = animateColors ?? !replayFast
        ink?.scrubbingReplay = skipOutlines
        if !coastRefined && !next.coast.isEmpty {
            coastRefined = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard self != nil else { return }
                let mask = MapLayers.waterlines(next), marks = MapLayers.ornaments(next).vertices
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.released, self.sea != nil, self.map.vertices.count == next.vertices.count else { return }
                    self.seaSource = next.seaRGBA; self.seaMask = mask; self.ornaments = self.buffer(marks, stride: 6); self.uploadSea(); self.onOutlines?()
                }
            }
        }
        map = next
        nationColors = next.meta.nations.map { RGB(css: $0.color) ?? RGB(0.6, 0.6, 0.6) }
        let capitals = next.meta.nations.map(\.capital)
        let rebuildIcons = !noStatic && (icons == nil || capitals != lastCapitalKey)
        if rebuildIcons { lastCapitalKey = capitals }
        let wide = borderWide
        let inputs = BaseInputs(mode: mode, nationColors: nationColors, highlight: highlight, tint: tint, fills: fills, density: Float(display.colorDensity), terrain: terrainBase, shade: shade, needsShadedTerrain: reveal < 1)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let vertices = skipOutlines ? nil : MapLayers.outlines(next, wide: wide).vertices
            let marks = rebuildIcons ? MapLayers.cityIcons(next).vertices : nil
            let colours = MapRenderer.baseColors(next, inputs)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsGeometry(work) else { return }
                if let vertices, self.workRevision.acceptsOutlineGeometry(work) { self.outlines = self.buffer(vertices, stride: 6) }
                if let marks { self.icons = self.buffer(marks, stride: 6) }
                self.workRevision.installGeometry(work)
                if self.terrainBase == nil { self.terrainBase = colours.terrainBase }
                if self.shade.isEmpty { self.shade = colours.shade }
                if self.workRevision.acceptsColours(work) {
                    self.workRevision.installColours(work)
                    self.base = (colours.land, colours.terrain, next.meta.provinces.map(\.nation), inputs.nationColors)
                    self.fadeOnRecolor = doFade
                    self.recolor()
                    self.fadeOnRecolor = false
                }
                self.onOutlines?()
            }
        }
    }

    struct BaseInputs {
        let mode: MapMode; let nationColors: [RGB]; let highlight: Int?; let tint: [Int: RGB]; let fills: [RGB]?
        let density: Float; let terrain: [Float]?; let shade: [Float]; var needsShadedTerrain: Bool = false
    }
    static func baseColors(_ map: WorldMap, _ i: BaseInputs) -> (land: [Float], terrain: [Float], terrainBase: [Float], shade: [Float]) {
        var c = CellMesh.colors(map: map, mode: i.mode, nationColors: i.nationColors, highlightProvince: i.highlight, tint: i.tint, provinceColors: i.mode == .political ? i.fills : nil)
        let terrainBase = (i.terrain?.count == c.count ? i.terrain : nil) ?? CellMesh.colors(map: map, mode: .terrain, nationColors: i.nationColors)
        if i.mode == .political && i.density < 1 {
            let k = i.fills != nil ? max(0.84, i.density) : max(0, i.density)
            for j in 0..<min(c.count, terrainBase.count) where j % 4 != 3 { c[j] = terrainBase[j] + (c[j] - terrainBase[j]) * k }
        }
        let shade = i.shade.count == map.vertices.count / 2 ? i.shade : MapLayers.vertexHillshade(map)
        let safeLimit = min(shade.count, c.count / 4)
        if i.needsShadedTerrain {
            var terrain = terrainBase
            let tLimit = min(safeLimit, terrain.count / 4)
            for v in 0..<tLimit {
                let k = shade[v], o = v * 4
                c[o] = min(1, c[o] * k); c[o + 1] = min(1, c[o + 1] * k); c[o + 2] = min(1, c[o + 2] * k)
                terrain[o] = min(1, terrain[o] * k); terrain[o + 1] = min(1, terrain[o + 1] * k); terrain[o + 2] = min(1, terrain[o + 2] * k)
            }
            return (c, terrain, terrainBase, shade)
        } else {
            for v in 0..<safeLimit {
                let k = shade[v], o = v * 4
                c[o] = min(1, c[o] * k); c[o + 1] = min(1, c[o + 1] * k); c[o + 2] = min(1, c[o + 2] * k)
            }
            return (c, [], terrainBase, shade)
        }
    }

    private var workRevision = MapWorkRevision()
    private var lastCapitalKey: [Int] = []
    private var borderWide = Set<Int>()
    func setBorderEmphasis(_ wide: Set<Int>) {
        guard !released, wide != borderWide else { return }
        borderWide = wide
        let work = workRevision.changeOutlines()
        let next = map
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let vertices = MapLayers.outlines(next, wide: wide).vertices
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsOutlineGeometry(work) else { return }
                self.outlines = self.buffer(vertices, stride: 6)
                self.onOutlines?()
            }
        }
    }
    var onOutlines: (() -> Void)?

    private(set) var reveal: Float = 1
    func setReveal(_ t: Float) {
        reveal = max(0, min(1, t))
        if base == nil { recolor() }
    }
    private(set) var base: (land: [Float], terrain: [Float], owners: [Int], palette: [RGB])? { didSet { revealTerrain = nil } }
    private var revealFields: MTLBuffer?
    private var revealFieldData: [Float]?
    private var revealTerrain: MTLBuffer?
    private func revealBuffers() -> (fields: MTLBuffer, terrain: MTLBuffer)? {
        guard let base else { return nil }
        if revealTerrain == nil { revealTerrain = Self.makeSafeBuffer(device: device, base.terrain, minLength: 16) }
        if revealFields == nil {
            var data = revealFieldData ?? []
            if data.count != map.vertices.count { data = MapLayers.revealFields(map) }
            revealFieldData = nil
            revealFields = Self.makeSafeBuffer(device: device, data, minLength: 16)
        }
        guard let a = revealFields, let b = revealTerrain else { return nil }
        return (a, b)
    }

    private(set) var display = DisplaySettings()
    func setDisplay(_ d: DisplaySettings) {
        let recolour = d.colorDensity != display.colorDensity
        let seaChanged = d.ocean != display.ocean, detailChanged = d.mapDetail != display.mapDetail
        display = d
        if seaChanged || detailChanged { uploadSea() }
        if recolour { rebuildAppearance() }
    }

    private func recolor() {
        if base == nil {
            var c = CellMesh.colors(map: map, mode: mode, nationColors: nationColors, highlightProvince: highlight, tint: tint, provinceColors: mode == .political ? fills : nil)
            if terrainBase?.count != c.count { terrainBase = CellMesh.colors(map: map, mode: .terrain, nationColors: nationColors) }
            var terrain = terrainBase ?? CellMesh.colors(map: map, mode: .terrain, nationColors: nationColors)
            if mode == .political && display.colorDensity < 1 {
                let k = fills != nil ? Float(max(0.84, display.colorDensity)) : Float(max(0, display.colorDensity))
                for i in 0..<min(c.count, terrain.count) where i % 4 != 3 { c[i] = terrain[i] + (c[i] - terrain[i]) * k }
            }
            if shade.count != map.vertices.count / 2 { shade = MapLayers.vertexHillshade(map) }
            let safeLimit = min(shade.count, c.count / 4, terrain.count / 4)
            for v in 0..<safeLimit {
                let k = shade[v], o = v * 4
                for j in 0..<3 {
                    c[o + j] = min(1, c[o + j] * k)
                    terrain[o + j] = min(1, terrain[o + j] * k)
                }
            }
            base = (c, terrain, map.meta.provinces.map(\.nation), nationColors)
        }
        guard let base else { return }
        let c = base.land
        guard c.count == vertexCount * 4 else { return }
        let colourBytes = c.count * MemoryLayout<Float>.stride
        let uploaded = colorBufferPool.write(device: device, length: max(16, colourBytes)) { buffer in
            c.withUnsafeBytes { raw in
                if let ptr = raw.baseAddress { memcpy(buffer.contents(), ptr, colourBytes) }
            }
        }
        if let b = uploaded {
            let now = clock(), began = CACurrentMediaTime()
            defer { if let probe = Self.frameProbe, fadeOnRecolor { probe.recolor.append((CACurrentMediaTime() - began) * 1000) } }
            let fade = fadeOnRecolor && reveal >= 1 && colors.length == b.length
            let handed = fade ? washHandover(next: c, owners: base.owners, now: now) : []
            let vp = washTopology?.vertexProvince
            landFade.set(c, at: now, fade: fade, instant: { v in
                guard !handed.isEmpty, let vp, v < vp.count else { return false }
                return handed.contains(Int(vp[v]))
            })
            if !fade && reveal >= 1 && washViewSwitch { washViewChanged() }
            rebuildInkOwners()
            if landFade.fading(at: now) {
                let previousBytes = landFade.from.count * MemoryLayout<Float>.stride
                previousColors = prevColorBufferPool.write(device: device, length: max(16, previousBytes)) { pb in
                    landFade.from.withUnsafeBytes { raw in
                        if let ptr = raw.baseAddress { memcpy(pb.contents(), ptr, previousBytes) }
                    }
                }
            } else { previousColors = nil }
            colors = b
        }
    }
    private let colorBufferPool = MapBufferPool()
    private let prevColorBufferPool = MapBufferPool()
    private(set) var shade: [Float] = []
    private(set) var terrainBase: [Float]?

    static func texture(_ device: MTLDevice, _ image: CGImage) -> MTLTexture? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: w * 4)
        return t
    }

    struct ArmySprite: Equatable {
        var army: Int; var x: Float; var y: Float; var unit: String; var nation: Int; var selected: Bool; var key = ""; var tier = 1; var banner = 0; var reorganizing = false
        var fighting = false
        var retreating = false
        var culture: String = ""
        var embarked: Bool = false
        var startX: Float? = nil
        var startY: Float? = nil
        /// v16.4.0：路径参数化本地航位推演契约（服务端一次下发固定路线，客户端 120Hz 沿路无顿挫自走）
        var pathHash: UInt32 = 0
        var pathSpeed: Float = 0
        var pathPoints: [SIMD2<Float>] = []
    }

    /// v16.4.0：客户端 120Hz 路径参数化航位推演器（Path-Parametric Dead Reckoner）
    private struct PathMotionState {
        var hash: UInt32
        var points: [SIMD2<Float>]
        var cumDist: [Float]
        var totalDist: Float
        var localDist: Float
        var speedPerSimDay: Float
        var correctionVel: Float
        var lastAnchor: SIMD2<Float>
        var lastUpdateTime: CFTimeInterval
        var lastServerTime: CFTimeInterval

        init?(hash: UInt32, start: SIMD2<Float>, waypoints: [SIMD2<Float>], speedPerSimDay: Float, anchor: SIMD2<Float>, now: CFTimeInterval) {
            guard start.x.isFinite, start.y.isFinite, speedPerSimDay.isFinite, speedPerSimDay > 0.001, !waypoints.isEmpty else { return nil }
            var pts = [SIMD2<Float>]()
            pts.reserveCapacity(waypoints.count + 1)
            pts.append(start)
            var cum = [Float]()
            cum.reserveCapacity(waypoints.count + 1)
            cum.append(0)
            var total: Float = 0
            for wp in waypoints where wp.x.isFinite && wp.y.isFinite {
                let prev = pts[pts.count - 1]
                let d = hypot(wp.x - prev.x, wp.y - prev.y)
                if d > 0.05 {
                    total += d
                    pts.append(wp)
                    cum.append(total)
                }
            }
            guard pts.count >= 2, total > 0.1 else { return nil }
            self.hash = hash
            self.points = pts
            self.cumDist = cum
            self.totalDist = total
            self.localDist = 0
            self.speedPerSimDay = speedPerSimDay
            self.correctionVel = 0
            self.lastAnchor = anchor
            self.lastUpdateTime = now
            self.lastServerTime = now
        }

        mutating func advance(to now: CFTimeInterval, simDaysPerSec: Double) {
            let dt = now - lastUpdateTime
            guard dt.isFinite, dt > 0 else { return }
            lastUpdateTime = now
            let clampedDt = min(0.08, dt)
            guard simDaysPerSec.isFinite, simDaysPerSec > 0.001 else { return }
            // v17.8.0（#216 根治弱网走过头）：严禁 6.0s 盲目狂奔！
            // 超过 0.12s 静默即指数减速，超过 0.35s 平滑悬停等待服务端，绝不冲过头再被拉回！
            let silence = max(0.0, now - lastServerTime)
            let baseVel = Double(speedPerSimDay) * simDaysPerSec
            let phaseRate = baseVel > 1e-4 ? max(0.12, min(1.45, 1.0 + Double(correctionVel) / baseVel)) : 1.0
            let nextDist = MotionSmoothingV178.WeakNetMotion.advanceMonotonic(
                currentDist: Double(localDist),
                totalDist: Double(totalDist),
                baseVel: baseVel,
                phaseRate: phaseRate,
                silenceSec: silence,
                dt: clampedDt
            )
            localDist = Float(nextDist)
            correctionVel *= exp(-Float(clampedDt) * 3.8)
            if abs(correctionVel) < 0.01 { correctionVel = 0 }
        }

        func sample(atDist d: Float) -> (pos: SIMD2<Float>, tangent: SIMD2<Float>, reachedEnd: Bool) {
            let clamped = min(totalDist, max(0, d))
            let n = points.count
            if n < 2 { return (points.first ?? .zero, SIMD2(1, 0), true) }
            if clamped >= totalDist - 1e-4 {
                let a = points[n - 2], b = points[n - 1]
                let delta = b - a
                let len = hypot(delta.x, delta.y)
                let tan = len > 1e-4 ? (delta / len) : SIMD2(1, 0)
                return (b, tan, true)
            }
            var seg = 0
            while seg + 1 < n - 1 && cumDist[seg + 1] < clamped {
                seg += 1
            }
            let d0 = cumDist[seg], d1 = cumDist[seg + 1]
            let span = max(1e-4, d1 - d0)
            let t = min(1, max(0, (clamped - d0) / span))
            let a = points[seg], b = points[seg + 1]
            let pos = a + (b - a) * t
            let delta = b - a
            let len = hypot(delta.x, delta.y)
            let tan = len > 1e-4 ? (delta / len) : SIMD2(1, 0)
            return (pos, tan, false)
        }

        func project(point p: SIMD2<Float>) -> (dist: Float, perpErr: Float) {
            var bestDist: Float = 0
            var bestErrSq: Float = .greatestFiniteMagnitude
            let n = points.count
            guard n >= 2 else { return (0, .greatestFiniteMagnitude) }
            for i in 0..<(n - 1) {
                let a = points[i], b = points[i + 1]
                let ab = b - a
                let lenSq = ab.x * ab.x + ab.y * ab.y
                let t: Float
                if lenSq > 1e-5 {
                    let ap = p - a
                    t = min(1, max(0, (ap.x * ab.x + ap.y * ab.y) / lenSq))
                } else {
                    t = 0
                }
                let proj = a + ab * t
                let dx = p.x - proj.x, dy = p.y - proj.y
                let errSq = dx * dx + dy * dy
                if errSq < bestErrSq {
                    bestErrSq = errSq
                    bestDist = cumDist[i] + t * (cumDist[i + 1] - cumDist[i])
                }
            }
            return (bestDist, bestErrSq.squareRoot())
        }
    }

    var simDaysPerSecond: Double = 0
    private var pathMotions: [String: PathMotionState] = [:]
    var hasActivePathMotions: Bool {
        guard simDaysPerSecond > 0.001, !pathMotions.isEmpty else { return false }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        for pm in pathMotions.values {
            if pm.localDist < pm.totalDist - 0.1 && (now - pm.lastServerTime) < 6.0 { return true }
        }
        return false
    }
    /// v16.4.0：世界空间视锥裁剪追踪（大幅削减缩放近景时的军团与军牌顶点上传）
    private var lastViewportSize: CGSize = .zero
    private var culledWorldRect: CGRect = .null

    private func currentVisibleWorldRect(paddingMultiplier: Double = 1.0) -> CGRect {
        guard lastViewportSize.width > 1, lastViewportSize.height > 1, camera.scale.isFinite, camera.scale > 0.001 else {
            return .null
        }
        let halfW = (Double(lastViewportSize.width) * 0.5 / camera.scale) * paddingMultiplier
        let halfH = (Double(lastViewportSize.height) * 0.5 / camera.scale) * paddingMultiplier
        let minPad = max(48.0, 140.0 / camera.scale)
        return CGRect(
            x: camera.centerX - halfW - minPad,
            y: camera.centerY - halfH - minPad,
            width: (halfW + minPad) * 2.0,
            height: (halfH + minPad) * 2.0
        )
    }

    private var unitTextures: [String: MTLTexture] = [:]
    private var route: (buffer: MTLBuffer, count: Int)?
    private(set) var armySprites: [ArmySprite] = []
    private var dying: [ArmySprite] = []
    var deathDelays: [String: Double] = [:]
    private var routePoints: [SIMD2<Float>] = []
    /// v14.0.0：每军 4 点时间戳轨迹环 + Render-Behind Fritsch-Carlson 单调三次 Hermite 插值 + 平滑航向/散开阻尼 + 稳定 FNV1a 动画相位种子！
    private struct TrajectorySample {
        let t: CFTimeInterval
        let pos: SIMD2<Float>
    }
    private var trajectories: [String: [TrajectorySample]] = [:]
    private var stableSeeds: [String: Float] = [:]
    private var smoothSpread: [String: SIMD2<Float>] = [:]
    private var smoothHeading: [String: SIMD2<Float>] = [:]
    private var smoothMoveBlend: [String: Float] = [:]
    private var lastEvalFrameTime: CFTimeInterval = 0
    private var emaStepInterval: Double = 0.085
    private var emaJitter: Double = 0.014
    private var adaptiveJitter = MotionSmoothingV178.AdaptiveJitterBuffer(initialDelay: 0.085)
    private var lastArrivalTime: CFTimeInterval = 0
    /// v17.8.0（#220）：远程弱网静默超过 0.85s 标记，供 HUD 轻提示同步中。
    var isWeakNetworkSyncing: Bool {
        lastArrivalTime > 0 && (CACurrentMediaTime() - lastArrivalTime) > 0.85 && hasActivePathMotions
    }
    private var activeUntilTime: CFTimeInterval = 0
    private var lastEvaluatedSprites: [(sprite: ArmySprite, pos: SIMD2<Float>, dir: SIMD2<Float>, moveBlend: Float, spread: SIMD2<Float>, seed: Float, fade: Float)] = []

    private var legFrom: [String: SIMD2<Float>] = [:]
    private var legTo: [String: SIMD2<Float>] = [:]
    private var legStart: CFTimeInterval = 0
    private var legLength: CFTimeInterval = 0.3
    private var fresh = Set<String>()
    private var chasing = false
    var tweenDuration: CFTimeInterval = 0.3
    var tweenEase = true
    /// v16.10.0：将高频运动动画（行军/漂移/淡隐/晕染/标签）与低频氛围着色器（天气/战场火花）分离，
    /// 使仅剩纯大气特效时自动降至 15–30Hz，暂停且画面静止时彻底归零 0% GPU 休眠！
    var isMotionAnimating: Bool { chasing || hasActivePathMotions || fading || washesAnimating || (metalLabels?.isAnimating == true) }
    var isAnimating: Bool { isMotionAnimating || hasActiveGPUFx }

    private var cachedPlacedSprites: [(sprite: ArmySprite, x: Float, y: Float)] = []
    private var cachedPlacedSpritesTime: CFTimeInterval = -1
    private var cachedPlacedSpritesRevision: UInt64 = 0
    private var armySpritesRevision: UInt64 = 0
    /// v18.0.0 军队驻停滞回时间戳：连续静止 ≥ 0.25s 才进入散开编队，消除启停瞬间横跳抖动。
    private var stationarySince: [String: CFTimeInterval] = [:]

    /// Render-Behind 自适应延迟窗口（v17.8.0 #219）：融合 `AdaptiveJitterBuffer` 动态抖动平滑，彻底消除弱网超调回拉与刹车顿挫！
    private var renderDelay: Double {
        let base = max(adaptiveJitter.renderDelay, min(0.24, max(0.06, emaStepInterval + 1.15 * emaJitter)))
        return tweenDuration.isFinite && tweenDuration > 0 ? min(0.28, max(base, min(0.18, tweenDuration * 0.72))) : base
    }

    private func stableSeed(for key: String) -> Float {
        if let s = stableSeeds[key] { return s }
        var h: UInt32 = 2166136261
        for b in key.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        let phase = Float(h & 0xFFFF) / 65536.0 * (Float.pi * 2.0)
        if stableSeeds.count > 4096 { stableSeeds.removeAll(keepingCapacity: true) }
        stableSeeds[key] = phase
        return phase
    }

    /// Fritsch-Carlson 单调三次 Hermite 轨迹采样：C¹ 速度连续、绝对无超调、无折返回弹！
    private func sampleTrajectory(_ samples: [TrajectorySample], at evalT: CFTimeInterval) -> (pos: SIMD2<Float>, vel: SIMD2<Float>, moving: Bool) {
        guard let first = samples.first, let last = samples.last else { return (.zero, .zero, false) }
        if samples.count == 1 || evalT <= first.t {
            return (first.pos, .zero, false)
        }
        if evalT >= last.t {
            // 到达最新样本后平稳停驻，禁止老版本 coast 超调回拉！
            let n = samples.count
            let dt = max(1e-4, last.t - samples[n - 2].t)
            let d = last.pos - samples[n - 2].pos
            let speed = (d.x * d.x + d.y * d.y).squareRoot() / Float(dt)
            let decay = max(0.0, 1.0 - Float((evalT - last.t) / 0.14))
            return (last.pos, (d / Float(dt)) * decay, speed > 0.35 && decay > 0.05)
        }
        // 查找包围 evalT 的区间 [i, i+1]
        var idx = samples.count - 2
        for k in 0..<(samples.count - 1) {
            if evalT >= samples[k].t && evalT <= samples[k + 1].t { idx = k; break }
        }
        let p1 = samples[idx], p2 = samples[idx + 1]
        let h = max(1e-4, p2.t - p1.t)
        let u = Float(max(0.0, min(1.0, (evalT - p1.t) / h)))
        let sec = (p2.pos - p1.pos) / Float(h)
        let secLen = (sec.x * sec.x + sec.y * sec.y).squareRoot()

        func clampedTangent(_ prev: SIMD2<Float>?, _ next: SIMD2<Float>?) -> SIMD2<Float> {
            switch (prev, next) {
            case (let a?, let b?):
                // 折角过大或反向时衰减切线，保证 Fritsch-Carlson 单调性
                let la = (a.x * a.x + a.y * a.y).squareRoot()
                let lb = (b.x * b.x + b.y * b.y).squareRoot()
                if la < 1e-4 || lb < 1e-4 { return .zero }
                let cosAng = (a.x * b.x + a.y * b.y) / (la * lb)
                if cosAng < -0.2 { return .zero }
                var avg = (a + b) * 0.5
                let avgLen = (avg.x * avg.x + avg.y * avg.y).squareRoot()
                let cap = min(la, lb) * 1.35
                if avgLen > cap && avgLen > 1e-5 { avg *= cap / avgLen }
                return avg
            case (let a?, nil): return a * 0.85
            case (nil, let b?): return b * 0.85
            case (nil, nil): return .zero
            }
        }
        let prevSec: SIMD2<Float>? = idx > 0 ? (p1.pos - samples[idx - 1].pos) / Float(max(1e-4, p1.t - samples[idx - 1].t)) : nil
        let nextSec: SIMD2<Float>? = (idx + 2 < samples.count) ? (samples[idx + 2].pos - p2.pos) / Float(max(1e-4, samples[idx + 2].t - p2.t)) : nil
        let m1 = clampedTangent(prevSec, sec) * Float(h)
        let m2 = clampedTangent(sec, nextSec) * Float(h)

        let u2 = u * u, u3 = u2 * u
        let pos = p1.pos * (2 * u3 - 3 * u2 + 1)
            + m1 * (u3 - 2 * u2 + u)
            + p2.pos * (3 * u2 - 2 * u3)
            + m2 * (u3 - u2)
        let dPosDu = p1.pos * (6 * u2 - 6 * u)
            + m1 * (3 * u2 - 4 * u + 1)
            + p2.pos * (6 * u - 6 * u2)
            + m2 * (3 * u2 - 2 * u)
        let vel = dPosDu / Float(h)
        let safePos = (pos.x.isFinite && pos.y.isFinite) ? pos : p2.pos
        return (safePos, vel, secLen > 0.25)
    }

    /// 商船专用线性轨迹插值：绝对无速度外推、无靠港折返过冲抖动。
    private func sampleLinear(_ samples: [TrajectorySample], at evalT: CFTimeInterval) -> SIMD2<Float> {
        guard let first = samples.first, let last = samples.last else { return .zero }
        if samples.count == 1 || evalT <= first.t { return first.pos }
        if evalT >= last.t { return last.pos }
        var idx = samples.count - 2
        for k in 0..<(samples.count - 1) {
            if evalT >= samples[k].t && evalT <= samples[k + 1].t { idx = k; break }
        }
        let p1 = samples[idx], p2 = samples[idx + 1]
        let h = max(1e-4, p2.t - p1.t)
        let u = Float(max(0.0, min(1.0, (evalT - p1.t) / h)))
        let pos = p1.pos + (p2.pos - p1.pos) * u
        return (pos.x.isFinite && pos.y.isFinite) ? pos : p2.pos
    }

    private func progress(_ now: CFTimeInterval) -> Float {
        guard now.isFinite, legStart.isFinite, legLength.isFinite, legLength > 1e-6 else { return 1 }
        return Float(max(0.0, min(1.0, (now - legStart) / legLength)))
    }
    func displayedPoint(_ s: ArmySprite) -> SIMD2<Float> { displayed(s) }
    private func displayed(_ s: ArmySprite) -> SIMD2<Float> {
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        if !s.key.isEmpty, var pm = pathMotions[s.key] {
            pm.advance(to: now, simDaysPerSec: simDaysPerSecond)
            return pm.sample(atDist: pm.localDist).pos
        }
        if !s.key.isEmpty, let samples = trajectories[s.key] {
            if s.unit == "Merchant" { return sampleLinear(samples, at: now - renderDelay) }
            return sampleTrajectory(samples, at: now - renderDelay).pos
        }
        return (s.x.isFinite && s.y.isFinite) ? SIMD2(s.x, s.y) : .zero
    }
    static func hermite(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ m0: SIMD2<Float>, _ t: Float) -> SIMD2<Float> {
        let fallback = (b.x.isFinite && b.y.isFinite) ? b : ((a.x.isFinite && a.y.isFinite) ? a : SIMD2<Float>(0, 0))
        guard a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite, m0.x.isFinite, m0.y.isFinite, t.isFinite else { return fallback }
        let clamped = min(1, max(0, t))
        let t2 = clamped * clamped, t3 = t2 * clamped
        let p = a * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + clamped) + b * (3 * t2 - 2 * t3) + (b - a) * (t3 - t2)
        return (p.x.isFinite && p.y.isFinite) ? p : fallback
    }
    private var legLead: [String: SIMD2<Float>] = [:]
    private(set) var spread: [String: SIMD2<Float>] = [:]
    private func advanceChase(at time: CFTimeInterval) -> Float {
        let t = progress(time)
        chasing = time < activeUntilTime || hasActivePathMotions || (!dying.isEmpty && t < 1.0)
        return t
    }

    static func iconZoom(_ scale: Double) -> Double {
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1
        return 1.12 * min(21.0 / 3.0112, max(6.8 / 3.0112, safeScale * 0.66))
    }
    static func iconPoints(_ scale: Double, iconScale: Double) -> Double {
        let safeIcon = (iconScale.isFinite && iconScale > 0) ? iconScale : 1
        return 2.56 * 0.84 * 0.35 * (1600.0 / 240.0) * 0.6 * safeIcon * iconZoom(scale)
    }
    func placedSprites() -> [(sprite: ArmySprite, x: Float, y: Float)] {
        guard !armySprites.isEmpty else { return [] }
        let now = pinnedFrameTime ?? CACurrentMediaTime()
        let activeMotion = chasing || hasActivePathMotions
        if cachedPlacedSpritesRevision == armySpritesRevision && cachedPlacedSpritesTime >= 0 {
            if (!activeMotion && cachedPlacedSpritesTime == .infinity) || abs(now - cachedPlacedSpritesTime) < 0.003 {
                return cachedPlacedSprites
            }
        }
        let evalT = now - renderDelay
        let result = armySprites.map { s -> (sprite: ArmySprite, x: Float, y: Float) in
            if !s.key.isEmpty, var pm = pathMotions[s.key] {
                pm.advance(to: now, simDaysPerSec: simDaysPerSecond)
                let p = pm.sample(atDist: pm.localDist).pos
                return (s, p.x, p.y)
            }
            if !s.key.isEmpty, let samples = trajectories[s.key] {
                let p = (s.unit == "Merchant") ? sampleLinear(samples, at: evalT) : sampleTrajectory(samples, at: evalT).pos
                return (s, p.x, p.y)
            }
            return (s, s.x, s.y)
        }
        cachedPlacedSprites = result
        cachedPlacedSpritesRevision = armySpritesRevision
        cachedPlacedSpritesTime = activeMotion ? now : .infinity
        return result
    }

    func setArmies(_ rawSprites: [ArmySprite], route rawPoints: [SIMD2<Float>], snap: Bool = false) {
        let sprites = rawSprites.filter { $0.x.isFinite && $0.y.isFinite }
        let points = rawPoints.filter { $0.x.isFinite && $0.y.isFinite }
        if snap || sprites != armySprites {
            let now = CACurrentMediaTime()
            if !snap && lastArrivalTime > 0 {
                let dt = now - lastArrivalTime
                if dt > 0.015 && dt < 1.2 {
                    let jitter = abs(dt - emaStepInterval)
                    emaStepInterval = emaStepInterval * 0.82 + dt * 0.18
                    emaJitter = emaJitter * 0.80 + jitter * 0.20
                }
            }
            _ = adaptiveJitter.observeArrival(at: now)
            lastArrivalTime = now
            let previousReorg = Dictionary(armySprites.map { ($0.key, $0.reorganizing) }, uniquingKeysWith: { a, _ in a })
            let safeTween = tweenDuration.isFinite ? tweenDuration : 0.3
            let newLength = snap ? 0 : max(0.045, safeTween)
            var nextTraj = [String: [TrajectorySample]]()
            nextTraj.reserveCapacity(sprites.count)
            var nextPaths = [String: PathMotionState]()
            nextPaths.reserveCapacity(min(sprites.count, 160))
            var fading = Set<String>()
            var from = [String: SIMD2<Float>](), to = [String: SIMD2<Float>]()
            let evalTNow = now - renderDelay

            for s in sprites where !s.key.isEmpty {
                let target = SIMD2(s.x, s.y)
                let isFleet = (s.unit == "Fleet")
                let clampedSpeed: Float = isFleet ? min(s.pathSpeed, 20.0) : s.pathSpeed
                // v16.4.0：路径参数化 120Hz 航位推演更新（同一路径静音期间零回拉，服务端心跳锚点平滑相位校准，换路 C⁰ 无缝接续）
                // v17.1.1：客户端同步对舰队 pathSpeed 设安全上限，即便连接旧版云服也绝不狂飙瞬移；商船不走路径超调。
                if !snap && !s.fighting && s.unit != "Merchant" && s.pathHash != 0 && clampedSpeed > 0.001 && !s.pathPoints.isEmpty {
                    if var existing = pathMotions[s.key], existing.hash == s.pathHash {
                        existing.advance(to: now, simDaysPerSec: simDaysPerSecond)
                        let anchorMoved = hypot(target.x - existing.lastAnchor.x, target.y - existing.lastAnchor.y) > 0.025
                        let tailExtended: Bool = {
                            guard let newTail = s.pathPoints.last, let oldTail = existing.points.last else { return false }
                            return hypot(newTail.x - oldTail.x, newTail.y - oldTail.y) > 4.0
                        }()
                        existing.speedPerSimDay = clampedSpeed
                        existing.lastServerTime = now
                        if tailExtended {
                            let curPos = existing.sample(atDist: existing.localDist).pos
                            if let rebuilt = PathMotionState(hash: s.pathHash, start: curPos, waypoints: s.pathPoints, speedPerSimDay: clampedSpeed, anchor: target, now: now) {
                                existing = rebuilt
                            }
                        } else if anchorMoved {
                            let proj = existing.project(point: target)
                            let phaseErr = proj.dist - existing.localDist
                            let perpTol: Float = isFleet ? 48 : 28
                            // v17.8.0（#217 根治弱网被拉回）：
                            // 同路径上若客户端因轻微超前导致 `phaseErr < 0`，严禁瞬间拉回 `target`！
                            // 仅在真正偏离航路（`perpErr > perpTol`）或严重掉队（`phaseErr > 60`）时平滑重接，且始终从当前视觉点 `curPos` 连续出发。
                            if proj.perpErr > perpTol || phaseErr > (isFleet ? 96 : 64) {
                                let curPos = existing.sample(atDist: existing.localDist).pos
                                let startPt = hypot(curPos.x - target.x, curPos.y - target.y) < (isFleet ? 96 : 56) ? curPos : target
                                if let rebuilt = PathMotionState(hash: s.pathHash, start: startPt, waypoints: s.pathPoints, speedPerSimDay: clampedSpeed, anchor: target, now: now) {
                                    existing = rebuilt
                                }
                            } else {
                                let baseVel = Double(existing.speedPerSimDay) * max(0.5, simDaysPerSecond)
                                let mult = MotionSmoothingV178.WeakNetMotion.phaseRateMultiplier(phaseErr: Double(phaseErr), baseVel: baseVel)
                                existing.correctionVel = Float((mult - 1.0) * baseVel)
                                existing.lastAnchor = target
                            }
                        }
                        nextPaths[s.key] = existing
                    } else {
                        // 新起步或改道：从当前视觉位置无缝接轨新路径（零瞬移、零停顿）
                        var startPt = target
                        if var oldPath = pathMotions[s.key] {
                            oldPath.advance(to: now, simDaysPerSec: simDaysPerSecond)
                            let curVis = oldPath.sample(atDist: oldPath.localDist).pos
                            if hypot(curVis.x - target.x, curVis.y - target.y) < 28 { startPt = curVis }
                        } else if let ring = trajectories[s.key] {
                            let curVis = sampleTrajectory(ring, at: evalTNow).pos
                            if hypot(curVis.x - target.x, curVis.y - target.y) < 28 { startPt = curVis }
                        }
                        if let pm = PathMotionState(hash: s.pathHash, start: startPt, waypoints: s.pathPoints, speedPerSimDay: clampedSpeed, anchor: target, now: now) {
                            nextPaths[s.key] = pm
                        }
                    }
                }
                if snap {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    continue
                }
                if let sx = s.startX, let sy = s.startY, sx.isFinite, sy.isFinite {
                    let origin = SIMD2(sx, sy)
                    nextTraj[s.key] = [TrajectorySample(t: now - renderDelay, pos: origin), TrajectorySample(t: now, pos: target)]
                    from[s.key] = origin; to[s.key] = target
                    continue
                }
                if s.reorganizing && previousReorg[s.key] != true {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    fading.insert(s.key)
                    continue
                }
                // 若刚才正沿路径滑行而现在停下/开战，把当前路径视觉点作为 Hermite 起点，平稳接住最后一小步！
                if nextPaths[s.key] == nil, var endedPath = pathMotions[s.key] {
                    endedPath.advance(to: now, simDaysPerSec: simDaysPerSecond)
                    let curVis = endedPath.sample(atDist: endedPath.localDist).pos
                    if hypot(curVis.x - target.x, curVis.y - target.y) < 36 {
                        nextTraj[s.key] = [TrajectorySample(t: now - max(0.05, emaStepInterval), pos: curVis), TrajectorySample(t: now, pos: target)]
                        from[s.key] = curVis; to[s.key] = target
                        continue
                    }
                }
                if var ring = trajectories[s.key], let last = ring.last {
                    let d = target - last.pos
                    let dist = (d.x * d.x + d.y * d.y).squareRoot()
                    if !dist.isFinite || dist > 120 {
                        ring = [TrajectorySample(t: now, pos: target)]
                    } else {
                        // 仅追加时间严格递增的新样本；若停驻超长后突然起步，插入起跑锚点消除瞬移
                        if dist > 0.002 && (now - last.t) > max(0.28, renderDelay * 2.2) {
                            ring = [TrajectorySample(t: now - max(0.05, emaStepInterval), pos: last.pos), TrajectorySample(t: now, pos: target)]
                        } else {
                            if now <= last.t {
                                ring[ring.count - 1] = TrajectorySample(t: last.t + 0.001, pos: target)
                            } else {
                                ring.append(TrajectorySample(t: now, pos: target))
                                if ring.count > 4 { ring.removeFirst(ring.count - 4) }
                            }
                        }
                    }
                    nextTraj[s.key] = ring
                    from[s.key] = last.pos; to[s.key] = target
                } else {
                    nextTraj[s.key] = [TrajectorySample(t: now, pos: target)]
                    from[s.key] = target; to[s.key] = target
                    // 商船、港口与舰队不触发淡入闪烁，避免航线切换或倍速跳帧时船只频闪
                    if !armySprites.isEmpty && s.unit != "Merchant" && s.unit != "Port" && s.unit != "Fleet" {
                        fading.insert(s.key)
                    }
                }
            }

            // v18.0.0 彻底消除军队「重影」：高速推演（simDaysPerSecond > 20）、合并整编或非交战离场绝不生成残影副本，
            // 仅低倍速下真正战殁（fighting）部队才留短促 0.18s 消散（最多 12 个）！
            var gone = [ArmySprite]()
            if !snap && simDaysPerSecond <= 20.0 {
                let keys = Set(sprites.map(\.key))
                let evalT = now - renderDelay
                for s in armySprites where !s.key.isEmpty && !keys.contains(s.key) && s.fighting && s.army >= 0 && s.unit != "Merchant" && s.unit != "Port" && gone.count < 12 {
                    var g = s
                    let p: SIMD2<Float>
                    if var oldPm = pathMotions[s.key] {
                        oldPm.advance(to: now, simDaysPerSec: simDaysPerSecond)
                        p = oldPm.sample(atDist: oldPm.localDist).pos
                    } else {
                        p = trajectories[s.key].map { sampleTrajectory($0, at: evalT).pos } ?? SIMD2(s.x, s.y)
                    }
                    g.key = "✝" + s.key; g.x = p.x; g.y = p.y; g.selected = false; g.fighting = false
                    nextTraj[g.key] = [TrajectorySample(t: now, pos: p)]
                    from[g.key] = p; to[g.key] = p; gone.append(g)
                }
            }
            pathMotions = snap ? [:] : nextPaths
            trajectories = nextTraj
            dying = gone
            legFrom = from; legTo = to; fresh = fading
            legStart = now; legLength = newLength
            // 动画保活窗口覆盖 Render-Behind 延迟 + 平滑收尾缓冲，CADisplayLink 不再中途误关重开！
            activeUntilTime = snap ? now : (now + renderDelay + max(0.22, newLength))
            armySprites = sprites
            armySpritesRevision &+= 1
            cachedPlacedSprites.removeAll(keepingCapacity: true)
            cachedPlacedSpritesTime = -1
            chasing = !snap || hasActivePathMotions
            rebuildArmies(at: now)
        }
        if points != routePoints {
            routePoints = points
            var mesh = ColoredMesh()
            let ink = RGB(0.55, 0.12, 0.08)
            for (a, b) in zip(points, points.dropFirst()) { mesh.segment(a.x, a.y, b.x, b.y, width: 1.1, ink, alpha: 0.85) }
            route = buffer(mesh.vertices, stride: 6)
        }
    }

    private var armyRoleBuffers: [String: [Float]] = [:]

    private func rebuildArmies(at frameNow: CFTimeInterval = CACurrentMediaTime()) {
        let sprites = armySprites + dying
        let ghosts = Set(dying.map(\.key))
        let iconSize = Float(2.56 * 0.84 * 0.35 * (1600.0 / 240.0) * 0.6)
        let dt = lastEvalFrameTime > 0 ? min(0.05, max(0.001, frameNow - lastEvalFrameTime)) : (1.0 / 60.0)
        lastEvalFrameTime = frameNow
        let dampFactor = Float(1.0 - exp(-dt * 14.0))
        let evalT = frameNow - renderDelay

        for key in armyRoleBuffers.keys {
            armyRoleBuffers[key]?.removeAll(keepingCapacity: true)
        }
        let reserveHint = max(96, sprites.count * 32)
        // 16 floats/vertex (64B 对齐): pos(2), corner(2), tint(4), size(1), dir(2), shift(2), anim(3: moveBlend, seed, unused)
        // v16.1.0：单次移出数组原位追加 96 浮点后放回，消除旧版每个 quad 96 次 String 字典哈希查找（rebuildArmies CPU 降 ~80%）。
        @inline(__always)
        func quad(_ role: String, _ at: SIMD2<Float>, _ c: RGB, _ fade: Float, _ size: Float, _ dir: SIMD2<Float>, _ sx: Float, _ sy: Float, _ moveBlend: Float, _ seed: Float) {
            var arr = armyRoleBuffers.removeValue(forKey: role) ?? []
            if arr.capacity < arr.count + 96 { arr.reserveCapacity(max(reserveHint, arr.count + 192)) }
            @inline(__always)
            func push(_ cx: Float, _ cy: Float) {
                arr.append(at.x); arr.append(at.y)
                arr.append(cx); arr.append(cy)
                arr.append(c.r); arr.append(c.g); arr.append(c.b); arr.append(fade)
                arr.append(size)
                arr.append(dir.x); arr.append(dir.y)
                arr.append(sx); arr.append(sy)
                arr.append(moveBlend); arr.append(seed); arr.append(0)
            }
            push(-0.5, -0.5); push(0.5, -0.5); push(-0.5, 0.5)
            push(-0.5, 0.5);  push(0.5, -0.5); push(0.5, 0.5)
            armyRoleBuffers[role] = arr
        }

        // 1. 逐军评估：有固定路径契约则走 120Hz Path-Parametric Dead Reckoner（零顿挫沿路滑行），其余走 Render-Behind 单调三次 Hermite
        var evaluatedPos = [SIMD2<Float>]()
        var evaluatedVel = [SIMD2<Float>]()
        var evaluatedMoving = [Bool]()
        evaluatedPos.reserveCapacity(sprites.count)
        evaluatedVel.reserveCapacity(sprites.count)
        evaluatedMoving.reserveCapacity(sprites.count)
        let simRate = simDaysPerSecond
        for a in sprites {
            if !a.key.isEmpty, var pm = pathMotions[a.key] {
                pm.advance(to: frameNow, simDaysPerSec: simRate)
                pathMotions[a.key] = pm
                let sampled = pm.sample(atDist: pm.localDist)
                let baseVel = pm.speedPerSimDay * Float(max(0, simRate))
                let moving = simRate > 0.001 && !sampled.reachedEnd && baseVel > 0.01 && (frameNow - pm.lastServerTime) < 6.0
                evaluatedPos.append(sampled.pos)
                evaluatedVel.append(moving ? sampled.tangent * baseVel : .zero)
                evaluatedMoving.append(moving)
            } else if let ring = trajectories[a.key] {
                let s = sampleTrajectory(ring, at: evalT)
                evaluatedPos.append(s.pos)
                evaluatedVel.append(s.vel)
                evaluatedMoving.append(s.moving)
            } else {
                evaluatedPos.append(SIMD2(a.x, a.y))
                evaluatedVel.append(.zero)
                evaluatedMoving.append(false)
            }
        }
        // v16.4.0：世界空间视锥裁剪（大军团近景缩放时跳过屏幕外 60%–85% 无效顶点构建与显存上传）
        let useFrustumCull = sprites.count > 64 && lastViewportSize.width > 1 && lastViewportSize.height > 1
        let cullRect = useFrustumCull ? currentVisibleWorldRect(paddingMultiplier: 1.55) : .null
        culledWorldRect = cullRect
        let cullMinX = Float(cullRect.minX), cullMaxX = Float(cullRect.maxX)
        let cullMinY = Float(cullRect.minY), cullMaxY = Float(cullRect.maxY)

        // 2. 平滑阻尼散开偏移 + 0.25s 驻停滞回（v18.0.0：杜绝启停瞬间横跳，单军驻城微微错位不压城标！）
        var targetSpread = [String: SIMD2<Float>]()
        do {
            let cell = max(0.001, iconSize * iconScale * 0.6)
            var cluster = [SIMD2<Int32>: [Int]]()
            for (i, a) in sprites.enumerated() where a.army >= 0 && !ghosts.contains(a.key) {
                if evaluatedMoving[i] {
                    stationarySince.removeValue(forKey: a.key)
                    continue
                }
                let since = stationarySince[a.key] ?? frameNow
                if stationarySince[a.key] == nil { stationarySince[a.key] = frameNow }
                guard (frameNow - since) >= 0.25 || simRate <= 0.01 else { continue }
                let e = evaluatedPos[i]
                guard e.x.isFinite && e.y.isFinite else { continue }
                let gx = max(-1_000_000, min(1_000_000, (e.x / cell).rounded()))
                let gy = max(-1_000_000, min(1_000_000, (e.y / cell).rounded()))
                cluster[SIMD2(Int32(gx), Int32(gy)), default: []].append(i)
            }
            for var list in cluster.values {
                if list.count > 1 {
                    list.sort { sprites[$0].key < sprites[$1].key }
                    let radius: Float = list.count <= 3 ? 0.44 : list.count <= 6 ? 0.62 : 0.80
                    for (j, i) in list.enumerated() {
                        let angle = Float(j) / Float(list.count) * 2 * .pi - .pi / 2
                        targetSpread[sprites[i].key] = SIMD2(cos(angle) * radius, sin(angle) * radius)
                    }
                } else if let only = list.first, !sprites[only].fighting {
                    // 单支陆军驻城时向东南微让 0.24 图标位，让城池徽章完整露出、军队与城名和谐共处
                    targetSpread[sprites[only].key] = SIMD2(0.24, 0.18)
                }
            }
        }
        var nextSpread = [String: SIMD2<Float>]()
        nextSpread.reserveCapacity(sprites.count)
        for a in sprites where a.army >= 0 && !ghosts.contains(a.key) {
            let tgt = targetSpread[a.key] ?? .zero
            let cur = smoothSpread[a.key] ?? tgt
            let blended = cur + (tgt - cur) * dampFactor
            if (blended.x * blended.x + blended.y * blended.y) > 1e-5 {
                nextSpread[a.key] = blended
            }
        }
        smoothSpread = nextSpread
        self.spread = nextSpread

        lastEvaluatedSprites.removeAll(keepingCapacity: true)
        lastEvaluatedSprites.reserveCapacity(sprites.count)

        for (idx, a) in sprites.enumerated() {
            let isGhost = ghosts.contains(a.key)
            let fade: Float = isGhost ? -2 - Float(min(0.85, max(0, (deathDelays[String(a.key.dropFirst())] ?? 0) / max(0.05, legLength)))) : fresh.contains(a.key) ? -1 : a.fighting ? 2 : a.retreating ? 0.55 : a.army <= -100_000 ? 0.99 : 1
            let o = nextSpread[a.key] ?? .zero
            let c = a.selected ? RGB(1, 0.93, 0.55) : nationColors.indices.contains(a.nation) ? nationColors[a.nation] : RGB(1, 1, 1)
            let role = UnitArt.role(a.unit)
            let at = evaluatedPos[idx]
            if !cullRect.isNull && !a.selected {
                if at.x < cullMinX || at.x > cullMaxX || at.y < cullMinY || at.y > cullMaxY { continue }
            }
            let vel = evaluatedVel[idx]
            let speed = (vel.x * vel.x + vel.y * vel.y).squareRoot()
            var dir = smoothHeading[a.key] ?? SIMD2(1, 0)
            if speed > 0.15 {
                let targetDir = vel / speed
                let mixed = dir + (targetDir - dir) * min(1.0, dampFactor * 1.15)
                let ml = (mixed.x * mixed.x + mixed.y * mixed.y).squareRoot()
                if ml > 1e-4 { dir = mixed / ml }
                smoothHeading[a.key] = dir
            }
            let targetBlend: Float = (evaluatedMoving[idx] && !isGhost) ? min(1.0, speed / 2.2) : 0.0
            let prevBlend = smoothMoveBlend[a.key] ?? targetBlend
            let moveBlend = prevBlend + (targetBlend - prevBlend) * dampFactor
            smoothMoveBlend[a.key] = moveBlend
            let seed = stableSeed(for: a.key)

            if !isGhost {
                lastEvaluatedSprites.append((a, at, dir, moveBlend, o, seed, fade))
            }

            let size = iconSize * iconScale * (a.unit == "Port" ? 0.7 : a.unit == "Merchant" ? 0.75 : 1) * (a.selected ? 1.3 : 1)
            let resolvedRole: String = (a.embarked || a.unit == "Transport") ? "Transport" : role
            let isNavalPiece = (resolvedRole == "Fleet" || resolvedRole == "Transport")

            if a.banner > 0 {
                let k: Float = 0.62
                quad("banner", at, a.banner == 2 ? RGB(0.95, 0.76, 0.24) : RGB(0.78, 0.20, 0.14), fade, size * k, dir, (0.52 + o.x) / k, (-0.42 + o.y) / k, moveBlend, seed)
            }
            if isNavalPiece, unitTextures["0fleetwake"] != nil {
                quad("0fleetwake", at, RGB(0.95, 0.98, 1.0), fade, size * 1.24, dir, o.x / 1.24, (0.22 + o.y) / 1.24, moveBlend, seed)
            }
            let token = !isNavalPiece && role != "Port" && role != "Merchant" && a.army > -100_000 && unitTextures["0plate"] != nil
            if token {
                quad("0plate", at, c, fade, size * 0.98, dir, o.x / 0.98, (0.14 + o.y) / 0.98, moveBlend, seed)
            }
            let piece: RGB = token
                ? RGB(0.86 + c.r * 0.14, 0.86 + c.g * 0.14, 0.86 + c.b * 0.14)
                : (isNavalPiece ? RGB(min(1, c.r * 1.10 + 0.12), min(1, c.g * 1.10 + 0.12), min(1, c.b * 1.10 + 0.12)) : c)
            let n = role == "Port" || a.army <= -100_000 ? 1 : max(1, min(3, a.tier))
            let layout: [(Float, Float, Float)] = {
                if isNavalPiece {
                    return n == 1 ? [(0, 0, 1.08)]
                        : n == 2 ? [(-0.32, -0.14, 0.78), (0.10, 0.04, 1.08)]
                        : [(-0.38, -0.10, 0.74), (0.38, -0.10, 0.74), (0, 0.06, 1.10)]
                }
                return n == 1 ? [(0, -0.06, 1)] : n == 2 ? [(0.26, -0.16, 0.74), (0, -0.04, 1)]
                    : [(-0.28, -0.16, 0.70), (0.28, -0.16, 0.70), (0, -0.04, 1)]
            }()
            for (i, (dx, dy, k)) in layout.enumerated() {
                let shade: Float = i < layout.count - 1 && n > 1 ? 0.90 : 1
                quad(resolvedRole, at, RGB(piece.r * shade, piece.g * shade, piece.b * shade), fade, size * k, dir, (dx + o.x) / k, (dy + o.y) / k, moveBlend, seed)
            }
        }
        func roleLayerOrder(_ key: String) -> Int {
            switch key {
            case "0fleetwake": return 0
            case "banner": return 1
            case "0plate": return 2
            default: return 3
            }
        }
        units = armyRoleBuffers.keys.sorted {
            let oa = roleLayerOrder($0), ob = roleLayerOrder($1)
            return oa != ob ? oa < ob : $0 < $1
        }.compactMap { role -> (texture: MTLTexture, buffer: MTLBuffer, count: Int, pool: MapBufferPool)? in
            guard let data = armyRoleBuffers[role], !data.isEmpty, let texture = unitTextures[role] else { return nil }
            let byteLen = data.count * MemoryLayout<Float>.stride
            let pool = unitBufferPool[role] ?? MapBufferPool()
            unitBufferPool[role] = pool
            let uploaded = pool.write(device: device, length: byteLen, capacity: max(256, byteLen * 3 / 2)) { buffer in
                data.withUnsafeBytes { raw in
                    if let base = raw.baseAddress { memcpy(buffer.contents(), base, byteLen) }
                }
            }
            guard let buffer = uploaded else { return nil }
            return (texture: texture, buffer: buffer, count: data.count / 16, pool: pool)
        }
    }
    private var unitBufferPool: [String: MapBufferPool] = [:]
    private var mipmapFollowUpScheduled = false

    var showArmies = true
    var iconScale: Float = 1 { didSet { if iconScale != oldValue { rebuildArmies() } } }
    static var prepared: MapLayers.Prepared?

    /// 局部天时灾异地貌着染表（最多 12 处，纯解析距离无噪声，0 处时片元跳过循环零开销）。
    private var weatherUniforms: [SIMD4<Float>] = Array(repeating: .zero, count: 13)
    func setWeatherZones(_ zones: [(x: Float, y: Float, radius: Float, kind: Float)]) {
        var next = [SIMD4<Float>](repeating: .zero, count: 13)
        let capped = min(12, zones.count)
        next[0] = SIMD4(Float(capped), 0, 0, 0)
        for i in 0..<capped {
            let z = zones[i]
            next[i + 1] = SIMD4(z.x, z.y, max(24, z.radius), z.kind)
        }
        weatherUniforms = next
    }

    private func buffer(_ data: [Float], stride: Int) -> (MTLBuffer, Int)? {
        guard stride > 0, !data.isEmpty, let b = device.makeBuffer(bytes: data, length: data.count * 4, options: .storageModeShared) else { return nil }
        return (b, data.count / stride)
    }

    func setAppearance(mode: MapMode, highlight: Int?, tint: [Int: RGB] = [:], fills: [RGB]? = nil, view: String = "") {
        guard mode != self.mode || highlight != self.highlight || tint != self.tint || fills != self.fills || view != viewKey else { return }
        let data = mode == self.mode && highlight == self.highlight && tint == self.tint && view == viewKey && fills != nil && self.fills != nil
        let highlightOnly = mode == self.mode && tint == self.tint && fills == self.fills && view == viewKey
        self.mode = mode; self.highlight = highlight; self.tint = tint; self.fills = fills; viewKey = view
        rebuildAppearance(fade: data, viewSwitch: !data && !highlightOnly)
    }
    private var washViewSwitch = false
    private func rebuildAppearance(fade: Bool = false, viewSwitch: Bool = true) {
        guard !released else { return }
        let work = workRevision.changeAppearance(), map = self.map
        let inputs = BaseInputs(mode: mode, nationColors: nationColors, highlight: highlight, tint: tint, fills: fills, density: Float(display.colorDensity), terrain: terrainBase, shade: shade, needsShadedTerrain: reveal < 1)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard self != nil else { return }
            let colours = MapRenderer.baseColors(map, inputs)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.released, self.workRevision.acceptsColours(work) else { return }
                self.workRevision.installColours(work)
                if self.terrainBase == nil { self.terrainBase = colours.terrainBase }
                if self.shade.isEmpty { self.shade = colours.shade }
                self.base = (colours.land, colours.terrain, map.meta.provinces.map(\.nation), inputs.nationColors)
                self.fadeOnRecolor = fade
                self.washViewSwitch = viewSwitch
                self.recolor()
                self.washViewSwitch = false
                self.fadeOnRecolor = false
                self.onOutlines?()
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    /// 在 CPU 单次预算出四季色温系数与四季权重 `(winter, spring, summer, autumn)`，海陆片元零三角函数、零噪声运算。
    /// 政区模式下陆地色温严格克制（≤ ±3.5%），杜绝秋冬白雪/赭染把列国国色盖灰或混色；地形模式保留饱满四季色貌。
    private static func seasonalTints(phase: Float, lighting: Float, terrainMode: Bool) -> (land: SIMD4<Float>, sea: SIMD4<Float>, weights: SIMD4<Float>) {
        guard lighting.isFinite, phase.isFinite, lighting > 0.01, phase >= 0 else { return (SIMD4(1, 1, 1, 1), SIMD4(1, 1, 1, 1), SIMD4(0, 0, 0, 0)) }
        let ang = phase * Float.pi * 2
        func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
            let t = max(0, min(1, (x - a) / (b - a)))
            return t * t * (3 - 2 * t)
        }
        let wWinter = smooth(-0.14, 0.84, cos(ang))
        let wSpring = smooth(-0.14, 0.84, sin(ang))
        let wSummer = smooth(-0.14, 0.84, -cos(ang))
        let wAutumn = smooth(-0.14, 0.84, -sin(ang))
        let wSum = max(0.001, wWinter + wSpring + wSummer + wAutumn)
        let nW = wWinter / wSum, nSp = wSpring / wSum, nSu = wSummer / wSum, nA = wAutumn / wSum

        let landS = SIMD3<Float>(0.956, 1.058, 0.980) * nSp
            + SIMD3<Float>(1.052, 1.028, 0.924) * nSu
            + SIMD3<Float>(1.118, 0.982, 0.846) * nA
            + SIMD3<Float>(0.916, 0.962, 1.074) * nW
        let seaS = SIMD3<Float>(0.946, 1.052, 1.024) * nSp
            + SIMD3<Float>(1.024, 1.044, 0.978) * nSu
            + SIMD3<Float>(1.054, 0.974, 0.916) * nA
            + SIMD3<Float>(0.896, 0.950, 1.078) * nW
        let kLand = min(1, lighting) * (terrainMode ? 0.92 : 0.28)
        let kSea = min(1, lighting) * 0.88
        let lt = SIMD3<Float>(1, 1, 1) + (landS - SIMD3<Float>(1, 1, 1)) * kLand
        let st = SIMD3<Float>(1, 1, 1) + (seaS - SIMD3<Float>(1, 1, 1)) * kSea
        return (SIMD4(lt.x, lt.y, lt.z, 1), SIMD4(st.x, st.y, st.z, 1), SIMD4(nW, nSp, nSu, nA))
    }

    func draw(in view: MTKView) {
        guard !released else { return }
        let size = view.bounds.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        lastViewportSize = size
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        if let pinned = pinnedFrameTime, pinned.isFinite, abs(now - pinned) < 0.05 {
            frameTime = pinned
        } else {
            frameTime = now
        }
        pinnedFrameTime = nil
        let probe = Self.frameProbe
        var spriteProgress: Float = advanceChase(at: frameTime)
        if !camera.isValid {
            camera = MapCamera.cover(map: (Double(map.width), Double(map.height)), viewport: (Double(size.width), Double(size.height)))
        }
        let targetTex = pass.colorAttachments[0].texture ?? drawable.texture
        let dw = min(targetTex.width, drawable.texture.width), dh = min(targetTex.height, drawable.texture.height)
        guard dw > 0, dh > 0 else { return }

        let lightStrength: Float = (display.lighting ?? true) ? (Energy.hot ? 0.55 : 1.0) : 0.0
        let isTerrainMode = (mode == .terrain)
        let tints = Self.seasonalTints(phase: seasonPhase, lighting: lightStrength, terrainMode: isTerrainMode)
        var u = Uniforms(
            viewport: SIMD2(Float(size.width), Float(size.height)),
            center: SIMD2(Float(camera.centerX), Float(camera.centerY)),
            scale: Float(camera.scale),
            halfWidth: 0,
            alpha: 1,
            time: Float(frameTime.truncatingRemainder(dividingBy: 3600)),
            lighting: lightStrength,
            mapWidth: max(1, map.width),
            mapHeight: max(1, map.height),
            pad: seasonPhase,
            iconZoom: Float(Self.iconZoom(camera.scale)),
            pad2: isTerrainMode ? 1.0 : 0.0,
            pad3: 0,
            pad4: 0,
            landTint: tints.land,
            seaTint: tints.sea,
            seasonWeights: tints.weights
        )
        let uniformLength = MemoryLayout<Uniforms>.stride
        let fullScissor = MTLScissorRect(x: 0, y: 0, width: dw, height: dh)

        let vpW = Double(size.width), vpH = Double(size.height)
        let mapTL = camera.toScreen(x: 0, y: 0, viewport: (vpW, vpH))
        let mapBR = camera.toScreen(x: Double(map.width), y: Double(map.height), viewport: (vpW, vpH))
        let pxScaleX = Double(dw) / max(1, vpW), pxScaleY = Double(dh) / max(1, vpH)
        let rawX0 = (mapTL.x * pxScaleX).isFinite ? mapTL.x * pxScaleX : 0
        let rawY0 = (mapTL.y * pxScaleY).isFinite ? mapTL.y * pxScaleY : 0
        let rawX1 = (mapBR.x * pxScaleX).isFinite ? mapBR.x * pxScaleX : Double(dw)
        let rawY1 = (mapBR.y * pxScaleY).isFinite ? mapBR.y * pxScaleY : Double(dh)
        let sx0 = Int(max(0, min(Double(dw), floor(rawX0))))
        let sy0 = Int(max(0, min(Double(dh), floor(rawY0))))
        let sx1 = Int(max(Double(sx0), min(Double(dw), ceil(rawX1))))
        let sy1 = Int(max(Double(sy0), min(Double(dh), ceil(rawY1))))
        let mapScissor = MTLScissorRect(x: sx0, y: sy0, width: sx1 - sx0, height: sy1 - sy0)
        let deskVisible = sx0 > 0 || sy0 > 0 || sx1 < dw || sy1 < dh

        // v14.0.0/v16.4.0：每帧动画态按 VSync 实时推进 120Hz 路径航位推演/单调三次 Hermite；若平移动态移出视锥裁剪安全区亦立即补齐可见军团！
        if showArmies && !armySprites.isEmpty {
            let needsFrustumRefill: Bool = {
                guard !culledWorldRect.isNull else { return false }
                let vis = currentVisibleWorldRect(paddingMultiplier: 1.0)
                return !vis.isNull && !culledWorldRect.contains(vis)
            }()
            if chasing || hasActivePathMotions || !dying.isEmpty || needsFrustumRefill {
                rebuildArmies(at: frameTime)
            }
        }
        metalLabels?.flushMipmapsIfNeeded(commandBuffer: buffer, now: frameTime)

        // 深度缓冲纯片上 SRAM 暂态使用（.dontCare 零 DRAM 带宽写回）
        pass.depthAttachment.clearDepth = 1.0
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let noDepthState { encoder.setDepthStencilState(noDepthState) }

        // 0. 仅当缩远露出书案时绘制「御案织锦」背景（近景满屏看图时完全跳过，0 像素开销）
        if deskVisible {
            encoder.setScissorRect(fullScissor)
            encoder.setRenderPipelineState(deskPipeline)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }

        func quad(_ texture: MTLTexture?, _ pipeline: MTLRenderPipelineState, x: Float, y: Float, width: Float, height: Float) {
            guard let texture else { return }
            var q = QuadUniforms(origin: SIMD2(x, y), size: SIMD2(width, height))
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
            encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        func colored(_ layer: (buffer: MTLBuffer, count: Int)?, alpha: Float = 1) {
            guard let layer, layer.count > 0, alpha > 0 else { return }
            u.alpha = alpha
            encoder.setRenderPipelineState(coloredPipeline)
            encoder.setVertexBuffer(layer.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&u, length: uniformLength, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
            u.alpha = 1
        }

        if mapScissor.width > 0 && mapScissor.height > 0 {
            encoder.setScissorRect(mapScissor)
            let stage = reveal
            func ramp(_ from: Float) -> Float { min(1, max(0, (stage - from) / 0.07)) }

            // 1 & 2. v11.0.0 Early-Z 深度零过绘顺序：
            // 常规模式（stage >= 1）先绘不透明陆地写深度 z=0，再绘海面做 depth < 1.0 硬件早剔，跳过 60–80% 陆下无效海面片元！
            // 开卷动画阶段（stage < 1）维持海面先绘、陆地渐现。
            let minColorBytes = vertexCount * 16
            let minFieldBytes = vertexCount * 8
            let canDrawLand = indexCount > 0 && vertexCount > 0 && positions.length >= minFieldBytes && colors.length >= minColorBytes

            func drawLandPass() {
                guard canDrawLand else { return }
                if stage < 1, let rb = revealBuffers(), rb.terrain.length >= minColorBytes, rb.fields.length >= minFieldBytes {
                    var r = SIMD4<Float>(Self.paper.r, Self.paper.g, Self.paper.b, stage)
                    encoder.setRenderPipelineState(revealPipeline)
                    encoder.setVertexBuffer(rb.terrain, offset: 0, index: 3)
                    encoder.setVertexBuffer(rb.fields, offset: 0, index: 4)
                    encoder.setFragmentBytes(&r, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                } else if fading, let previous = previousColors, previous.length >= minColorBytes {
                    var t = SIMD2<Float>(clock(frameTime), LandFade.duration)
                    encoder.setRenderPipelineState(fadePipeline)
                    encoder.setVertexBuffer(previous, offset: 0, index: 3)
                    prevColorBufferPool.recordRead(in: buffer)
                    encoder.setVertexBytes(&t, length: MemoryLayout<SIMD2<Float>>.stride, index: 4)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentBytes(&weatherUniforms, length: weatherUniforms.count * MemoryLayout<SIMD4<Float>>.stride, index: 3)
                } else {
                    if previousColors != nil { previousColors = nil }
                    encoder.setRenderPipelineState(cellPipeline)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentBytes(&weatherUniforms, length: weatherUniforms.count * MemoryLayout<SIMD4<Float>>.stride, index: 3)
                }
                encoder.setVertexBuffer(positions, offset: 0, index: 0)
                encoder.setVertexBuffer(colors, offset: 0, index: 1)
                colorBufferPool.recordRead(in: buffer)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
            }

            if stage >= 1 && canDrawLand, let landDepthState, let seaDepthState {
                encoder.setDepthStencilState(landDepthState)
                drawLandPass()
                encoder.setDepthStencilState(seaDepthState)
                quad(sea, seaPipeline, x: 0, y: 0, width: map.width, height: map.height)
                if let noDepthState { encoder.setDepthStencilState(noDepthState) }
            } else {
                quad(sea, seaPipeline, x: 0, y: 0, width: map.width, height: map.height)
                if stage < 0.2 {
                    var q = QuadUniforms(origin: SIMD2(0, 0), size: SIMD2(map.width, map.height))
                    var sheet = SIMD4<Float>(Self.paper.r, Self.paper.g, Self.paper.b, stage)
                    let deep = MapPalette.ocean(display.ocean).deep
                    var water = SIMD4<Float>(deep.r, deep.g, deep.b, 0), extent = SIMD4<Float>(map.width, map.height, 0, 0)
                    encoder.setRenderPipelineState(veilPipeline)
                    encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                    encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                    encoder.setFragmentBytes(&sheet, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    encoder.setFragmentBytes(&water, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                    encoder.setFragmentBytes(&extent, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                }
                drawLandPass()
            }

            // 2.5. 8K–16K 真实卫星地貌与海深 GPU 瓦片金字塔叠层（v11.0.0 管线与采样器提至循环外单次绑定，消除 16–36 次重复状态切换）
            if stage >= 0.95 && !activeHistoricalRegion.isEmpty && (display.mapDetail ?? true) {
                let tiles = MapTileStreamer.shared.visibleTiles(
                    region: activeHistoricalRegion,
                    device: device,
                    camera: camera,
                    viewport: size,
                    mapWidth: map.width,
                    mapHeight: map.height
                )
                if !tiles.isEmpty {
                    u.alpha = isTerrainMode ? 0.56 : (fills == nil ? 0.24 : 0.14)
                    encoder.setRenderPipelineState(reliefTilePipeline)
                    encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                    encoder.setFragmentSamplerState(sampler, index: 0)
                    for tile in tiles {
                        var q = QuadUniforms(origin: SIMD2(tile.x, tile.y), size: SIMD2(tile.w, tile.h))
                        encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                        encoder.setFragmentTexture(tile.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    }
                    u.alpha = 1
                }
            }

            // 3. 战争晕染与易主扫色（Claude 原版单 Pass 墨场）
            if stage >= 1 && (display.battleGround ?? true) && fills == nil {
                let t0 = CACurrentMediaTime()
                drawWashes(encoder, &u, command: buffer)
                probe?.wash.append((CACurrentMediaTime() - t0) * 1000)
            }

            // 4. 矢量图层（1 指令 colorFragment / flatFragment）
            if stage < 0.82 {
                if coastInk == nil { coastInk = self.buffer(MapLayers.coastInk(map).vertices, stride: 6) }
                colored(coastInk, alpha: ramp(0.1) * (1 - ramp(0.75)))
            } else if coastInk != nil { coastInk = nil }
            if display.provinceLines { colored(provinceLines, alpha: ramp(0.5)) }
            if let rivers, rivers.count > 0, stage > 0.42 {
                // v16.0.0 解析古舆图真水文着色器：随当前海面色调动态联动深心/浅岸水色 + 下凹暖褐河岸柔影 + fwidth 抗锯齿 + 活水微澜！
                struct RiverParams {
                    var deepColor: SIMD4<Float>
                    var shallowColor: SIMD4<Float>
                    var bankColor: SIMD4<Float>
                }
                let pal = MapPalette.ocean(display.ocean)
                // v17.2.0 四季水文微调：春汛清碧、夏盛深青、秋澄淡蓝、冬寒霜蓝（零片元开销，CPU 预算）
                let sw = u.seasonWeights
                let wWinter = sw.x, wSpring = sw.y, wAutumn = sw.w
                let sr: Float = 1.0 + wWinter * 0.14 - wSpring * 0.04 + wAutumn * 0.02
                let sg: Float = 1.0 + wWinter * 0.16 + wSpring * 0.06
                let sb: Float = 1.0 + wWinter * 0.18 + wSpring * 0.02 + wAutumn * 0.04
                let deep = SIMD4<Float>(
                    min(1, max(0, (pal.deep.r * 0.78 + MapLayers.river.r * 0.24) * sr)),
                    min(1, max(0, (pal.deep.g * 0.80 + MapLayers.river.g * 0.22) * sg)),
                    min(1, max(0, (pal.deep.b * 0.84 + MapLayers.river.b * 0.20) * sb)),
                    1
                )
                let shallow = SIMD4<Float>(
                    min(1, max(0, (pal.shallow.r * 0.56 + MapLayers.river.r * 0.44) * sr + wWinter * 0.06)),
                    min(1, max(0, (pal.shallow.g * 0.58 + MapLayers.river.g * 0.42) * sg + wWinter * 0.07)),
                    min(1, max(0, (pal.shallow.b * 0.60 + MapLayers.river.b * 0.40) * sb + wWinter * 0.08)),
                    1
                )
                let bank = SIMD4<Float>(0.34 + wWinter * 0.08, 0.27 + wWinter * 0.07, 0.19 + wWinter * 0.07, 1)
                var rp = RiverParams(deepColor: deep, shallowColor: shallow, bankColor: bank)
                u.alpha = ramp(0.42)
                encoder.setRenderPipelineState(riverPipeline)
                encoder.setVertexBuffer(rivers.buffer, offset: 0, index: 0)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&rp, length: MemoryLayout<RiverParams>.stride, index: 3)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: rivers.count)
                u.alpha = 1
            }
            if stage > 0.42 { colored(extraRivers, alpha: ramp(0.42)) }
            if display.seaRoutes { colored(seaLanes, alpha: ramp(0.7)) }
            if display.gridLines == true && stage >= 1 { colored(gridLines) }
            let chart = display.mapDetail ?? true
            if chart { colored(ornaments, alpha: ramp(0.44)) }
            let fineFade = Float(min(1, max(0, (camera.scale - 0.46) / 0.44)))
            if chart && fineFade > 0.01 { colored(fineDetail, alpha: ramp(0.44) * fineFade) }
            if display.vegetation { colored(relief, alpha: ramp(0.44) * 0.94) }
            if display.borders { colored(outlines, alpha: ramp(0.75)) }
            if display.cityIcons {
                // v19.0.0 统一由 MetalLabelRenderer 高倍缩放绘制精致圆形城标；要塞/港口同步收紧至战区近景（scale >= 2.10）方才渐现，远中景零遮挡
                if metalLabels == nil {
                    colored(icons, alpha: ramp(0.85))
                }
                let infraFade = Float(min(1.0, max(0.0, (camera.scale - 2.10) / 0.45)))
                if infraFade > 0.02 {
                    colored(forts, alpha: ramp(0.85) * infraFade)
                    colored(portIcons, alpha: ramp(0.85) * infraFade)
                }
            }

            // 5. 军队、舰队与行军线（v4.1 雕漆军牌 + 航向踏步倾身冲锋微韵，单 Pass 零重复阴影绘制）
            if stage >= 1 {
                colored(route)
                if showArmies && !units.isEmpty {
                    var clock = Float(frameTime.truncatingRemainder(dividingBy: 600))
                    encoder.setRenderPipelineState(spritePipeline)
                    encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                    encoder.setVertexBytes(&spriteProgress, length: MemoryLayout<Float>.stride, index: 4)
                    encoder.setVertexBytes(&clock, length: MemoryLayout<Float>.stride, index: 5)
                    encoder.setFragmentSamplerState(sampler, index: 0)
                    for unit in units where unit.count > 0 {
                        encoder.setVertexBuffer(unit.buffer, offset: 0, index: 0)
                        encoder.setFragmentTexture(unit.texture, index: 0)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: unit.count)
                        unit.pool.recordRead(in: buffer)
                    }
                }
            }

            // 5.2. v16.3.0 / v19.0.0 纯 Metal GPU Instanced 战火/围城/海港封锁/两栖登陆特效（精简地图动效默认关闭冗余脉冲，还舆图清雅高帧）
            if !(display.reducedMapFX ?? true), stage >= 0.96, let fxBuf = gpuFxBuffer, gpuFxCount > 0 {
                encoder.setRenderPipelineState(gpuFxPipeline)
                encoder.setVertexBuffer(fxBuf, offset: 0, index: 0)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: gpuFxCount)
                gpuFxPool.recordRead(in: buffer)
            }

            // 5.5. v15.0.0 HOI4/AoH3 纯 Metal 世界空间曲线国名（位于羊皮纸之前，随展卷渐隐绽放，0.00ms 滑屏 CPU！）
            if let ml = metalLabels {
                let lblRaw = Float(max(0, min(1, (Double(stage) - 0.72) / 0.26)))
                ml.revealAlpha = lblRaw * lblRaw * (3.0 - 2.0 * lblRaw)
                ml.drawNations(encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size, now: frameTime)
            }

            // 6. 原作羊皮纸正片叠底 + 高倍缩放双尺度无缝宣纸纤维（远景单采样、近景纤毫毕现无糊块）
            if display.parchment, let parchment {
                var q = QuadUniforms(origin: SIMD2(0, 0), size: SIMD2(map.width, map.height))
                encoder.setRenderPipelineState(multiplyPipeline)
                encoder.setVertexBytes(&u, length: uniformLength, index: 2)
                encoder.setVertexBytes(&q, length: MemoryLayout<QuadUniforms>.stride, index: 3)
                encoder.setFragmentBytes(&u, length: uniformLength, index: 2)
                encoder.setFragmentTexture(parchment, index: 0)
                encoder.setFragmentTexture(paperDetail ?? parchment, index: 1)
                encoder.setFragmentSamplerState(sampler, index: 0)
                encoder.setFragmentSamplerState(repeatSampler ?? sampler, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            // 6.5. v14.0.0/v18.0.0 纯 Metal 都城/城名 + 军队避让协同 + 120Hz 零延迟军牌兵力条
            if let ml = metalLabels {
                var armyObstacles = [MapLODLayout.ScreenRect]()
                if stage >= 0.99 && showArmies && !lastEvaluatedSprites.isEmpty {
                    let iconPx = Float(Self.iconPoints(camera.scale, iconScale: Double(iconScale)))
                    let halfS = max(10.0, iconPx * 0.52)
                    let badgeExtraH: Float = (showTroopBadges && iconPx >= 17.5) ? 14.0 : 4.0
                    let sc = Float(camera.scale)
                    let camX = Float(camera.centerX), camY = Float(camera.centerY)
                    let halfVpW = Float(size.width) * 0.5, halfVpH = Float(size.height) * 0.5
                    armyObstacles.reserveCapacity(min(lastEvaluatedSprites.count, 160))
                    for item in lastEvaluatedSprites where item.sprite.army > -100_000 && armyObstacles.count < 160 {
                        let sx = (item.pos.x - camX) * sc + halfVpW + item.spread.x * iconPx
                        let sy = (item.pos.y - camY) * sc + halfVpH + item.spread.y * iconPx
                        if sx < -40 || sx > Float(size.width) + 40 || sy < -40 || sy > Float(size.height) + 40 { continue }
                        armyObstacles.append(MapLODLayout.ScreenRect(
                            minX: sx - halfS,
                            maxX: sx + halfS,
                            minY: sy - halfS * 0.85,
                            maxY: sy + halfS + badgeExtraH
                        ))
                    }
                }
                ml.drawCities(encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size, armyObstacles: armyObstacles)
                if stage >= 0.99 && showArmies && showTroopBadges && !lastEvaluatedSprites.isEmpty {
                    let iconPx = Float(Self.iconPoints(camera.scale, iconScale: Double(iconScale)))
                    if iconPx >= 17.5 {
                        var badges: [MetalLabelRenderer.TroopBadgeInput] = []
                        badges.reserveCapacity(min(lastEvaluatedSprites.count, 160))
                        let badgeVis = currentVisibleWorldRect(paddingMultiplier: 1.12)
                        let bvMinX = Float(badgeVis.minX), bvMaxX = Float(badgeVis.maxX)
                        let bvMinY = Float(badgeVis.minY), bvMaxY = Float(badgeVis.maxY)
                        for item in lastEvaluatedSprites where item.sprite.army > -100_000 {
                            if !badgeVis.isNull && (item.pos.x < bvMinX || item.pos.x > bvMaxX || item.pos.y < bvMinY || item.pos.y > bvMaxY) {
                                continue
                            }
                            let k = item.sprite.key
                            guard let ratio = troopBadgeRatios[k], ratio.isFinite, ratio > 0 else { continue }
                            let txt = troopBadgeTexts[k] ?? ""
                            let barC: RGB
                            if ratio < 0.25 { barC = RGB(0.84, 0.24, 0.18) }
                            else if ratio < 0.48 { barC = RGB(0.88, 0.68, 0.22) }
                            else if let cc = troopBadgeColors[k] { barC = cc }
                            else { barC = RGB(0.32, 0.66, 0.36) }
                            let isFl = item.sprite.unit == "Fleet" || item.sprite.embarked
                            badges.append(MetalLabelRenderer.TroopBadgeInput(
                                worldX: item.pos.x,
                                worldY: item.pos.y,
                                spreadPxX: item.spread.x * iconPx,
                                spreadPxY: item.spread.y * iconPx,
                                text: txt,
                                ratio: ratio,
                                barR: barC.r,
                                barG: barC.g,
                                barB: barC.b,
                                isFleet: isFl
                            ))
                        }
                        if !badges.isEmpty {
                            ml.drawTroopBadges(badges, encoder: encoder, commandBuffer: buffer, uniforms: &u, camera: camera, viewport: size, iconPixels: iconPx)
                        }
                    }
                }
            }
            // 6.8. v16.3.0 / v19.0.0 全屏程序化四季大气与天象渲染（精简地图动效默认关闭，可在设置开启）
            if !(display.reducedMapFX ?? true), stage >= 0.98 && gpuWeatherActive && gpuWeatherMode > 0.5 && gpuWeatherIntensity > 0.01 {
                var wu = GPUWeatherUniforms(
                    mode: gpuWeatherMode,
                    intensity: gpuWeatherIntensity,
                    time: Float(frameTime.truncatingRemainder(dividingBy: 3600)),
                    scale: Float(camera.scale),
                    viewport: SIMD2(Float(size.width), Float(size.height)),
                    wind: SIMD2(gpuWeatherMode == 7 ? -0.32 : (gpuWeatherMode == 6 ? -0.45 : -0.18), 1.0)
                )
                encoder.setRenderPipelineState(gpuWeatherPipeline)
                encoder.setFragmentBytes(&wu, length: MemoryLayout<GPUWeatherUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }

        // 7. 博物馆级「御览万里手卷」矢量装裱画框（24 段 Phong 紫檀滚轴、碧玉葫芦轴头、鎏金云锦绫边、回纹包角与 45° 斜接落影，全分辨率零拉伸失真）
        encoder.setScissorRect(fullScissor)
        if display.scrollMount ?? display.darkEdges {
            colored(scrollFrameMesh, alpha: 1)
        }

        encoder.endEncoding()
        if let probe {
            let encodeMs = (CACurrentMediaTime() - frameTime) * 1000
            if encodeMs.isFinite && encodeMs >= 0 { probe.encode.append(encodeMs) }
            buffer.addCompletedHandler { [weak probe] b in
                let g = (b.gpuEndTime - b.gpuStartTime) * 1000
                guard g.isFinite && g >= 0 else { return }
                DispatchQueue.main.async { [weak probe] in
                    probe?.gpu.append(g)
                }
            }
            #if !targetEnvironment(simulator)
            drawable.addPresentedHandler { [weak probe] d in
                let t = d.presentedTime
                guard t.isFinite && t > 0 else { return }
                DispatchQueue.main.async { [weak probe] in
                    guard let probe else { return }
                    if probe.lastPresent > 0 {
                        let gap = (t - probe.lastPresent) * 1000
                        if gap.isFinite && gap >= 0 { probe.presented.append(gap) }
                    }
                    probe.lastPresent = t
                }
            }
            #endif
        }
        if view.presentsWithTransaction {
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        } else {
            buffer.present(drawable)
            buffer.commit()
        }
        // v16.1.0：按合并节拍安排单次闲时 Mipmap 补帧（绝不忙等 120Hz 空转，也不连续帧触发 16MB GPU Blit）
        if let ml = metalLabels, ml.hasDirtyMipmaps && !ml.isInteracting && !mipmapFollowUpScheduled {
            mipmapFollowUpScheduled = true
            let delay = ml.mipmapFlushDelay(now: frameTime)
            if delay <= 0.005 {
                DispatchQueue.main.async { [weak self, weak view] in
                    self?.mipmapFollowUpScheduled = false
                    view?.setNeedsDisplay()
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.01) { [weak self, weak view] in
                    self?.mipmapFollowUpScheduled = false
                    view?.setNeedsDisplay()
                }
            }
        }
        onDraw?(CACurrentMediaTime())
    }

    static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms {
        float2 viewport;
        float2 center;
        float scale;
        float halfWidth;
        float alpha;
        float time;
        float lighting;
        float mapWidth;
        float mapHeight;
        float pad;
        float iconZoom;
        float pad2;
        float pad3;
        float pad4;
        float4 landTint;
        float4 seaTint;
        float4 seasonWeights;
    };
    struct QuadUniforms { float2 origin; float2 size; };
    struct ColorOut { float4 position [[position]]; float4 color; };
    struct LandOut { float4 position [[position]]; float4 color; float2 world; float scale; };
    struct FlatOut { float4 position [[position]]; };
    struct QuadOut { float4 position [[position]]; float2 uv; };
    struct SeaOut { float4 position [[position]]; float2 uv; float2 world; float scale; };
    struct DeskOut { float4 position [[position]]; float2 uv; float2 screenPx; };
    struct ScrollRingOut { float4 position [[position]]; float2 world; };

    static float4 clip(float2 world, constant Uniforms& u, float2 offset) {
        float2 s = (world - u.center) * u.scale + u.viewport * 0.5 + offset;
        return float4(s.x / u.viewport.x * 2.0 - 1.0, 1.0 - s.y / u.viewport.y * 2.0, 0.0, 1.0);
    }
    static float hash21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float vnoise(float2 p) {
        float2 i = floor(p), f = fract(p), w = f * f * (3.0 - 2.0 * f);
        float a = hash21(i), b = hash21(i + float2(1.0, 0.0)), c = hash21(i + float2(0.0, 1.0)), d = hash21(i + float2(1.0, 1.0));
        return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
    }
    static float fbm2(float2 p) {
        return vnoise(p) * 0.65 + vnoise(p * 2.04 + float2(17.1, 9.2)) * 0.35;
    }
    static float fbm(float2 p) {
        float v = 0.0, a = 0.54;
        for (int k = 0; k < 3; k++) { v += a * vnoise(p); p = p * 2.03 + float2(17.1, 9.2); a *= 0.48; }
        return v;
    }
    // 统一西北御案主光（纯解析零噪声：西北角温润暖阳，东南角柔和古意）
    static float3 studioLight(float2 uv, float strength) {
        float diag = clamp(1.0 - (uv.x * 0.55 + uv.y * 0.45), 0.0, 1.0);
        float3 nwSun = float3(1.032, 1.018, 0.988);
        float3 seDepth = float3(0.946, 0.942, 0.954);
        return mix(float3(1.0), mix(seDepth, nwSun, diag), strength);
    }

    vertex LandOut cellVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]],
                              const device float4* colors [[buffer(1)]], constant Uniforms& u [[buffer(2)]]) {
        LandOut o; float2 w = positions[id];
        o.position = clip(w, u, float2(0.0)); o.color = colors[id]; o.world = w; o.scale = u.scale; return o;
    }
    struct ColoredVertex { packed_float2 position; packed_float4 color; };
    vertex ColorOut coloredVertex(uint id [[vertex_id]], const device ColoredVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        ColorOut o; o.position = clip(float2(v[id].position), u, float2(0.0)); o.color = float4(v[id].color); o.color.a *= u.alpha; return o;
    }
    fragment float4 colorFragment(ColorOut in [[stage_in]]) { return in.color; }

    // v16.0.0 博物馆级解析水文河流着色器：下凹暖褐河岸柔影 + fwidth 丝滑抗锯齿 + 随海面色板联动的深心浅岸渐变 + 顺流微光波纹
    struct RiverVertex { packed_float2 position; packed_float2 uv; };
    struct RiverParams { float4 deepColor; float4 shallowColor; float4 bankColor; };
    struct RiverOut { float4 position [[position]]; float2 uv; float scale; float alpha; };
    vertex RiverOut riverVertex(uint id [[vertex_id]], const device RiverVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        RiverVertex rv = v[id];
        RiverOut o;
        o.position = clip(float2(rv.position), u, float2(0.0));
        o.uv = float2(rv.uv);
        o.scale = u.scale;
        o.alpha = u.alpha;
        return o;
    }
    fragment float4 riverFragment(RiverOut in [[stage_in]], constant Uniforms& u [[buffer(2)]], constant RiverParams& rp [[buffer(3)]]) {
        float a = abs(in.uv.x);
        float fw = max(0.032, fwidth(a) * 1.15);
        float outerEdge = 1.0 - smoothstep(0.95 - fw, 0.96 + fw, a);
        if (outerEdge <= 0.004) discard_fragment();
        float waterMask = 1.0 - smoothstep(0.68 - fw, 0.72 + fw, a);
        float centerDepth = 1.0 - smoothstep(0.04, 0.68, a);
        float3 waterRGB = mix(rp.shallowColor.rgb, rp.deepColor.rgb, centerDepth * 0.86);
        float detail = clamp((in.scale - 0.52) / 1.80, 0.0, 1.0);
        float flow1 = sin(in.uv.y * 0.42 - u.time * 1.35 + sin(in.uv.x * 3.1) * 0.55);
        float flow2 = sin(in.uv.y * 0.86 - u.time * 2.05 + in.uv.x * 2.1);
        float shimmer = (flow1 * 0.5 + flow2 * 0.5) * 0.052 * centerDepth * (0.30 + 0.70 * detail) * u.lighting;
        waterRGB = clamp(waterRGB + float3(0.76, 0.92, 0.98) * shimmer, 0.0, 1.0);
        float bankRing = clamp(outerEdge - waterMask, 0.0, 1.0);
        float3 finalRGB = mix(rp.bankColor.rgb, waterRGB, clamp(waterMask / max(0.001, outerEdge), 0.0, 1.0));
        float finalAlpha = (waterMask * 0.94 + bankRing * 0.44) * in.alpha;
        return float4(finalRGB, finalAlpha);
    }
    // 陆地浮雕光影、过饱和暖纸柔化、高倍经纬细线、鲜明四季地域风貌与局部天时着染（v17.7.0 #178 / #179 / #182）
    fragment float4 landFragment(LandOut in [[stage_in]], constant Uniforms& u [[buffer(2)]], constant float4* weather [[buffer(3)]]) {
        float3 rgb = in.color.rgb * u.landTint.rgb;
        float lum = dot(rgb, float3(0.299, 0.587, 0.114));
        // v17.7.0 政区色暖宣纸柔化钳位：防止高饱和霓虹色割裂古舆图审美，地形图保持原貌（#178）
        if (u.pad2 < 0.5) {
            float sat = max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
            float soften = smoothstep(0.42, 0.85, sat) * 0.18;
            float3 warmGray = float3(lum * 1.02, lum * 0.99, lum * 0.92);
            rgb = mix(rgb, warmGray, soften);
        }
        if (u.lighting > 0.01) {
            float k = u.lighting;
            float reliefMask = smoothstep(0.20, 0.80, lum);
            // 强化西北斜照山川立体浮雕（政区图温润浮雕 + 地形图 100% 立体，#179）
            float3 warmSun = float3(1.078, 1.042, 0.972);
            float3 coolValley = float3(0.905, 0.938, 1.018);
            rgb *= mix(float3(1.0), mix(coolValley, warmSun, reliefMask), k);
            float2 mapUV = clamp(in.world / float2(max(1.0, u.mapWidth), max(1.0, u.mapHeight)), 0.0, 1.0);
            rgb *= studioLight(mapUV, k * 0.94);

            // v18.0.0 钢铁雄心级单 Pass 零卡顿高倍战术地形重构（L3/L4/L5 放大越近越精细，零额外 Draw Call！）：
            // 1) fwidth 抗锯齿等高线微浮雕；2) 多尺度微地貌肌理；3) 双尺度战术经纬格网
            float tactZoom = smoothstep(1.35, 3.20, in.scale);
            if (tactZoom > 0.01) {
                // a) 抗锯齿地形等高线（仅由像素微分推导，高倍缩放时清晰勾勒山脊河谷层次）
                float contourCoord = lum * 15.0;
                float contourDist = abs(fract(contourCoord - 0.5) - 0.5);
                float contourFW = max(0.004, fwidth(contourCoord));
                float contourLine = 1.0 - smoothstep(0.0, contourFW * 1.45, contourDist);
                float contourAlpha = mix(0.055, 0.145, u.pad2) * tactZoom * smoothstep(0.18, 0.72, lum);
                rgb = mix(rgb, rgb * 0.74, contourLine * contourAlpha);

                // b) 精细微地貌肌理与坡向光影（彻底告别高倍放大后的平涂模糊感）
                float micro1 = sin(in.world.x * 0.31 + cos(in.world.y * 0.27) * 1.6) * cos(in.world.y * 0.29 - sin(in.world.x * 0.23) * 1.4);
                float micro2 = sin(in.world.x * 0.87 - in.world.y * 0.79) * 0.5;
                float grain = (micro1 * 0.65 + micro2 * 0.35);
                rgb *= 1.0 + grain * mix(0.022, 0.048, u.pad2) * tactZoom;

                // c) 主经纬格（64u）+ 极近战术细分格（16u）
                float stepW = 64.0;
                float gx = abs(fract(in.world.x / stepW + 0.5) - 0.5) * stepW;
                float gy = abs(fract(in.world.y / stepW + 0.5) - 0.5) * stepW;
                float pxW = max(0.18, 0.70 / max(0.5, in.scale));
                float ret = max(1.0 - smoothstep(0.0, pxW, gx), 1.0 - smoothstep(0.0, pxW, gy));
                rgb = mix(rgb, float3(0.141, 0.114, 0.090), ret * 0.065 * tactZoom);

                float deepZoom = smoothstep(3.40, 6.20, in.scale);
                if (deepZoom > 0.01) {
                    float subW = 16.0;
                    float sgx = abs(fract(in.world.x / subW + 0.5) - 0.5) * subW;
                    float sgy = abs(fract(in.world.y / subW + 0.5) - 0.5) * subW;
                    float spxW = max(0.09, 0.45 / max(1.0, in.scale));
                    float sret = max(1.0 - smoothstep(0.0, spxW, sgx), 1.0 - smoothstep(0.0, spxW, sgy));
                    rgb = mix(rgb, float3(0.141, 0.114, 0.090), sret * 0.032 * deepZoom);
                }
            }

            // 解析四季地域风貌（u.pad2 == 1 为地形图全强度，政区图采用克制清透微韵，确保四季轮转绝不遮盖或浑浊列国国色）
            float isTerrain = u.pad2;
            float sScale = mix(0.24, 1.0, isTerrain);
            float wWinter = u.seasonWeights.x;
            float wSpring = u.seasonWeights.y;
            float wSummer = u.seasonWeights.z;
            float wAutumn = u.seasonWeights.w;
            if (wSpring > 0.02) {
                float valleyMist = smoothstep(0.65, 0.25, lum) * smoothstep(0.08, 0.45, mapUV.y);
                rgb = mix(rgb, rgb * float3(0.96, 1.07, 0.98) + float3(0.010, 0.020, 0.010), wSpring * valleyMist * 0.26 * sScale * k);
            }
            if (wSummer > 0.02) {
                float sunBelt = smoothstep(0.15, 0.72, mapUV.y);
                rgb = mix(rgb, rgb * float3(1.06, 1.03, 0.92) + float3(0.016, 0.012, -0.006), wSummer * sunBelt * 0.22 * sScale * k);
            }
            if (wAutumn > 0.02) {
                float midLat = smoothstep(0.04, 0.34, mapUV.y) * smoothstep(0.96, 0.54, mapUV.y);
                float foliage = (sin(in.world.x * 0.022 + cos(in.world.y * 0.019) * 1.3) * 0.5 + 0.5) * 0.20 + 0.80;
                rgb = mix(rgb, rgb * float3(1.13, 0.94, 0.76) + float3(0.032, 0.012, -0.012), wAutumn * midLat * foliage * 0.36 * sScale * k);
            }
            if (wWinter > 0.02) {
                float northBelt = smoothstep(mix(0.56, 0.76, isTerrain), 0.05, mapUV.y);
                float highlandBelt = smoothstep(mix(0.56, 0.46, isTerrain), 0.82, lum);
                float organic = (sin(in.world.x * 0.024 + sin(in.world.y * 0.019) * 1.4) * 0.5 + 0.5) * 0.14;
                float winterCap = mix(0.17, 0.62, isTerrain);
                float snowCover = wWinter * smoothstep(mix(0.32, 0.18, isTerrain), 0.84, northBelt * 0.64 + highlandBelt * 0.42 + organic) * winterCap * k;
                rgb = mix(rgb, float3(0.955, 0.976, 1.0), snowCover);
            }

            // 极轻量解析流云投影（仅 2 次正弦，零噪声，为大陆赋予呼吸流动感）
            float c1 = sin(in.world.x * 0.0085 + in.world.y * 0.0045 - u.time * 0.14);
            float c2 = sin(in.world.x * 0.0052 - in.world.y * 0.0092 - u.time * 0.09);
            float cloudShadow = smoothstep(0.32, 0.94, (c1 + c2) * 0.5);
            rgb *= 1.0 - cloudShadow * mix(0.045, 0.072, isTerrain) * k;
        }

        // 局部天时灾异与丰年地貌实景着染（政区模式下保持半透清雅，既见天象又不淹没国家色块）
        int wCount = int(weather[0].x + 0.5);
        if (wCount > 0) {
            float wzScale = mix(0.42, 1.0, u.pad2);
            float org = sin(in.world.x * 0.045 + cos(in.world.y * 0.038) * 1.5) * 0.14;
            for (int i = 1; i <= wCount && i <= 12; i++) {
                float4 wz = weather[i];
                float d = length(in.world - wz.xy) / max(1.0, wz.z);
                if (d >= 1.18) continue;
                float edge = 1.0 - smoothstep(0.28, 1.12, d + org);
                if (edge <= 0.005) continue;
                int kind = int(wz.w + 0.5);
                if (kind == 1) {
                    rgb = mix(rgb, float3(0.955, 0.978, 1.0), edge * 0.72 * wzScale);
                } else if (kind == 2) {
                    rgb = mix(rgb, rgb * float3(1.14, 0.90, 0.64) + float3(0.065, 0.024, -0.018), edge * 0.60 * wzScale);
                } else if (kind == 3) {
                    rgb = mix(rgb, rgb * float3(0.70, 0.80, 0.92) + float3(-0.015, 0.008, 0.032), edge * 0.52 * wzScale);
                } else if (kind == 4) {
                    rgb = mix(rgb, float3(lum * 0.84, lum * 0.90, lum * 0.74), edge * 0.54 * wzScale);
                } else {
                    rgb = mix(rgb, rgb * float3(1.09, 1.04, 0.84) + float3(0.042, 0.032, -0.008), edge * 0.45 * wzScale);
                }
            }
        }
        return float4(clamp(rgb, 0.0, 1.0), in.color.a);
    }

    vertex LandOut fadeVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]], const device float4* colors [[buffer(1)]],
                              constant Uniforms& u [[buffer(2)]], const device float4* previous [[buffer(3)]], constant float2& clock [[buffer(4)]]) {
        float4 p = previous[id];
        float x = clamp((clock.x - p.a) / clock.y, 0.0, 1.0);
        x = x * x * (3.0 - 2.0 * x);
        float2 w = positions[id];
        LandOut o; o.position = clip(w, u, float2(0.0)); o.color = float4(mix(p.rgb, colors[id].rgb, x), colors[id].a); o.world = w; o.scale = u.scale; return o;
    }

    struct RevealOut { float4 position [[position]]; float4 color; float4 terrain; float2 world; float2 field; };
    vertex RevealOut revealVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]], const device float4* colors [[buffer(1)]],
                                  constant Uniforms& u [[buffer(2)]], const device float4* terrain [[buffer(3)]], const device float2* fields [[buffer(4)]]) {
        RevealOut o; o.position = clip(positions[id], u, float2(0.0));
        o.color = colors[id]; o.terrain = terrain[id]; o.world = positions[id]; o.field = fields[id];
        return o;
    }
    fragment float4 revealFragment(RevealOut in [[stage_in]], constant float4& r [[buffer(0)]]) {
        float2 q = in.world;
        float rise = clamp((r.w - 0.12) / 0.30, 0.0, 1.0);
        float e = rise * 1.28 - 0.08 - (in.field.x * 0.8 + fbm2(q * 0.02) * 0.25);
        float shown = smoothstep(-0.03, 0.05, e);
        float spread = clamp((r.w - 0.44) / 0.28, 0.0, 1.0);
        float ew = spread * 1.32 - 0.08 - (clamp(in.field.y, 0.0, 1.0) * 0.85 + fbm2(q * 0.015 + float2(31.7, 11.3)) * 0.28);
        float washed = smoothstep(-0.02, 0.07, ew);
        float light = dot(in.terrain.rgb, float3(0.3, 0.59, 0.11));
        float3 sepia = mix(float3(0.45, 0.36, 0.24), r.rgb, smoothstep(0.15, 0.85, light) * 0.82);
        float3 ground = mix(mix(sepia, in.terrain.rgb, 0.38), in.color.rgb, washed);
        ground *= 1.0 - 0.10 * clamp(1.0 - e * 4.0, 0.0, 1.0) * shown;
        float3 c = mix(r.rgb, ground, shown);
        float rim = shown * (1.0 - shown) * 4.0, front = washed * (1.0 - washed) * 4.0;
        // v15.0.0：鎏金水墨展卷锋线——陆域初现勾描古墨金边，政区晕染铺开时闪现温润金箔锋芒！
        float3 inkRim = float3(0.24, 0.18, 0.11);
        float3 goldShimmer = float3(0.88, 0.74, 0.42);
        c = mix(c, inkRim, rim * 0.42);
        c = mix(c, goldShimmer, front * 0.34);
        return float4(c, 1.0);
    }
    fragment float4 veilFragment(QuadOut in [[stage_in]], constant float4& r [[buffer(0)]], constant float4& water [[buffer(1)]], constant float4& extent [[buffer(2)]]) {
        float2 q = in.uv * extent.xy;
        float2 p1 = extent.xy * float2(0.32, 0.44);
        float2 p2 = extent.xy * float2(0.68, 0.38);
        float2 p3 = extent.xy * float2(0.50, 0.68);
        float norm = max(1.0, length(extent.xy) * 0.42);
        float d = min(distance(q, p1), min(distance(q, p2), distance(q, p3))) / norm;
        float flood = fbm2(q * 0.0075) * 0.48 + 0.52 * clamp(d, 0.0, 1.2);
        float prog = clamp(r.w / 0.18, 0.0, 1.0);
        float wet = smoothstep(-0.06, 0.08, prog * 1.32 - 0.08 - flood);
        float rim = wet * (1.0 - wet) * 4.0;
        float3 col = mix(r.rgb, water.rgb * 0.72, wet);
        col = mix(col, float3(0.76, 0.65, 0.42), rim * 0.28);
        return float4(col, 1.0 - wet);
    }

    vertex FlatOut flatVertex(uint id [[vertex_id]], const device float2* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        FlatOut o; o.position = clip(v[id], u, float2(0.0)); return o;
    }
    fragment float4 flatFragment(FlatOut in [[stage_in]], constant float4& color [[buffer(0)]]) { return color; }

    vertex QuadOut quadVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]], constant QuadUniforms& q [[buffer(3)]]) {
        const float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1) };
        QuadOut o; float2 c = corners[id]; o.position = clip(q.origin + c * q.size, u, float2(0.0)); o.uv = c; return o;
    }

    // 御案织锦书案背景（纯解析零噪声，仅在缩远露出卷轴外书案时渲染）：西北柔光聚光 + 经纬云锦暗纹
    vertex DeskOut deskVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]]) {
        const float2 ndc[6] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(-1, 1), float2(1, -1), float2(1, 1) };
        float2 p = ndc[id];
        DeskOut o;
        o.position = float4(p, 0.0, 1.0);
        o.uv = p * 0.5 + 0.5;
        o.screenPx = o.uv * u.viewport;
        return o;
    }
    fragment float4 deskFragment(DeskOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float2 p = in.screenPx;
        float warp = sin(p.x * 1.55) * 0.5 + 0.5;
        float weft = sin(p.y * 1.55) * 0.5 + 0.5;
        float weave = (warp * 0.5 + weft * 0.5 - 0.5) * 0.014;
        float2 dCell = fract(p / 36.0) - 0.5;
        float diamond = abs(dCell.x) + abs(dCell.y);
        float outerLatt = smoothstep(0.45, 0.49, diamond) * (1.0 - smoothstep(0.49, 0.53, diamond));
        float innerMed = smoothstep(0.20, 0.23, diamond) * (1.0 - smoothstep(0.23, 0.26, diamond));
        float damask = outerLatt * 0.020 + innerMed * 0.013;
        float2 lightCenter = float2(0.44, 0.56);
        float2 c = (in.uv - lightCenter) * float2(1.36, 1.30);
        float r2 = clamp(dot(c, c), 0.0, 1.35);
        float3 centerTone = float3(0.896, 0.854, 0.774);
        float3 outerTone = float3(0.736, 0.672, 0.566);
        float3 rgb = mix(centerTone, outerTone, smoothstep(0.06, 1.05, r2));
        rgb = clamp(rgb + weave + damask, 0.0, 1.0);
        return float4(rgb, 1.0);
    }

    // 宋画青绿海图着色器（纯解析零噪声）：青碧浅海大陆架 + 双波法线日照波光 + 铜版细浪刻纹 + 近岸微沫 + 冬日北洋寒冰
    vertex SeaOut seaVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]], constant QuadUniforms& q [[buffer(3)]]) {
        const float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1) };
        float2 c = corners[id];
        float2 w = q.origin + c * q.size;
        SeaOut o;
        o.position = clip(w, u, float2(0.0));
        o.uv = c;
        o.world = w;
        o.scale = u.scale;
        return o;
    }
    fragment float4 seaFragment(SeaOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]]) {
        float3 base = t.sample(s, in.uv).rgb;
        float detail = clamp((in.scale - 0.28) / 1.10, 0.0, 1.0);
        float closeZoom = clamp((in.scale - 0.85) / 1.85, 0.0, 1.0);
        float2 w = in.world;
        float tm = u.time;
        float lum = dot(base, float3(0.299, 0.587, 0.114));
        float shallowMask = smoothstep(0.40, 0.78, lum);

        // 澄澈古海图层次：深海沉蔚靛青 ↔ 浅海陆棚青碧通透，消除低分辨率底图发灰发糊感
        float3 shallowTint = float3(0.91, 1.085, 1.072);
        float3 deepTint = float3(0.84, 0.925, 1.042);
        float3 rgb = base * mix(deepTint, shallowTint, shallowMask);
        rgb += float3(0.015, 0.048, 0.042) * shallowMask;

        // 缩放无关高清解析 5 道宋画「海图等深水线」+ 浅水玉带（v17.7.0 #181）
        float fw = max(0.012, fwidth(shallowMask) * 1.45);
        float iso1 = 1.0 - smoothstep(0.0, fw * 1.20, abs(shallowMask - 0.84));
        float iso2 = 1.0 - smoothstep(0.0, fw * 1.30, abs(shallowMask - 0.66));
        float iso3 = 1.0 - smoothstep(0.0, fw * 1.38, abs(shallowMask - 0.48));
        float iso4 = 1.0 - smoothstep(0.0, fw * 1.46, abs(shallowMask - 0.30));
        float iso5 = 1.0 - smoothstep(0.0, fw * 1.54, abs(shallowMask - 0.14));
        float isoLine = iso1 * 0.38 + iso2 * 0.30 + iso3 * 0.22 + iso4 * 0.15 + iso5 * 0.10;
        float jadeBelt = smoothstep(0.76, 0.94, shallowMask) * 0.12;
        rgb = mix(rgb, float3(0.84, 0.93, 0.91), jadeBelt);
        rgb = mix(rgb, float3(0.86, 0.94, 0.94), clamp(isoLine * (0.56 + 0.44 * detail), 0.0, 0.50));

        // 宋画古海图双频铜版细浪刻纹（纯解析零噪声：中近景呈现清锐鱼鳞细浪与日光波光，绝不发糊）
        float p1 = w.x * 0.20 + w.y * 0.62 - tm * 0.62;
        float p2 = w.x * 0.34 - w.y * 0.48 + tm * 0.44;
        float waveSlopeX = cos(p1) * 0.20 + cos(p2) * 0.24;
        float waveSlopeY = cos(p1) * 0.62 - cos(p2) * 0.32;
        float3 waveN = normalize(float3(-waveSlopeX * 0.36, -waveSlopeY * 0.36, 1.0));
        float3 halfVec = normalize(float3(-0.34, -0.30, 0.89));
        float spec = pow(max(0.0, dot(waveN, halfVec)), 16.0);
        float glint = spec * (0.068 + 0.095 * detail) * u.lighting;

        float scallop = sin(w.y * 0.86 + sin(w.x * 0.16 + tm * 0.20) * 1.35);
        float crestEnv = smoothstep(0.15, 0.92, sin(w.x * 0.065 + w.y * 0.042) * sin(w.x * 0.048 - w.y * 0.078) * 0.5 + 0.5);
        float fineRipple = sin(w.y * 2.15 + sin(w.x * 0.42 - tm * 0.35) * 1.1) * closeZoom;
        float engraving = scallop * (0.016 + 0.022 * detail) * (0.45 + 0.55 * crestEnv) + fineRipple * 0.016;
        float surfPulse = (sin(w.x * 0.12 + w.y * 0.14 - tm * 1.10) * 0.5 + 0.5) * shallowMask * 0.042 * u.lighting;
        rgb += engraving + surfPulse;
        rgb += float3(1.0, 0.96, 0.86) * glint;

        // 远洋极细古航海经纬刻度暗纹（纯解析 1px 铜版细线，赋予大片海域博物馆海图质感）
        float gridStep = 112.0;
        float gx = abs(fract(w.x / gridStep + 0.5) - 0.5) * gridStep;
        float gy = abs(fract(w.y / gridStep + 0.5) - 0.5) * gridStep;
        float pxW = max(0.35, 1.05 / max(0.25, in.scale));
        float gLine = max(1.0 - smoothstep(0.0, pxW, gx), 1.0 - smoothstep(0.0, pxW, gy));
        float openOcean = 1.0 - shallowMask * 0.72;
        rgb = mix(rgb, rgb * 0.84 + float3(0.02, 0.03, 0.04), gLine * openOcean * (0.14 + 0.10 * detail));

        if (u.lighting > 0.01) {
            float k = u.lighting;
            rgb *= studioLight(in.uv, k * 0.96);
            rgb *= u.seaTint.rgb;
            float wWinter = u.seasonWeights.x;
            if (wWinter > 0.02) {
                float northSea = smoothstep(0.54, 0.04, in.uv.y);
                float iceRim = wWinter * northSea * (0.22 + 0.24 * shallowMask) * k;
                rgb = mix(rgb, float3(0.86, 0.93, 0.99), iceRim);
            }
            float sc1 = sin(w.x * 0.0085 + w.y * 0.0045 - tm * 0.14);
            float sc2 = sin(w.x * 0.0052 - w.y * 0.0092 - tm * 0.09);
            rgb *= 1.0 - smoothstep(0.32, 0.94, (sc1 + sc2) * 0.5) * 0.055 * k;
        }
        return float4(clamp(rgb, 0.0, 1.0), 1.0);
    }

    // 8K–16K 真实地球卫星地貌与水深瓦片叠层着色器（HotPack v6 ReliefTiles/*.lgtr 流式采样，零全量显存占用）
    fragment float4 reliefTileFragment(SeaOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]]) {
        float3 rgb = t.sample(s, in.uv).rgb;
        if (u.lighting > 0.01) {
            float2 mapUV = clamp(in.world / float2(max(1.0, u.mapWidth), max(1.0, u.mapHeight)), 0.0, 1.0);
            rgb *= studioLight(mapUV, u.lighting * 0.52);
        }
        return float4(clamp(rgb, 0.0, 1.0), clamp(u.alpha, 0.0, 1.0));
    }

    // 高倍缩放无缝古宣纸肌理正片叠底：远景单纹理保留古卷明暗，近景渐进混入双尺度无缝宣纸纤维（零糊块、零色偏）
    fragment float4 parchmentFragment(SeaOut in [[stage_in]],
                                      texture2d<float> macroTex [[texture(0)]],
                                      texture2d<float> detailTex [[texture(1)]],
                                      sampler clampS [[sampler(0)]],
                                      sampler repS [[sampler(1)]]) {
        float3 macro = macroTex.sample(clampS, in.uv).rgb;
        float zoom = smoothstep(0.72, 2.55, in.scale);
        if (zoom > 0.005) {
            float3 d1 = detailTex.sample(repS, in.world / 168.0).rgb;
            float3 d2 = detailTex.sample(repS, in.world / 52.0 + float2(0.37, 0.61)).rgb;
            float f1 = dot(d1, float3(0.299, 0.587, 0.114)) - 0.885;
            float f2 = dot(d2, float3(0.299, 0.587, 0.114)) - 0.885;
            float fiberDelta = (f1 * 0.62 + f2 * 0.38) * 0.80 * zoom;
            float3 cleanMacro = mix(macro, mix(macro, float3(0.955, 0.936, 0.896), 0.42), zoom);
            macro = clamp(cleanMacro + fiberDelta, 0.0, 1.0);
        }
        return float4(macro, 1.0);
    }

    // 中空四边带卷轴内外投影着色器（极轻量：仅绘书案定向柔影 + 画心四边内阴影与细墨金口，本体交由真实生图贴图 `scrollArtFragment` 呈献）
    static float sdBox2D(float2 p, float2 b) {
        float2 q = abs(p) - b;
        return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0);
    }
    vertex ScrollRingOut scrollRingVertex(uint id [[vertex_id]], const device float2* pos [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        ScrollRingOut o;
        float2 w = pos[id];
        o.world = w;
        o.position = clip(w, u, float2(0.0));
        return o;
    }
    fragment float4 scrollShadowFragment(ScrollRingOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float W = max(1.0, u.mapWidth);
        float H = max(1.0, u.mapHeight);
        float unit = min(W, H);
        float2 p = in.world;
        float aa = max(length(float2(dfdx(p.x), dfdy(p.y))) * 0.72, 0.25);

        float matH = unit * 0.056;
        float sideTotal = unit * 0.082;
        float innerW = unit * 0.024;

        float dInL = p.x;
        float dInR = W - p.x;
        float dInT = p.y;
        float dInB = H - p.y;
        float dIn = min(min(dInL, dInR), min(dInT, dInB));

        // 1. 画心四边柔和双阶内阴影 + 紧贴画心的极细墨金口线
        if (dIn >= -aa && dIn < innerW) {
            float dPos = max(0.0, dIn);
            float wTL = max(exp(-max(0.0, dInT) / (unit * 0.015)), exp(-max(0.0, dInL) / (unit * 0.015)));
            float dirWeight = mix(0.80, 1.18, clamp(wTL, 0.0, 1.0));
            float tightShadow = exp(-dPos / (unit * 0.0038)) * 0.30 * dirWeight;
            float softShadow  = exp(-dPos / (unit * 0.0135)) * 0.13 * dirWeight;
            float insideMask = smoothstep(-aa, aa, dIn);
            float innerAlpha = clamp(tightShadow + softShadow, 0.0, 0.44) * insideMask;
            float3 innerRgb = mix(float3(0.16, 0.115, 0.075), float3(0.36, 0.27, 0.17), clamp(dPos / innerW, 0.0, 1.0));
            float hairW = max(aa * 0.9, unit * 0.0009);
            float hair = (1.0 - smoothstep(hairW * 0.4, hairW * 1.4, abs(dPos - hairW * 0.5))) * insideMask;
            if (hair > 0.01) {
                innerRgb = mix(innerRgb, float3(0.20, 0.15, 0.10), hair * 0.72);
                innerAlpha = max(innerAlpha, hair * 0.65);
            }
            if (innerAlpha < 0.003) discard_fragment();
            return float4(innerRgb, innerAlpha * u.alpha);
        }

        // 2. 书案东南定向柔和投影（托起整个装裱卷轴，零过绘）
        if (dIn < 0.0) {
            float2 outerCenter = float2(W * 0.5, H * 0.5);
            float2 outerHalf = float2(W * 0.5 + sideTotal, H * 0.5 + matH);
            float2 sp = p - float2(unit * 0.008, unit * 0.012);
            float dSh = sdBox2D(sp - outerCenter, outerHalf);
            if (dSh > -aa && dSh < unit * 0.038) {
                float a = exp(-max(0.0, dSh) / (unit * 0.011)) * 0.46;
                if (a >= 0.003) { return float4(0.06, 0.04, 0.025, a * u.alpha); }
            }
        }
        discard_fragment();
    }

    // 真实手绘生图卷轴装裱贴图管线（scroll-border-h / scroll-roller-v / scroll-corner，1 次纹理采样 + 西北主光统一色温）
    struct ScrollArtVertex { packed_float2 world; packed_float2 uv; };
    struct ScrollArtOut { float4 position [[position]]; float2 world; float2 uv; };
    vertex ScrollArtOut scrollArtVertex(uint id [[vertex_id]], const device ScrollArtVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        ScrollArtVertex sv = v[id];
        ScrollArtOut o;
        o.world = float2(sv.world);
        o.position = clip(o.world, u, float2(0.0));
        o.uv = float2(sv.uv);
        return o;
    }
    fragment float4 scrollArtFragment(ScrollArtOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]]) {
        float4 p = t.sample(s, in.uv);
        if (p.a < 0.02) discard_fragment();
        float3 rgb = clamp(p.rgb / max(p.a, 0.001), 0.0, 1.0);
        if (u.lighting > 0.01) {
            float2 mapUV = clamp(in.world / float2(max(1.0, u.mapWidth), max(1.0, u.mapHeight)), 0.0, 1.0);
            rgb *= studioLight(mapUV, u.lighting * 0.48);
        }
        return float4(clamp(rgb, 0.0, 1.0), p.a * u.alpha);
    }

    // v14.0.0：64B 对齐 SpriteVertex（含稳定 FNV1a 动画相位 seed 与连续平滑 moveBlend，彻底根治 16–30Hz 随机相位抽搐！）
    struct SpriteVertex { packed_float2 center; packed_float2 corner; packed_float4 tint; float size; packed_float2 dir; packed_float2 shift; packed_float3 anim; };
    struct SpriteOut { float4 position [[position]]; float2 uv; float4 tint; };
    vertex SpriteOut spriteVertex(uint id [[vertex_id]], const device SpriteVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]], constant float& progress [[buffer(4)]],
                                  constant float& time [[buffer(5)]]) {
        SpriteVertex s = v[id];
        float pixels = s.size * u.iconZoom;
        float4 tint = float4(s.tint);
        bool fighting = (tint.a > 1.5);
        bool dying = (tint.a < -1.5);
        float sinkY = 0.0;
        float fadeP = clamp(progress, 0.0, 1.0);
        if (dying) {
            float d = -tint.a - 2.0;
            float fadeT = clamp((fadeP - d) / 0.16, 0.0, 1.0);
            tint.a = 1.0 - fadeT;
            sinkY = fadeT * 0.22 * pixels;
        } else if (tint.a < 0.0) {
            tint.a = fadeP;
        } else if (fighting) {
            tint.a = 1.0;
        }
        float2 walk = float2(s.center);
        float2 dir = float2(s.dir);
        float moveBlend = clamp(s.anim[0], 0.0, 1.0);
        float seed = s.anim[1]; // 军团全寿命恒定相位种子（不再随 s.center 乱跳！）
        float2 corner = float2(s.corner);
        float2 extraPx = float2(0.0, sinkY);
        if (fighting) {
            float beat = sin(time * 8.4 + seed);
            float lunge = pow(max(0.0, beat), 3.0) - 0.25 * max(0.0, -beat);
            float2 thrustDir = (moveBlend > 0.15) ? dir : float2((fract(seed * 1.7) > 0.5) ? 1.0 : -1.0, (fract(seed * 3.1) - 0.5) * 0.45);
            extraPx += thrustDir * (lunge * pixels * 0.12) + float2(0.0, -abs(lunge) * pixels * 0.05);
            float squash = 1.0 + lunge * 0.055;
            corner = float2(corner.x * squash, corner.y / squash);
            float ang = clamp(thrustDir.x * lunge * 0.11, -0.16, 0.16);
            float ca = cos(ang), sa = sin(ang);
            corner = float2(corner.x * ca - corner.y * sa, corner.x * sa + corner.y * ca);
        } else if (!dying) {
            // 连续平滑过渡：静止呼吸 ↔ 行军稳步踏步倾身，0 跳变、0 抽搐！
            float breath = sin(time * 2.4 + seed) * 0.014 * (1.0 - moveBlend);
            corner *= float2(1.0 - breath * 0.5, 1.0 + breath);
            if (moveBlend > 0.01) {
                float stride = sin(time * 8.6 + seed);
                float stepLift = abs(stride) * moveBlend;
                extraPx += dir * (stride * moveBlend * min(1.0, pixels * 0.032)) + float2(0.0, -stepLift * min(1.6, pixels * 0.054));
                float stretchY = 1.0 + (stepLift - 0.5 * moveBlend) * 0.048;
                corner = float2(corner.x / sqrt(max(0.5, stretchY)), corner.y * stretchY);
                float lean = clamp((dir.x * 0.075 + dir.y * 0.030 + stride * 0.036) * moveBlend, -0.14, 0.14);
                float ca = cos(lean), sa = sin(lean);
                corner = float2(corner.x * ca - corner.y * sa, corner.x * sa + corner.y * ca);
            }
        }
        SpriteOut o;
        o.position = clip(walk, u, (corner + float2(s.shift)) * pixels + extraPx);
        o.uv = float2(s.corner) + 0.5;
        o.tint = tint;
        return o;
    }
    fragment float4 spriteFragment(SpriteOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 p = t.sample(s, in.uv);
        if (p.a <= 0.01) discard_fragment();
        float lum = p.r / max(p.a, 0.001);
        float lightGrad = 1.12 - 0.16 * in.uv.y - 0.08 * in.uv.x;
        float3 fill = clamp(in.tint.rgb * lightGrad, 0.0, 1.0);
        float3 rim = mix(float3(0.11, 0.09, 0.07), in.tint.rgb, 0.24);
        float3 c = mix(rim, fill, smoothstep(0.42, 0.94, lum));
        return float4(c, p.a * in.tint.a);
    }

    // MARK: - v16.3.0 纯 Metal GPU Instanced 战场/围城/海港封锁/两栖登陆特效管线（单次 Draw Call，零 UIKit CALayer 离屏开销）
    struct GPUFxInstance {
        packed_float2 worldPos;
        packed_float2 extra;
        packed_float4 color;
        packed_float4 params; // x=kind(0 battle,1 siege,2 blockade,3 landing,4 flash), y=radiusPx, z=phase, w=intensity
    };
    struct GPUFxOut {
        float4 position [[position]];
        float2 uv;
        float2 extra;
        float4 color;
        float4 params;
    };
    vertex GPUFxOut gpuFxVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                const device GPUFxInstance* inst [[buffer(0)]],
                                constant Uniforms& u [[buffer(2)]]) {
        const float2 kQuad[6] = {
            float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
            float2(1.0, -1.0),  float2(1.0, 1.0),  float2(-1.0, 1.0)
        };
        GPUFxInstance fx = inst[iid];
        float2 corner = kQuad[vid % 6];
        float radiusPx = fx.params.y * max(0.70, min(1.45, u.iconZoom));
        GPUFxOut o;
        o.position = clip(float2(fx.worldPos), u, corner * radiusPx);
        o.uv = corner;
        o.extra = float2(fx.extra);
        o.color = float4(fx.color);
        o.params = float4(fx.params);
        return o;
    }
    fragment float4 gpuFxFragment(GPUFxOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float2 p = in.uv;
        float r = length(p);
        if (r > 1.0) discard_fragment();
        int kind = int(in.params.x + 0.5);
        float phase = in.params.z;
        float intensity = clamp(in.params.w, 0.0, 1.0);
        float tm = u.time;
        float ang = atan2(p.y, p.x);

        if (kind == 0) {
            // 战火脉冲环 + 6 簇旋转飞溅火星 + 炽热内核（海战偏青白水花炮火，陆战偏朱砂金焰）
            float isNaval = in.extra.x;
            float pulse = fract(tm * 0.95 + phase * 0.15915);
            float ring = exp(-pow((r - (0.28 + pulse * 0.66)) / 0.065, 2.0)) * (1.0 - pulse) * 0.65;
            float core = exp(-r * r * 12.0) * (0.72 + 0.28 * sin(tm * 9.5 + phase));
            float sparkAng = ang * 6.0 - tm * 4.2 + phase;
            float sparkRad = 0.26 + fract(tm * 1.45 + phase * 0.37) * 0.62;
            float sparks = pow(max(0.0, cos(sparkAng)), 10.0) * exp(-pow((r - sparkRad) / 0.11, 2.0)) * (1.0 - r * 0.7);
            float3 hotCol = mix(float3(1.0, 0.78, 0.30), float3(0.86, 0.95, 1.0), isNaval * 0.65);
            float3 outerCol = mix(float3(0.86, 0.24, 0.14), in.color.rgb, 0.38);
            float3 rgb = mix(outerCol, hotCol, clamp(core + sparks * 0.85, 0.0, 1.0));
            float alpha = clamp((core * 0.62 + ring * 0.72 + sparks * 0.80) * intensity, 0.0, 0.92);
            if (alpha < 0.015) discard_fragment();
            return float4(rgb, alpha);
        }
        if (kind == 1) {
            // 围城脉冲阵环：外圈进度弧 + 内圈缓慢旋转虚线围城光圈
            float progress = clamp(in.extra.x, 0.05, 1.0);
            float normAng = fract((ang + 1.5707963) / 6.2831853);
            float track = exp(-pow((r - 0.76) / 0.065, 2.0));
            float arcMask = smoothstep(progress + 0.02, progress - 0.02, normAng);
            float dash = smoothstep(0.15, 0.55, sin(ang * 10.0 + tm * 2.4 + phase));
            float innerRing = exp(-pow((r - 0.50) / 0.05, 2.0)) * (0.35 + 0.45 * dash);
            float glow = exp(-r * r * 6.0) * (0.16 + 0.08 * sin(tm * 3.8 + phase));
            float3 rgb = mix(float3(0.18, 0.14, 0.10), in.color.rgb, clamp(arcMask * 0.92 + 0.25, 0.0, 1.0));
            float alpha = clamp((track * (0.24 + 0.72 * arcMask) + innerRing * 0.42 + glow) * intensity, 0.0, 0.90);
            if (alpha < 0.015) discard_fragment();
            return float4(rgb, alpha);
        }
        if (kind == 2) {
            // 海港封锁朱墨警戒锁链环
            float teeth = smoothstep(-0.1, 0.35, sin(ang * 12.0 - tm * 2.2 + phase));
            float ring = exp(-pow((r - 0.72) / 0.075, 2.0)) * (0.35 + 0.65 * teeth);
            float wave = exp(-pow((r - (0.35 + fract(tm * 0.55 + phase) * 0.58)) / 0.05, 2.0)) * 0.38;
            float3 rgb = mix(float3(0.74, 0.18, 0.14), in.color.rgb, 0.35);
            float alpha = clamp((ring * 0.82 + wave) * intensity, 0.0, 0.88);
            if (alpha < 0.015) discard_fragment();
            return float4(rgb, alpha);
        }
        if (kind == 3) {
            // 两栖抢滩登陆扩浪环 + 舰炮火力点亮
            float w1 = fract(tm * 0.85 + phase * 0.2);
            float w2 = fract(w1 + 0.5);
            float r1 = exp(-pow((r - (0.20 + w1 * 0.72)) / 0.055, 2.0)) * (1.0 - w1);
            float r2 = exp(-pow((r - (0.20 + w2 * 0.72)) / 0.055, 2.0)) * (1.0 - w2);
            float fireFlash = in.extra.x * exp(-r * r * 14.0) * (0.55 + 0.45 * sin(tm * 12.0 + phase));
            float3 rgb = mix(float3(0.92, 0.96, 1.0), float3(1.0, 0.66, 0.26), clamp(fireFlash, 0.0, 1.0));
            float alpha = clamp(((r1 + r2) * 0.72 + fireFlash * 0.75) * intensity, 0.0, 0.90);
            if (alpha < 0.015) discard_fragment();
            return float4(rgb, alpha);
        }
        // kind == 4: 战区光爆/易主晕环
        float beat = 0.55 + 0.45 * sin(tm * 4.0 + phase);
        float halo = exp(-pow((r - 0.64) / 0.12, 2.0)) * 0.65 + exp(-r * r * 4.5) * 0.35;
        float alpha = clamp(halo * beat * intensity, 0.0, 0.75);
        if (alpha < 0.015) discard_fragment();
        return float4(in.color.rgb, alpha);
    }

    // MARK: - v16.3.0 纯 Metal 零缓冲全屏程序化四季大气与天象着色器（彻底告别 CAEmitterLayer 与离屏合成！）
    struct GPUWeatherUniforms {
        float mode;        // 1=spring, 2=summer, 3=drought, 4=autumn, 5=winter, 6=blizzard, 7=rain
        float intensity;
        float time;
        float scale;
        float2 viewport;
        float2 wind;
    };
    struct GPUWeatherOut {
        float4 position [[position]];
        float2 uv;
    };
    static float weatherHash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    vertex GPUWeatherOut gpuWeatherVertex(uint vid [[vertex_id]]) {
        const float2 kTri[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        GPUWeatherOut o;
        float2 pos = kTri[vid % 3];
        o.position = float4(pos, 0.0, 1.0);
        o.uv = pos * 0.5 + 0.5;
        o.uv.y = 1.0 - o.uv.y;
        return o;
    }
    fragment float4 gpuWeatherFragment(GPUWeatherOut in [[stage_in]], constant GPUWeatherUniforms& w [[buffer(0)]]) {
        int m = int(w.mode + 0.5);
        if (m <= 0 || w.intensity <= 0.005) discard_fragment();
        float2 px = in.uv * max(float2(64.0), w.viewport);
        float tm = w.time;
        float edgeDist = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
        float edgeVignette = smoothstep(0.32, 0.0, edgeDist);
        float3 col = float3(1.0);
        float alpha = 0.0;

        if (m == 7) {
            // 霖雨/洪涝：双景深斜风银雨丝 + 水汽微纱
            float rainAcc = 0.0;
            for (int layer = 0; layer < 2; layer++) {
                float fl = float(layer);
                float cellW = (layer == 0) ? 26.0 : 40.0;
                float cellH = (layer == 0) ? 74.0 : 108.0;
                float2 q = float2(px.x + px.y * 0.24 - tm * (140.0 + fl * 70.0), px.y - tm * (560.0 + fl * 260.0));
                float2 cid = floor(q / float2(cellW, cellH));
                float2 f = fract(q / float2(cellW, cellH));
                float h = weatherHash21(cid + fl * 37.1);
                if (h > 0.42) {
                    float cx = 0.2 + fract(h * 13.7) * 0.6;
                    float dx = abs(f.x - cx) * cellW;
                    float streak = smoothstep(1.35, 0.2, dx) * smoothstep(0.05, 0.35, f.y) * smoothstep(0.95, 0.60, f.y);
                    rainAcc += streak * (layer == 0 ? 0.36 : 0.22);
                }
            }
            col = float3(0.84, 0.90, 0.95);
            alpha = (rainAcc + edgeVignette * 0.06) * w.intensity;
        } else if (m == 5 || m == 6) {
            // 隆冬/暴雪：双景深柔光飘雪 + 四边轻寒霜
            float snowAcc = 0.0;
            float density = (m == 6) ? 0.32 : 0.56;
            float speedMul = (m == 6) ? 1.55 : 0.85;
            for (int layer = 0; layer < 2; layer++) {
                float fl = float(layer);
                float sz = (layer == 0) ? 56.0 : 88.0;
                float2 q = float2(px.x + sin(px.y * 0.012 + tm * 1.4 + fl) * 16.0 - tm * (32.0 + fl * 24.0) * speedMul,
                                  px.y - tm * (48.0 + fl * 34.0) * speedMul);
                float2 cid = floor(q / sz);
                float2 f = fract(q / sz) - 0.5;
                float h = weatherHash21(cid + fl * 91.3);
                if (h > density) {
                    float2 off = float2(fract(h * 19.3) - 0.5, fract(h * 41.7) - 0.5) * 0.52;
                    float d = length((f - off) * sz);
                    float rad = (layer == 0) ? (1.8 + fract(h * 7.1) * 1.6) : (2.6 + fract(h * 11.3) * 2.1);
                    snowAcc += smoothstep(rad, rad * 0.25, d) * (layer == 0 ? 0.45 : 0.65);
                }
            }
            col = float3(0.95, 0.98, 1.0);
            alpha = (snowAcc + edgeVignette * (m == 6 ? 0.14 : 0.07)) * w.intensity;
        } else {
            // 仲春(1)/盛夏(2)/大旱(3)/金秋(4)：轻盈飘浮微尘、花瓣与枫叶
            float moteAcc = 0.0;
            float sz = (m == 3) ? 72.0 : 96.0;
            float driftX = (m == 3) ? 62.0 : 24.0;
            float driftY = (m == 1 || m == 4) ? 28.0 : 12.0;
            float2 q = float2(px.x - tm * driftX + sin(px.y * 0.01 + tm) * 18.0, px.y - tm * driftY);
            float2 cid = floor(q / sz);
            float2 f = fract(q / sz) - 0.5;
            float h = weatherHash21(cid + float(m) * 17.7);
            if (h > 0.64) {
                float2 off = float2(fract(h * 23.1) - 0.5, fract(h * 53.9) - 0.5) * 0.55;
                float2 dp = (f - off) * sz;
                float ang = tm * 1.6 + h * 6.283;
                float ca = cos(ang), sa = sin(ang);
                float2 rp = float2(dp.x * ca - dp.y * sa, dp.x * sa + dp.y * ca);
                float d = length(float2(rp.x * 0.65, rp.y * 1.25));
                moteAcc = smoothstep(3.4, 0.9, d) * 0.58;
            }
            if (m == 1) col = float3(0.96, 0.72, 0.76);      // 春樱
            else if (m == 4) col = float3(0.88, 0.42, 0.20); // 秋枫
            else if (m == 3) col = float3(0.84, 0.62, 0.34); // 大旱暖赭
            else col = float3(0.98, 0.90, 0.64);             // 夏曦
            alpha = (moteAcc + edgeVignette * (m == 3 ? 0.09 : 0.035)) * w.intensity;
        }
        if (alpha < 0.008) discard_fragment();
        return float4(col, clamp(alpha, 0.0, 0.55));
    }
    """
}
