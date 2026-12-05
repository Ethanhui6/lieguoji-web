import XCTest
import Foundation
@testable import LieguojiCore

final class V380StageDGISCompilerTests: XCTestCase {
    func testPureSwiftSHA256MatchesNISTVectors() {
        let empty = GISPackLoader.hexString(GISPackLoader.sha256Bytes([]))
        XCTAssertEqual(empty, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")

        let abc = GISPackLoader.hexString(GISPackLoader.sha256Bytes(Array("abc".utf8)))
        XCTAssertEqual(abc, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let twoBlock = Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
        let twoBlockHex = GISPackLoader.hexString(GISPackLoader.sha256Bytes(twoBlock))
        XCTAssertEqual(twoBlockHex, "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testCrossLanguageParityWithNodeGISCompilerLGG2() throws {
        // 由 `asset-pipeline/gis-compiler.mjs` 实测产出的 LGG2 二进制样本（Node.js 24 编码）
        let nodeB64 = "TEdHMgIAAAAEAAAAAQAAAAEAAAABAAAABWNoaW5hAAAAAABAUkAAAAAAAABhQAAAAAAAgDFAAAAAAAAAS0CamZmZmZmZPww3UA4KdjM4X3Bhcml0eQVjaGluYQIAAQD/AAH/AHjSAAbljZfkuqwAAABSuB6F67FdQIXrUbgeBUBADXRhaXdhbl9zdHJhaXQFY2hpbmEM5Y+w5rm+5rW35bOhMzMzMzPTXUBmZmZmZmY5QDMzMzMzI15AMzMzMzMzOEAAADRDA6D3pwZiiwYRCp1T6TH//J8k3tTbMMhpw42qhxstlDay"
        let nodeData = try XCTUnwrap(Data(base64Encoded: nodeB64))

        let pack = try GISPackLoader.parse(nodeData)
        XCTAssertEqual(pack.version, 2)
        XCTAssertEqual(pack.cellCount, 4)
        XCTAssertEqual(pack.sha256Hex, "a0f7a706628b06110a9d53e931fffc9f24ded4db30c869c38daa871b2d9436b2")

        XCTAssertEqual(pack.basemaps.count, 1)
        XCTAssertEqual(pack.basemaps[0].name, "china")
        XCTAssertEqual(pack.basemaps[0].heights, [12, 55, 80, 14])
        XCTAssertEqual(pack.basemaps[0].lonMin, 73.0, accuracy: 1e-9)
        XCTAssertEqual(pack.basemaps[0].latMax, 54.0, accuracy: 1e-9)

        XCTAssertEqual(pack.scenarios.count, 1)
        XCTAssertEqual(pack.scenarios[0].id, "v38_parity")
        XCTAssertEqual(pack.scenarios[0].nationCount, 2)
        XCTAssertEqual(pack.scenarios[0].ownerMask, [-1, 0, 1, -1])
        XCTAssertEqual(pack.scenarios[0].popDensity, [0, 120, 210, 0])
        XCTAssertEqual(pack.scenarios[0].anchors.count, 1)
        XCTAssertEqual(pack.scenarios[0].anchors[0].name, "南京")
        XCTAssertEqual(pack.scenarios[0].anchors[0].role, .capital)
        XCTAssertEqual(pack.scenarios[0].anchors[0].lon, 118.78, accuracy: 1e-9)
        XCTAssertEqual(pack.scenarios[0].anchors[0].lat, 32.04, accuracy: 1e-9)

        XCTAssertEqual(pack.straits.count, 1)
        XCTAssertEqual(pack.straits[0].id, "taiwan_strait")
        XCTAssertEqual(pack.straits[0].name, "台湾海峡")
        XCTAssertEqual(pack.straits[0].maxWidthKm, 180.0, accuracy: 1e-4)
        XCTAssertTrue(pack.straits[0].navalBlockadeSensitive)
        XCTAssertTrue(pack.straits[0].narrowBridgeable)

        // Swift 侧重编码必须与 Node.js 离线编译器产物逐字节一致
        let reencoded = GISPackLoader.encode(pack)
        XCTAssertEqual(reencoded, nodeData)
    }

    func testRejectsCorruptedTruncatedAndBadMagicLGG2() throws {
        let pack = GISPackLoader.LGG2Pack(
            cellCount: 4,
            basemaps: [],
            scenarios: [],
            straits: Array(GISPackLoader.canonicalStraits.prefix(2))
        )
        let valid = GISPackLoader.encode(pack)
        XCTAssertEqual(try GISPackLoader.parse(valid).straits.count, 2)

        // 1. 截断拒绝
        XCTAssertThrowsError(try GISPackLoader.parse(valid.prefix(20))) { err in
            XCTAssertEqual(err as? GISPackLoader.ParseError, .truncated)
        }

        // 2. 错误魔数拒绝
        var badMagic = valid
        badMagic[0] = 0x58
        XCTAssertThrowsError(try GISPackLoader.parse(badMagic)) { err in
            XCTAssertEqual(err as? GISPackLoader.ParseError, .badMagic)
        }

        // 3. 篡改任意 1 bit 必须触发 SHA-256 完整性校验失败
        var tampered = valid
        tampered[28] ^= 0x01
        XCTAssertThrowsError(try GISPackLoader.parse(tampered)) { err in
            XCTAssertEqual(err as? GISPackLoader.ParseError, .checksumMismatch)
        }

        // 4. 不支持的格式版本拒绝
        let badVerPack = GISPackLoader.LGG2Pack(version: 99, cellCount: 4, basemaps: [], scenarios: [], straits: [])
        let badVerData = GISPackLoader.encode(badVerPack)
        XCTAssertThrowsError(try GISPackLoader.parse(badVerData)) { err in
            XCTAssertEqual(err as? GISPackLoader.ParseError, .unsupportedVersion(99))
        }
    }

    func testHistoricalBasemapsLoadsMultiResolutionLGG2AndStraits() throws {
        HistoricalBasemaps.ensureAtlasLoaded()
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lgj-v38-lgg2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let packLow = GISPackLoader.LGG2Pack(
            cellCount: 8,
            basemaps: [
                .init(name: "custom", lonMin: 0, lonMax: 100, latMin: 0, latMax: 100, pad: 0.03, heights: [10, 40, 50, 60, 12, 70, 80, 90]),
            ],
            scenarios: [
                .init(
                    id: "v38_d1_multi_res",
                    region: "custom",
                    nationCount: 2,
                    ownerMask: [-1, 0, 0, 0, -1, 1, 1, 1],
                    popDensity: [0, 80, 90, 100, 0, 110, 120, 130],
                    anchors: [
                        .init(name: "东海要塞", nationIndex: 0, role: .chokepoint, lon: 120.0, lat: 24.5),
                    ]
                ),
            ],
            straits: GISPackLoader.canonicalStraits
        )
        let packHigh = GISPackLoader.LGG2Pack(
            cellCount: 12,
            basemaps: [
                .init(name: "custom", lonMin: 0, lonMax: 100, latMin: 0, latMax: 100, pad: 0.03, heights: [10, 45, 55, 65, 75, 12, 14, 70, 80, 85, 90, 95]),
            ],
            scenarios: [
                .init(
                    id: "v38_d1_multi_res",
                    region: "custom",
                    nationCount: 2,
                    ownerMask: [-1, 0, 0, 0, 0, -1, -1, 1, 1, 1, 1, 1],
                    popDensity: [0, 80, 85, 90, 95, 0, 0, 105, 110, 115, 120, 125],
                    anchors: [
                        .init(name: "东海要塞", nationIndex: 0, role: .chokepoint, lon: 120.0, lat: 24.5),
                        .init(name: "海峡军港", nationIndex: 1, role: .port, lon: 121.5, lat: 25.0),
                    ]
                ),
            ],
            straits: GISPackLoader.canonicalStraits
        )

        try GISPackLoader.encode(packLow).write(to: tmpDir.appendingPathComponent("01_low.lgg2"))
        try GISPackLoader.encode(packHigh).write(to: tmpDir.appendingPathComponent("02_high.lgg2"))
        HistoricalBasemaps.loadAtlasDirectory(tmpDir)

        let lowGIS = HistoricalBasemaps.bakedScenarioGIS(id: "v38_d1_multi_res", expectedCount: 8)
        let highGIS = HistoricalBasemaps.bakedScenarioGIS(id: "v38_d1_multi_res", expectedCount: 12)
        XCTAssertEqual(lowGIS?.ownerMask.count, 8)
        XCTAssertEqual(highGIS?.ownerMask.count, 12)
        XCTAssertEqual(HistoricalBasemaps.bakedHeights(region: .custom, expectedCount: 8)?.count, 8)
        XCTAssertEqual(HistoricalBasemaps.bakedHeights(region: .custom, expectedCount: 12)?.count, 12)

        let anchors = HistoricalBasemaps.scenarioAnchors(id: "v38_d1_multi_res")
        XCTAssertEqual(anchors.count, 2)
        XCTAssertEqual(anchors[1].role, .port)

        let chinaStraits = HistoricalBasemaps.straitCorridors(region: .china)
        XCTAssertTrue(chinaStraits.contains(where: { $0.id == "taiwan_strait" && $0.navalBlockadeSensitive }))
        let europeStraits = HistoricalBasemaps.straitCorridors(region: .europe)
        XCTAssertTrue(europeStraits.contains(where: { $0.id == "english_channel" }))
    }
}
