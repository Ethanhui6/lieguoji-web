import Foundation
import Metal
import simd
import LieguojiCore

/// v38.5.2（Phase 2）Metal Compute GPU 3D 地形法线晕渲与分层等高线烘焙管线（`TerrainComputePipeline`）：
/// 将 `PixelMapAtlas` 的 `UInt8` 高程层直传 Apple Silicon GPU Compute Kernel，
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
        var pad0: UInt32 = 0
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
        uint pad0;
        uint pad1;
    };

    kernel void bakePixelHillshade(
        const device uchar* elevations [[buffer(0)]],
        constant ReliefUniforms& u [[buffer(1)]],
        texture2d<float, access::write> outTex [[texture(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint x = u.tileOriginX + gid.x;
        uint y = u.tileOriginY + gid.y;
        if (x >= u.width || y >= u.height) { return; }

        uint idx = y * u.width + x;
        uchar rawE = elevations[idx];
        float e = float(rawE);

        if (uint(rawE) < u.seaLevel) {
            float depth = clamp(e / max(1.0f, float(u.seaLevel)), 0.0f, 1.0f);
            float shade = (206.0f + depth * 38.0f) / 255.0f;
            outTex.write(float4(shade, shade, min(1.0f, shade + 4.0f / 255.0f), 1.0f), uint2(x, y));
            return;
        }

        uint xm = x > 0 ? (x - 1) : 0;
        uint xp = (x + 1 < u.width) ? (x + 1) : (u.width - 1);
        uint ym = y > 0 ? (y - 1) : 0;
        uint yp = (y + 1 < u.height) ? (y + 1) : (u.height - 1);

        float eL = float(elevations[y * u.width + xm]);
        float eR = float(elevations[y * u.width + xp]);
        float eU = float(elevations[ym * u.width + x]);
        float eD = float(elevations[yp * u.width + x]);

        float exaggeration = u.lightAndExag.w;
        float ambient = u.toneParams.x;
        float contourInterval = u.toneParams.y;
        float contourStrength = u.toneParams.z;
        float dzdx = (eR - eL) * 0.5f * exaggeration * 0.08f;
        float dzdy = (eD - eU) * 0.5f * exaggeration * 0.08f;
        float3 n = normalize(float3(-dzdx, -dzdy, 1.0f));
        float3 l = normalize(u.lightAndExag.xyz);
        float dotL = max(0.0f, dot(n, l));
        float lum = ambient + (1.0f - ambient) * (dotL * 1.25f);

        if (u.showContours != 0u && contourInterval >= 2.0f) {
            float b0 = floor(e / contourInterval);
            float bR = floor(eR / contourInterval);
            float bD = floor(eD / contourInterval);
            if (b0 != bR || b0 != bD) {
                lum *= (1.0f - clamp(contourStrength, 0.0f, 0.6f));
            }
        }

        float3 paper = clamp(float3(lum * 1.015f, lum * 0.998f, lum * 0.968f), 0.35f, 1.08f) * (238.0f / 255.0f);
        outTex.write(float4(clamp(paper, 0.0f, 1.0f), 1.0f), uint2(x, y));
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
            mipmapped: false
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
        guard targetTexture.width == atlas.width, targetTexture.height == atlas.height else { return }
        let elevLen = atlas.elevations.count
        guard elevLen > 0,
              let elevBuf = atlas.elevations.withUnsafeBytes({ raw -> MTLBuffer? in
                  guard let base = raw.baseAddress else { return nil }
                  return device.makeBuffer(bytes: base, length: elevLen, options: .storageModeShared)
              }),
              let enc = commandBuffer.makeComputeCommandEncoder() else {
            return
        }
        enc.setComputePipelineState(pipeline)
        enc.setBuffer(elevBuf, offset: 0, index: 0)
        enc.setTexture(targetTexture, index: 0)

        let tg = MTLSize(width: 16, height: 16, depth: 1)
        let regions: [(x: Int, y: Int, w: Int, h: Int)]
        if let tiles {
            guard !tiles.isEmpty else { enc.endEncoding(); return }
            regions = tiles.compactMap { t in
                let ox = t.tx * atlas.tileSize
                let oy = t.ty * atlas.tileSize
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
                showContours: style.showContours ? 1 : 0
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
    }
}
