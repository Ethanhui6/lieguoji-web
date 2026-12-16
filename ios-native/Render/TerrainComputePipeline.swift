import Foundation
import Metal
import simd
import LieguojiCore

/// v38.5.2（Phase 2）Metal Compute GPU 3D 地形法线晕渲与分层等高线烘焙管线（`TerrainComputePipeline`）：
/// 将 `PixelMapAtlas` 的原始高程与连续坡面一并交给 Apple Silicon GPU Compute Kernel，
/// 在毫秒级内实时生成融入《列国纪》暖宣古籍色温的 3D 山影晕渲与等高线 `.rgba8Unorm` 贴图；
/// 支持全图烘焙与 **脏瓦片局部烘焙（Dirty Tile Dispatch）**，编辑器逐像素刷山谷时零卡顿。
final class TerrainComputePipeline {
    struct ReliefUniforms {
        var width: UInt32
        var height: UInt32
        var tileOriginX: UInt32
        var tileOriginY: UInt32
        var lightAndExag: SIMD4<Float> // xyz = lightDir, w = exaggeration
        var toneParams: SIMD4<Float>   // x = ambient, y = contourInterval, z = contourStrength, w = 0
        var seaLevel: UInt32
        var showContours: UInt32
        var ridgeRadius: UInt32 = 0
        var pad1: UInt32 = 0
    }

    private let device: MTLDevice
    private let pipeline: MTLComputePipelineState

    static let computeSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct ReliefUniforms {
        uint width;
        uint height;
        uint tileOriginX;
        uint tileOriginY;
        float4 lightAndExag;
        float4 toneParams;
        uint seaLevel;
        uint showContours;
        uint ridgeRadius;
        uint pad1;
    };

    static float slopeHeight(uint packedHeight, float center) {
        float surface = float(packedHeight & 65535u) * (1.0f / 256.0f);
        return surface > 0.0f ? surface : center;
    }

    // Stop at a water sample instead of borrowing the opposite bank's
    // altitude. This is only evaluated while baking the terrain texture.
    static float shoulderHeight(uint halfway, uint outer, float center) {
        if ((halfway & 65535u) == 0u) return center;
        return slopeHeight(outer, slopeHeight(halfway, center));
    }

    kernel void bakePixelHillshade(
        const device uint* elevations [[buffer(0)]],
        constant ReliefUniforms& u [[buffer(1)]],
        texture2d<float, access::write> outTex [[texture(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint x = u.tileOriginX + gid.x;
        uint y = u.tileOriginY + gid.y;
        if (x >= u.width || y >= u.height) { return; }

        uint idx = y * u.width + x;
        uint rawE = elevations[idx] >> 16;
        float e = float(rawE);

        if (uint(rawE) < u.seaLevel) {
            float depth = clamp(e / max(1.0f, float(u.seaLevel)), 0.0f, 1.0f);
            float shelf = smoothstep(0.0f, 1.0f, depth);
            float shade = (204.0f + shelf * 40.0f) / 255.0f;
            outTex.write(float4(shade * 0.985f, shade, min(1.0f, shade + 4.5f / 255.0f), 0.0f), uint2(x, y));
            return;
        }

        uint xm = x > 0 ? (x - 1) : 0;
        uint xp = (x + 1 < u.width) ? (x + 1) : (u.width - 1);
        uint ym = y > 0 ? (y - 1) : 0;
        uint yp = (y + 1 < u.height) ? (y + 1) : (u.height - 1);

        // Sample the baked continuous slope, clamping sea neighbours to
        // the local land height to avoid a dark cliff along every coast.
        float mid = slopeHeight(elevations[idx], e);
        // v39.2.7: 3x3 Sobel isotropic gradient + multi-directional oblique-weighted (MDOW) relief.
        float eTL = slopeHeight(elevations[ym * u.width + xm], mid);
        float eTC = slopeHeight(elevations[ym * u.width + x], mid);
        float eTR = slopeHeight(elevations[ym * u.width + xp], mid);
        float eML = slopeHeight(elevations[y * u.width + xm], mid);
        float eMR = slopeHeight(elevations[y * u.width + xp], mid);
        float eBL = slopeHeight(elevations[yp * u.width + xm], mid);
        float eBC = slopeHeight(elevations[yp * u.width + x], mid);
        float eBR = slopeHeight(elevations[yp * u.width + xp], mid);

        float exaggeration = u.lightAndExag.w;
        float ambient = u.toneParams.x;
        float contourInterval = u.toneParams.y;
        float contourStrength = u.toneParams.z;
        float dzdx = ((eTR + 2.0f * eMR + eBR) - (eTL + 2.0f * eML + eBL)) * 0.125f * exaggeration * 0.095f;
        float dzdy = ((eBL + 2.0f * eBC + eBR) - (eTL + 2.0f * eTC + eTR)) * 0.125f * exaggeration * 0.095f;
        float aboveSea = max(0.0f, e - float(u.seaLevel)) / max(1.0f, 100.0f - float(u.seaLevel));
        float high = smoothstep(0.16f, 0.60f, aboveSea);
        float shoulder = 0.0f;
        if (high > 0.0f && u.ridgeRadius > 1u) {
            // Two baselines retain the local face and the continuous range.
            // Each difference is normalized to one pixel before blending.
            uint r = u.ridgeRadius;
            uint l = x > r ? x - r : 0u;
            uint h = min(x + r, u.width - 1u);
            uint t = y > r ? y - r : 0u;
            uint b = min(y + r, u.height - 1u);
            float west = shoulderHeight(elevations[y*u.width+(x+l)/2u], elevations[y*u.width+l], mid);
            float east = shoulderHeight(elevations[y*u.width+(x+h)/2u], elevations[y*u.width+h], mid);
            float north = shoulderHeight(elevations[(y+t)/2u*u.width+x], elevations[t*u.width+x], mid);
            float south = shoulderHeight(elevations[(y+b)/2u*u.width+x], elevations[b*u.width+x], mid);
            float broad = exaggeration * 0.095f / (2.0f * float(r));
            dzdx = mix(dzdx, (east - west) * broad * 1.55f, high * 0.44f);
            dzdy = mix(dzdy, (south - north) * broad * 1.55f, high * 0.44f);
            float delta = mid - (west + east + north + south) * 0.25f;
            shoulder = clamp(delta / (0.52f * float(r)), -1.0f, 1.0f) * high;
        }
        float3 n = normalize(float3(-dzdx, -dzdy, 1.0f));
        float3 lMain = normalize(u.lightAndExag.xyz);
        float3 lWest = normalize(float3(-0.88f, -0.18f, 0.44f));
        float3 lNorth = normalize(float3(-0.18f, -0.88f, 0.44f));
        float dotM = max(0.0f, dot(n, lMain)) * 0.54f
                   + max(0.0f, dot(n, lWest)) * 0.24f
                   + max(0.0f, dot(n, lNorth)) * 0.15f
                   + n.z * 0.07f;

        // Crisp ridge highlights & concave valley ambient occlusion for legible mountain chains at all zooms.
        float eAvg = (eTL + eTC + eTR + eML + eMR + eBL + eBC + eBR) * 0.125f;
        float cavity = clamp((mid - eAvg) * 1.8f + (e - mid) * 0.046f, -1.0f, 1.0f);
        float shade = clamp(dotM * 1.22f + cavity * (0.19f - 0.08f * high)
                            + shoulder * 0.28f, 0.0f, 1.28f);
        float lum = ambient + (1.0f - ambient) * shade;

        // Smooth anti-aliased elevation contours with subtle emphasis on every 5th index band.
        if (u.showContours != 0u && contourInterval >= 2.0f) {
            float gradPx = max(0.35f, length(float2(eMR - eML, eBC - eTC)) * 0.5f);
            float phase = fract(e / contourInterval);
            float distToBand = min(phase, 1.0f - phase) * contourInterval;
            float cLine = 1.0f - smoothstep(0.0f, gradPx * 1.08f, distToBand);
            float slopeMask = smoothstep(0.45f, 2.25f, gradPx);
            float bandIdx = floor((e + contourInterval * 0.5f) / contourInterval);
            float isIndex = (abs(bandIdx - floor(bandIdx / 5.0f) * 5.0f) < 0.5f) ? 1.0f : 0.50f;
            lum *= 1.0f - cLine * slopeMask * isIndex * clamp(contourStrength * 0.66f, 0.0f, 0.38f);
        }

        // Imhof-inspired warm sunlit rag-paper highs balanced against cool slate-indigo valleys.
        float sunT = clamp((dotM - 0.26f) / 0.62f, 0.0f, 1.0f);
        float3 reliefTint = mix(float3(0.905f, 0.942f, 1.012f), float3(1.068f, 1.028f, 0.942f), sunT);
        float3 paper = clamp(reliefTint * lum, 0.34f, 1.12f) * (238.0f / 255.0f);
        // RGB still feeds the multiply pass. The unused alpha holds the real
        // altitude above sea level, independent of political tint or lighting.
        outTex.write(float4(clamp(paper, 0.0f, 1.0f), clamp(aboveSea, 0.0f, 1.0f)), uint2(x, y));
    }
    """

    init?(device: MTLDevice) {
        self.device = device
        guard let library = try? device.makeLibrary(source: Self.computeSource, options: nil),
              let fn = library.makeFunction(name: "bakePixelHillshade"),
              let pso = try? device.makeComputePipelineState(function: fn) else {
            return nil
        }
        self.pipeline = pso
    }

    /// 分配与 `atlas` 尺寸一致的可读可写 `.rgba8Unorm` 晕渲贴图。
    func makeTargetTexture(width: Int, height: Int) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: max(1, width),
            height: max(1, height),
            mipmapped: true
        )
        desc.usage = [.shaderWrite, .shaderRead]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    /// 仅重绘指定脏瓦片列表（若 `tiles == nil` 则烘焙全图）。
    func encode(
        atlas: PixelMapAtlas,
        style: PixelHydrology.ReliefStyle = PixelHydrology.ReliefStyle(),
        tiles: [PixelMapAtlas.TileCoord]? = nil,
        into targetTexture: MTLTexture,
        commandBuffer: MTLCommandBuffer
    ) {
        guard atlas.width > 0, atlas.height > 0,
              targetTexture.width == atlas.width, targetTexture.height == atlas.height else { return }
        guard tiles?.isEmpty != true,
              let field = ReliefSlopeField.bake(atlas.elevations, width: atlas.width,
                                                height: atlas.height, seaLevel: PixelMapAtlas.seaLevel),
              let elevBuf = field.withUnsafeBytes({ raw -> MTLBuffer? in
                  guard let base = raw.baseAddress else { return nil }
                  return device.makeBuffer(bytes: base, length: raw.count, options: .storageModeShared)
              }),
              let enc = commandBuffer.makeComputeCommandEncoder() else {
            return
        }
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(elevBuf, offset: 0, index: 0)
        enc.setTexture(targetTexture, index: 0)

        let maxThreads = max(1, pipeline.maxTotalThreadsPerThreadgroup)
        let execW = max(1, pipeline.threadExecutionWidth)
        let tgW = min(16, min(execW, maxThreads))
        let tgH = max(1, min(16, maxThreads / max(1, tgW)))
        let tg = MTLSize(width: tgW, height: tgH, depth: 1)
        let regions: [(x: Int, y: Int, w: Int, h: Int)]
        let radius = RidgeContrastModel.radius(width: atlas.width, height: atlas.height)
        if let tiles {
            let dirty = tiles.compactMap { tile -> Int? in
                guard (0..<atlas.tilesX).contains(tile.tx), (0..<atlas.tilesY).contains(tile.ty) else { return nil }
                return tile.ty * atlas.tilesX + tile.tx
            }
            // The two smoothing passes and the widest normal both read
            // beyond the edited pixel. Include those neighbours exactly once.
            let reach = 2 * ReliefSlopeField.radius(width: atlas.width) + max(1, radius)
            let affected = RidgeContrastModel.affectedTiles(indices: dirty, columns: atlas.tilesX,
                                                           rows: atlas.tilesY, tileSize: atlas.tileSize, reach: reach)
            guard !affected.isEmpty else { enc.endEncoding(); return }
            regions = affected.compactMap { index in
                let ox = (index % atlas.tilesX) * atlas.tileSize
                let oy = (index / atlas.tilesX) * atlas.tileSize
                let rw = min(atlas.tileSize, atlas.width - ox)
                let rh = min(atlas.tileSize, atlas.height - oy)
                return (rw > 0 && rh > 0) ? (ox, oy, rw, rh) : nil
            }
        } else {
            regions = [(0, 0, atlas.width, atlas.height)]
        }

        for r in regions {
            var u = ReliefUniforms(
                width: UInt32(atlas.width),
                height: UInt32(atlas.height),
                tileOriginX: UInt32(r.x),
                tileOriginY: UInt32(r.y),
                lightAndExag: SIMD4<Float>(style.lightX, style.lightY, style.lightZ, style.exaggeration),
                toneParams: SIMD4<Float>(style.ambient, style.contourInterval, style.contourStrength, 0),
                seaLevel: UInt32(PixelMapAtlas.seaLevel),
                showContours: style.showContours ? 1 : 0,
                ridgeRadius: UInt32(radius)
            )
            enc.setBytes(&u, length: MemoryLayout<ReliefUniforms>.stride, index: 1)
            let groups = MTLSize(
                width: (r.w + tg.width - 1) / tg.width,
                height: (r.h + tg.height - 1) / tg.height,
                depth: 1
            )
            enc.dispatchThreadgroups(groups, threadsPerThreadgroup: tg)
        }
        enc.endEncoding()
        if targetTexture.mipmapLevelCount > 1, let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: targetTexture)
            blit.endEncoding()
        }
    }
}
