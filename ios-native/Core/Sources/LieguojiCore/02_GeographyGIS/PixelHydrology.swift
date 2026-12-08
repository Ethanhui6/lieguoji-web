import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// v38.5.2（Phase 2）像素级地质侵蚀、汇流水系、3D 法线晕渲与等高线烘焙引擎（`PixelHydrology`）：
/// 参考并超越原作《架空世界模拟器》v2（2026.11.18）的 `relief-erosion` / `terrain-erosion` 管线：
/// 1. 板块大陆模板生成器（`generateTectonicHeights`）：确定性 Voronoi 板块碰撞造山、裂谷海盆与岛弧，支持任意画幅宽高比；
/// 2. 像素级 Priority-Flood 填洼算法（确定性最小堆 + 像素下标决胜），保证全陆地无死洼地，水系必定入海；
/// 3. D8 汇流方向、汇水面积累积与 Strahler 支流分级（输出 `UInt8 riverFlow` 与 `UInt8 strahler`）；
/// 4. 内陆河流下切与山脊锐化侵蚀（`erodeInland`），严格保护原始海岸线与小岛面积；
/// 5. 定向 3D 法线地形晕渲（西北御案主光 `(-0.62, -0.56, 0.55)`）与宣纸古籍分层等高线烘焙。
public enum PixelHydrology {

    public struct HydrologyResult: Sendable {
        public let width: Int
        public let height: Int
        /// D8 流向索引（0..7 对应 8 邻域，255 表示海洋/入海口）。
        public let flowDir: ContiguousArray<UInt8>
        /// 每像素累积上游汇水像素数。
        public let accumulation: ContiguousArray<UInt32>
        /// 对数归一化河道流量（0..255，用于 `PixelMapAtlas.riverFlow` 与着色器河宽）。
        public let riverFlow: ContiguousArray<UInt8>
        /// Strahler 河道分级（0 = 非河道，1 = 溪流，2 = 支流，3+ = 大江干流）。
        public let strahler: ContiguousArray<UInt8>
        public let maxAccumulation: UInt32
    }

    public struct ReliefStyle: Sendable, Equatable {
        public var lightX: Float = -0.62
        public var lightY: Float = -0.56
        public var lightZ: Float = 0.55
        public var exaggeration: Float = 2.4
        public var ambient: Float = 0.66
        public var showContours: Bool = true
        public var contourInterval: Float = 10.0
        public var contourStrength: Float = 0.24
        public init() {}
    }

    private static let dx8: [Int] = [1, 1, 0, -1, -1, -1, 0, 1]
    private static let dy8: [Int] = [0, 1, 1, 1, 0, -1, -1, -1]
    private static let invDist8: [Float] = [1.0, 0.70710678, 1.0, 0.70710678, 1.0, 0.70710678, 1.0, 0.70710678]

    // MARK: - Deterministic Min-Heap for Priority-Flood

    private struct HeapNode {
        let elev: Float
        let idx: Int
    }

    private struct MinHeap {
        private var data = [HeapNode]()
        mutating func reserve(_ n: Int) { data.reserveCapacity(n) }
        var isEmpty: Bool { data.isEmpty }
        @inline(__always)
        private func less(_ a: HeapNode, _ b: HeapNode) -> Bool {
            if a.elev != b.elev { return a.elev < b.elev }
            return a.idx < b.idx
        }
        mutating func push(_ node: HeapNode) {
            data.append(node)
            var i = data.count - 1
            while i > 0 {
                let p = (i - 1) >> 1
                if less(data[i], data[p]) {
                    data.swapAt(i, p)
                    i = p
                } else { break }
            }
        }
        mutating func pop() -> HeapNode {
            let top = data[0]
            let last = data.removeLast()
            if !data.isEmpty {
                data[0] = last
                let n = data.count
                var i = 0
                while true {
                    let l = (i << 1) + 1
                    let r = l + 1
                    var best = i
                    if l < n && less(data[l], data[best]) { best = l }
                    if r < n && less(data[r], data[best]) { best = r }
                    if best == i { break }
                    data.swapAt(i, best)
                    i = best
                }
            }
            return top
        }
    }

    // MARK: - Deterministic Seeded PRNG & Value Noise

    private struct SplitMix64 {
        var state: UInt64
        init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
        mutating func nextU64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func nextFloat() -> Float {
            Float(nextU64() >> 40) / Float(1 << 24)
        }
    }

    private static func seedHash(_ s: String) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }

    @inline(__always)
    private static func hash2(_ ix: Int, _ iy: Int, _ salt: UInt64) -> Float {
        var z = UInt64(bitPattern: Int64(ix &* 374761393 &+ iy &* 668265263)) ^ salt
        z = (z ^ (z >> 29)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 31)) &* 0x94D049BB133111EB
        return Float((z ^ (z >> 28)) & 0xFFFFFF) / Float(0x1000000)
    }

    private static func valueNoise(_ x: Float, _ y: Float, salt: UInt64) -> Float {
        let ix = Int(x.rounded(.down)), iy = Int(y.rounded(.down))
        let fx = x - Float(ix), fy = y - Float(iy)
        let ux = fx * fx * (3 - 2 * fx)
        let uy = fy * fy * (3 - 2 * fy)
        let a = hash2(ix, iy, salt)
        let b = hash2(ix + 1, iy, salt)
        let c = hash2(ix, iy + 1, salt)
        let d = hash2(ix + 1, iy + 1, salt)
        return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uy
    }

    private static func fbm(_ x: Float, _ y: Float, octaves: Int, salt: UInt64) -> Float {
        var sum: Float = 0, amp: Float = 0.5, freq: Float = 1.0, norm: Float = 0
        for o in 0..<octaves {
            sum += amp * valueNoise(x * freq, y * freq, salt: salt &+ UInt64(o) &* 0x9E3779B9)
            norm += amp
            amp *= 0.5
            freq *= 2.03
        }
        return norm > 0 ? sum / norm : 0.5
    }

    // MARK: - 1. Tectonic Plate Continent Generator (FMS v2 Template Parity)

    /// 板块大陆高程生成器：模拟陆壳/洋壳板块碰撞造山、俯冲海沟与裂谷，输出 `0...100` 高程数组。
    public static func generateTectonicHeights(
        width: Int,
        height: Int,
        seed: String,
        plateCount: Int = 10,
        continentalRatio: Float = 0.48
    ) -> ContiguousArray<UInt8> {
        let w = max(16, width), h = max(16, height)
        let pCount = max(4, min(32, plateCount))
        let salt = seedHash(seed)
        var rng = SplitMix64(seed: salt)

        struct Plate {
            let x: Float, y: Float
            let vx: Float, vy: Float
            let isContinental: Bool
            let baseHeight: Float
        }
        var plates = [Plate]()
        plates.reserveCapacity(pCount)
        let targetLand = max(2, min(pCount - 1, Int((Float(pCount) * continentalRatio).rounded())))
        for i in 0..<pCount {
            let isCont = i < targetLand
            // 陆壳板块偏向画幅腹地，避免大陆被生硬切在卷轴边缘
            let px = isCont ? (0.16 + rng.nextFloat() * 0.68) : (0.04 + rng.nextFloat() * 0.92)
            let py = isCont ? (0.18 + rng.nextFloat() * 0.64) : (0.04 + rng.nextFloat() * 0.92)
            let ang = Double(rng.nextFloat()) * Double.pi * 2.0
            let spd = 0.35 + rng.nextFloat() * 0.65
            let base: Float = isCont ? (29.0 + rng.nextFloat() * 14.0) : (4.0 + rng.nextFloat() * 9.0)
            plates.append(Plate(x: px, y: py, vx: Float(cos(ang)) * spd, vy: Float(sin(ang)) * spd, isContinental: isCont, baseHeight: base))
        }

        let aspect = Float(w) / Float(h)
        var out = ContiguousArray<UInt8>(repeating: 8, count: w * h)
        for y in 0..<h {
            let ny = (Float(y) + 0.5) / Float(h)
            let edgeY = min(ny, 1.0 - ny)
            let row = y * w
            for x in 0..<w {
                let nx = (Float(x) + 0.5) / Float(w)
                let edgeX = min(nx, 1.0 - nx)
                // 域翘曲打破生硬直线板块边界
                let wx = (fbm(nx * 5.2 * aspect, ny * 5.2, octaves: 3, salt: salt ^ 0x11) - 0.5) * 0.14
                let wy = (fbm(nx * 5.2 * aspect + 19.3, ny * 5.2 + 7.1, octaves: 3, salt: salt ^ 0x22) - 0.5) * 0.14
                let qx = nx + wx, qy = ny + wy

                var d1 = Float.greatestFiniteMagnitude
                var d2 = Float.greatestFiniteMagnitude
                var p1 = 0, p2 = 0
                for i in 0..<pCount {
                    let dx = (qx - plates[i].x) * aspect
                    let dy = qy - plates[i].y
                    let d = dx * dx + dy * dy
                    if d < d1 {
                        d2 = d1; p2 = p1
                        d1 = d; p1 = i
                    } else if d < d2 {
                        d2 = d; p2 = i
                    }
                }
                let s1 = d1.squareRoot(), s2 = d2.squareRoot()
                let borderDist = max(0, s2 - s1)
                let borderFactor = Float(exp(-Double(borderDist * borderDist) / 0.0045))

                let a = plates[p1], b = plates[p2]
                let nbx = (b.x - a.x) * aspect, nby = b.y - a.y
                let nLen = max(1e-4, (nbx * nbx + nby * nby).squareRoot())
                // 正值表示两板块相向挤压（造山带），负值表示分离（裂谷）
                let convergence = ((a.vx - b.vx) * nbx + (a.vy - b.vy) * nby) / nLen

                var elev = a.baseHeight
                if a.isContinental && b.isContinental {
                    elev += borderFactor * max(-10.0, convergence * 38.0)
                } else if a.isContinental != b.isContinental {
                    if a.isContinental {
                        elev += borderFactor * max(-6.0, convergence * 26.0)
                    } else {
                        elev -= borderFactor * max(0, convergence * 8.0)
                    }
                } else {
                    // 洋壳碰撞微抬岛弧
                    if convergence > 0.35 {
                        elev += borderFactor * (convergence - 0.35) * 20.0
                    }
                }
                // 多重山脊噪点
                let detail = fbm(nx * 10.5 * aspect, ny * 10.5, octaves: 4, salt: salt ^ 0x55)
                let ridge = 1.0 - abs(fbm(nx * 7.8 * aspect + 41.0, ny * 7.8, octaves: 3, salt: salt ^ 0x77) * 2.0 - 1.0)
                elev += (detail - 0.48) * 24.0 + (a.isContinental ? ridge * ridge * 16.0 : 0)

                // 卷轴四周有机域翘曲入海衰减（避免死板直线方框海缘）
                let edgeWarp = (fbm(nx * 6.4 * aspect + 13.7, ny * 6.4 + 29.1, octaves: 2, salt: salt ^ 0x99) - 0.5) * 0.055
                let edgeMargin = min((edgeX + edgeWarp) / 0.095, (edgeY + edgeWarp) / 0.115)
                if edgeMargin < 1.0 {
                    let t = max(0, edgeMargin)
                    elev = elev * (t * t * (3 - 2 * t)) + 4.0 * (1 - t)
                }
                out[row + x] = UInt8(max(0, min(100, Int(elev.rounded()))))
            }
        }
        return out
    }

    // MARK: - 2. Priority-Flood + D8 Flow Accumulation + Strahler Order

    /// 在像素高程图上执行确定性 Priority-Flood 填洼、D8 汇流与 Strahler 分级。
    public static func computeHydrology(
        elevations: ContiguousArray<UInt8>,
        width: Int,
        height: Int,
        seaLevel: UInt8 = PixelMapAtlas.seaLevel,
        riverThresholdPixels: Int? = nil
    ) -> HydrologyResult {
        let count = width * height
        guard count > 0, elevations.count == count else {
            return HydrologyResult(width: width, height: height, flowDir: [], accumulation: [], riverFlow: [], strahler: [], maxAccumulation: 0)
        }

        var filled = ContiguousArray<Float>(repeating: 0, count: count)
        var visited = ContiguousArray<UInt8>(repeating: 0, count: count)
        var heap = MinHeap()
        heap.reserve(count / 4)

        // 所有海洋像素与画幅边缘陆地作为入海汇点入堆
        for y in 0..<height {
            let row = y * width
            let onBorderY = (y == 0 || y == height - 1)
            for x in 0..<width {
                let idx = row + x
                let e = Float(elevations[idx])
                filled[idx] = e
                if elevations[idx] < seaLevel || onBorderY || x == 0 || x == width - 1 {
                    visited[idx] = 1
                    heap.push(HeapNode(elev: e, idx: idx))
                }
            }
        }

        let eps: Float = 0.0025
        while !heap.isEmpty {
            let cur = heap.pop()
            let cx = cur.idx % width
            let cy = cur.idx / width
            for d in 0..<8 {
                let nx = cx + dx8[d]
                let ny = cy + dy8[d]
                if nx < 0 || nx >= width || ny < 0 || ny >= height { continue }
                let nIdx = ny * width + nx
                if visited[nIdx] != 0 { continue }
                visited[nIdx] = 1
                let rawE = Float(elevations[nIdx])
                let nextE = max(rawE, cur.elev + eps)
                filled[nIdx] = nextE
                heap.push(HeapNode(elev: nextE, idx: nIdx))
            }
        }

        // D8 最陡下坡方向 + 入度统计（Kahn 拓扑排序零递归）
        var flowDir = ContiguousArray<UInt8>(repeating: 255, count: count)
        var indegree = ContiguousArray<UInt8>(repeating: 0, count: count)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let idx = row + x
                if elevations[idx] < seaLevel { continue }
                let e0 = filled[idx]
                var bestDir: UInt8 = 255
                var bestSlope: Float = 0
                for d in 0..<8 {
                    let nx = cxClamp(x + dx8[d], maxVal: width)
                    let ny = cxClamp(y + dy8[d], maxVal: height)
                    if nx < 0 || ny < 0 { continue }
                    let nIdx = ny * width + nx
                    let slope = (e0 - filled[nIdx]) * invDist8[d]
                    if slope > bestSlope {
                        bestSlope = slope
                        bestDir = UInt8(d)
                    }
                }
                if bestDir < 8 {
                    flowDir[idx] = bestDir
                    let tIdx = (y + dy8[Int(bestDir)]) * width + (x + dx8[Int(bestDir)])
                    indegree[tIdx] &+= 1
                }
            }
        }

        var accum = ContiguousArray<UInt32>(repeating: 1, count: count)
        var order = ContiguousArray<UInt8>(repeating: 0, count: count)
        var orderMaxChild = ContiguousArray<UInt8>(repeating: 0, count: count)
        var orderMaxCount = ContiguousArray<UInt8>(repeating: 0, count: count)
        let threshold = UInt32(max(8, riverThresholdPixels ?? max(16, count / 1600)))

        var queue = [Int]()
        queue.reserveCapacity(count / 2)
        for i in 0..<count {
            if elevations[i] < seaLevel {
                accum[i] = 0
            } else if indegree[i] == 0 {
                queue.append(i)
            }
        }

        var head = 0
        var maxAcc: UInt32 = 1
        while head < queue.count {
            let cur = queue[head]; head += 1
            let myAcc = accum[cur]
            if myAcc > maxAcc { maxAcc = myAcc }

            let myOrd: UInt8
            if myAcc >= threshold {
                if orderMaxChild[cur] == 0 {
                    myOrd = 1
                } else if orderMaxCount[cur] >= 2 {
                    myOrd = min(8, orderMaxChild[cur] + 1)
                } else {
                    myOrd = orderMaxChild[cur]
                }
            } else {
                myOrd = 0
            }
            order[cur] = myOrd

            let d = Int(flowDir[cur])
            guard d < 8 else { continue }
            let tx = (cur % width) + dx8[d]
            let ty = (cur / width) + dy8[d]
            let target = ty * width + tx
            accum[target] = accum[target].addingReportingOverflow(myAcc).partialValue
            if myOrd > 0 {
                if myOrd > orderMaxChild[target] {
                    orderMaxChild[target] = myOrd
                    orderMaxCount[target] = 1
                } else if myOrd == orderMaxChild[target] {
                    orderMaxCount[target] = min(255, orderMaxCount[target] + 1)
                }
            }
            if indegree[target] > 0 {
                indegree[target] -= 1
                if indegree[target] == 0 && elevations[target] >= seaLevel {
                    queue.append(target)
                }
            }
        }

        var riverFlow = ContiguousArray<UInt8>(repeating: 0, count: count)
        let logMin = log(Double(threshold))
        let logDen = max(0.5, log(Double(max(maxAcc, threshold + 1))) - logMin)
        for i in 0..<count where elevations[i] >= seaLevel && accum[i] >= threshold {
            let t = (log(Double(accum[i])) - logMin) / logDen
            riverFlow[i] = UInt8(max(1, min(255, Int((t * 254.0 + 1.0).rounded()))))
        }
        return HydrologyResult(
            width: width,
            height: height,
            flowDir: flowDir,
            accumulation: accum,
            riverFlow: riverFlow,
            strahler: order,
            maxAccumulation: maxAcc
        )
    }

    @inline(__always)
    private static func cxClamp(_ v: Int, maxVal: Int) -> Int {
        (v >= 0 && v < maxVal) ? v : -1
    }

    // MARK: - 3. Inland Stream-Power Erosion & Ridge Sharpening

    /// 内陆侵蚀（雕刻河谷 + 柔和锐化分水岭山脊），严格锁定海陆边界绝不淹没现有海岸或微岛。
    @discardableResult
    public static func erodeInland(
        atlas: inout PixelMapAtlas,
        iterations: Int = 2,
        carveStrength: Float = 0.28,
        ridgeLift: Float = 0.14
    ) -> HydrologyResult {
        let iters = max(1, min(6, iterations))
        let w = atlas.width, h = atlas.height
        let sea = PixelMapAtlas.seaLevel
        var lastHydro = computeHydrology(elevations: atlas.elevations, width: w, height: h, seaLevel: sea)

        for _ in 0..<iters {
            var next = atlas.elevations
            for y in 1..<(h - 1) {
                let row = y * w
                for x in 1..<(w - 1) {
                    let idx = row + x
                    let e = atlas.elevations[idx]
                    guard e >= sea else { continue }
                    // 紧邻海岸线像素锁定高程下限，防止侵蚀吞掉窄海峡与小岛
                    let touchesSea = atlas.elevations[idx - 1] < sea
                        || atlas.elevations[idx + 1] < sea
                        || atlas.elevations[idx - w] < sea
                        || atlas.elevations[idx + w] < sea
                    let flow = Float(lastHydro.riverFlow[idx]) / 255.0
                    let avgNb = Float(
                        Int(atlas.elevations[idx - 1])
                        + Int(atlas.elevations[idx + 1])
                        + Int(atlas.elevations[idx - w])
                        + Int(atlas.elevations[idx + w])
                    ) * 0.25
                    var v = Float(e)
                    if flow > 0.01 && !touchesSea {
                        // 河道流功率下切
                        let incision = flow.squareRoot() * max(0, v - Float(sea + 1)) * carveStrength * 0.45
                        v -= incision
                    } else if v > avgNb + 1.5 && v > 44 {
                        // 高山分水岭轻微锐化脊线
                        v += min(4.0, (v - avgNb) * ridgeLift)
                    } else if !touchesSea {
                        // 坡面热侵蚀平滑
                        v += (avgNb - v) * 0.08
                    }
                    let floorLand: Float = touchesSea ? Float(sea) : Float(sea)
                    next[idx] = UInt8(max(Int(floorLand), min(100, Int(v.rounded()))))
                }
            }
            atlas.elevations = next
            lastHydro = computeHydrology(elevations: atlas.elevations, width: w, height: h, seaLevel: sea)
        }
        atlas.riverFlow = lastHydro.riverFlow
        atlas.markAllDirty()
        return lastHydro
    }

    /// v38.7.6：将规则/Voronoi 格网高程桥接至 `PixelMapAtlas` 执行内陆水文侵蚀（雕河谷 + 锐山脊），严格保留原有海陆分布。
    public static func erodeGridHeights(
        _ heights: [UInt8],
        cols: Int,
        rows: Int,
        iterations: Int = 2,
        carveStrength: Float = 0.32,
        ridgeLift: Float = 0.16
    ) -> [UInt8] {
        guard cols >= 8, rows >= 8, heights.count >= cols * rows else { return heights }
        var atlas = PixelMapAtlas(width: cols, height: rows, defaultElevation: 10)
        let total = cols * rows
        for i in 0..<total {
            atlas.elevations[i] = min(100, heights[i])
        }
        _ = erodeInland(atlas: &atlas, iterations: iterations, carveStrength: carveStrength, ridgeLift: ridgeLift)
        var out = heights
        for i in 0..<total {
            let orig = heights[i]
            let eroded = atlas.elevations[i]
            out[i] = orig >= PixelMapAtlas.seaLevel ? max(PixelMapAtlas.seaLevel, eroded) : min(PixelMapAtlas.seaLevel - 1, orig)
        }
        return out
    }

    // MARK: - 4. 3D Hillshade & Hypsometric Contours (Warm Parchment Palette)

    /// 烘焙 3D 法线地形晕渲 + 可选等高线 RGBA 纹理（可直接上传 Metal `.rgba8Unorm` 叠加宣纸地貌）。
    public static func bakeHillshadeRGBA(
        elevations: ContiguousArray<UInt8>,
        width: Int,
        height: Int,
        style: ReliefStyle = ReliefStyle()
    ) -> [UInt8] {
        let count = width * height
        guard count > 0, elevations.count == count else { return [] }
        let lLen = max(1e-4, (style.lightX * style.lightX + style.lightY * style.lightY + style.lightZ * style.lightZ).squareRoot())
        let lx = style.lightX / lLen, ly = style.lightY / lLen, lz = style.lightZ / lLen
        let interval = max(2.0, style.contourInterval)
        var rgba = [UInt8](repeating: 255, count: count * 4)

        for y in 0..<height {
            let ym = max(0, y - 1), yp = min(height - 1, y + 1)
            let row = y * width
            for x in 0..<width {
                let xm = max(0, x - 1), xp = min(width - 1, x + 1)
                let idx = row + x
                let e = Float(elevations[idx])
                let off = idx * 4
                if elevations[idx] < PixelMapAtlas.seaLevel {
                    // 海洋保持温和中性乘色
                    let depth = max(0, min(1, e / Float(PixelMapAtlas.seaLevel)))
                    let shade = UInt8(max(185, min(250, Int((206.0 + depth * 38.0).rounded()))))
                    rgba[off] = shade
                    rgba[off + 1] = shade
                    rgba[off + 2] = UInt8(min(255, Int(shade) + 4))
                    rgba[off + 3] = 255
                    continue
                }
                let eL = Float(elevations[row + xm])
                let eR = Float(elevations[row + xp])
                let eU = Float(elevations[ym * width + x])
                let eD = Float(elevations[yp * width + x])
                let dzdx = (eR - eL) * 0.5 * style.exaggeration * 0.08
                let dzdy = (eD - eU) * 0.5 * style.exaggeration * 0.08
                let invN = 1.0 / (dzdx * dzdx + dzdy * dzdy + 1.0).squareRoot()
                let dotL = max(0, (-dzdx * lx - dzdy * ly + lz) * invN)
                var lum = style.ambient + (1.0 - style.ambient) * (dotL * 1.25)
                if style.showContours {
                    let band = (e / interval).rounded(.down)
                    let bandR = (eR / interval).rounded(.down)
                    let bandD = (eD / interval).rounded(.down)
                    if band != bandR || band != bandD {
                        lum *= (1.0 - max(0, min(0.6, style.contourStrength)))
                    }
                }
                // 暖宣纸微色调（受光偏暖米白，背光偏温润松烟褐）
                let r = max(0.35, min(1.08, lum * 1.015))
                let g = max(0.35, min(1.06, lum * 0.998))
                let b = max(0.35, min(1.04, lum * 0.968))
                rgba[off] = UInt8(max(0, min(255, Int((r * 238.0).rounded()))))
                rgba[off + 1] = UInt8(max(0, min(255, Int((g * 236.0).rounded()))))
                rgba[off + 2] = UInt8(max(0, min(255, Int((b * 232.0).rounded()))))
                rgba[off + 3] = 255
            }
        }
        return rgba
    }
}
