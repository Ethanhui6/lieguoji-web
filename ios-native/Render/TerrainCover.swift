import LieguojiCore

/// One map-space texel holds four blend weights. A filtered biome ID would
/// incorrectly create grassland between e.g. sand and forest. Unknown and
/// submerged cells contribute no material. The field never drives gameplay.
struct TerrainCover {
    let weights: [SIMD4<UInt8>]
    let phase: Float
    static let maximumPixels = 2048 * 1024

    init?(_ atlas: PixelMapAtlas, seed: String) {
        let count = atlas.pixelCount
        guard count > 0, count <= Self.maximumPixels,
              count == atlas.elevations.count, count == atlas.biomes.count else { return nil }
        // Channels hold dune, canopy, frost and grass/wetland coverage.
        // Only genuine marshes can exceed 0.70 in the fourth channel.
        let palette: [SIMD4<UInt8>] = [
            .zero, SIMD4(255,0,0,0), SIMD4(156,0,48,0),
            SIMD4(0,0,0,91), SIMD4(0,0,0,155),
            SIMD4(0,178,0,0), SIMD4(0,204,0,0),
            SIMD4(0,255,0,0), SIMD4(0,235,0,0), SIMD4(0,168,0,0),
            SIMD4(0,0,130,0), SIMD4(0,0,255,0), SIMD4(0,0,0,255)
        ]
        var pixels = [SIMD4<UInt8>](repeating: .zero, count: count)
        var hasMaterial = false
        for i in 0..<count where atlas.elevations[i] >= PixelMapAtlas.seaLevel {
            let index = Int(atlas.biomes[i])
            if index > 0 && index < palette.count {
                pixels[i] = palette[index]
                hasMaterial = true
            }
        }
        guard hasMaterial else { return nil }
        weights = pixels
        // Do not use Swift's process-randomized hashValue. Reserve 0 for
        // disabled detail and keep the offset short for shader precision.
        let hash = seed.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        phase = 1 + Float(hash & 0xffff) / 1024
    }
}

#if canImport(Metal)
import Metal

extension TerrainCover {
    static func upload(_ atlas: PixelMapAtlas, seed: String, device: MTLDevice, commandBuffer: MTLCommandBuffer? = nil) -> (texture: MTLTexture, phase: Float)? {
        guard let cover = TerrainCover(atlas, seed: seed) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
            width: atlas.width, height: atlas.height, mipmapped: commandBuffer != nil)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        cover.weights.withUnsafeBytes { raw in
            if let start = raw.baseAddress {
                texture.replace(region: MTLRegionMake2D(0, 0, atlas.width, atlas.height),
                                mipmapLevel: 0, withBytes: start, bytesPerRow: atlas.width * 4)
            }
        }
        if let commandBuffer, texture.mipmapLevelCount > 1, let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
        }
        return (texture, cover.phase)
    }
}
#endif
