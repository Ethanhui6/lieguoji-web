import LieguojiCore

@main enum TerrainCoverProbe {
    static func main() {
        var atlas = PixelMapAtlas(width: 16, height: 1, defaultElevation: 27)
        precondition(TerrainCover(atlas, seed: "no biomes") == nil)
        atlas.biomes = [0,1,2,3,4,5,6,7,8,9,10,11,12,200,7,1]
        atlas.elevations[14] = 19
        atlas.elevations[15] = PixelMapAtlas.seaLevel
        let first = TerrainCover(atlas, seed: "山川")!
        let reload = TerrainCover(atlas, seed: "山川")!
        let other = TerrainCover(atlas, seed: "五国")!
        precondition(first.phase == reload.phase && first.phase != other.phase && first.phase > 0)
        precondition(first.weights == other.weights && first.weights == reload.weights)
        let w = first.weights
        precondition(w.count == 16 && w[0] == .zero && w[13] == .zero && w[14] == .zero)
        precondition(w[1].x > w[2].x && w[1] == w[15] && w[2].z > 0)
        precondition(w[4].w > w[3].w && w[4].w < 178 && w[12].w == 255)
        precondition((5...9).allSatisfy { w[$0].y > 0 && w[$0].w == 0 })
        precondition(w[7].y > w[5].y && w[11].z > w[10].z && w[10].z > w[2].z)
        precondition(w.prefix(12).allSatisfy { $0.w < 178 })
        atlas.biomes.removeLast()
        precondition(TerrainCover(atlas, seed: "truncated") == nil)
        var world = PixelMapAtlas(width: 640, height: 360, defaultElevation: 45)
        world.biomes = ContiguousArray(repeating: 7, count: world.pixelCount)
        let field = TerrainCover(world, seed: "大陆")!
        precondition(field.weights.count * MemoryLayout<SIMD4<UInt8>>.stride == 921_600)
        var hiRes = PixelMapAtlas(width: 1536, height: 864, defaultElevation: 45)
        hiRes.biomes = ContiguousArray(repeating: 6, count: hiRes.pixelCount)
        let hiField = TerrainCover(hiRes, seed: "九州")!
        precondition(hiField.weights.count == 1536 * 864)
        var large = PixelMapAtlas(width: 2048, height: 1025, defaultElevation: 26)
        large.biomes[0] = 2
        precondition(TerrainCover(large, seed: "over budget") == nil)
        print("PASS terrain cover: 12 land biomes, water, missing data, seed, 640×360, 1536×864, 2M size cap")
    }
}
