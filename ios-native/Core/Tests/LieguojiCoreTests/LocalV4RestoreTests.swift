import Foundation
import XCTest
@testable import LieguojiCore

final class LocalV4RestoreTests: XCTestCase {
    func testDamagedEmbeddedFlagCannotFallBackToAnotherMap() throws {
        let header = SaveFormatV4.SaveHeader(worldId: "a", title: "A", dateText: "1", staticsHash: "ab",
                                             day: 1, nationCount: 1, provinceCount: 1, armyCount: 0, fleetCount: 0,
                                             topologyRevision: nil)
        let run = Data("run".utf8)
        let full = try SaveFormatV4.encode(header: header, dynamicPayload: run, staticsPayload: Data("map".utf8))
        var badFlag = full
        badFlag[5] &= ~UInt8(0x02)
        var badSize = full
        badSize.replaceSubrange(34..<38, with: [UInt8](repeating: 0, count: 4))
        for broken in [badFlag, badSize] {
            XCTAssertThrowsError(try SaveFormatV4.decode(broken)) { error in
                XCTAssertEqual(error as? SaveFormatV4.FormatError, .corruptHeader)
            }
        }
        let old = try SaveFormatV4.encode(header: header, dynamicPayload: run)
        let read = try SaveFormatV4.decode((Data([0]) + old).dropFirst())
        XCTAssertEqual(read.dynamicPayload, run)
        XCTAssertNil(read.staticsPayload)
        XCTAssertNil(read.header.topologyRevision)
    }

    func testReopenedMapWinsOverOldCacheAndKeepsExternalBytes() throws {
        let enabled = UnitKinds.enabled
        let climate = (Climate.precipitationInput, Climate.temperatureOffset, Climate.north, Climate.south)
        defer {
            Session.uninstall()
            UnitKinds.enabled = enabled
            (Climate.precipitationInput, Climate.temperatureOffset, Climate.north, Climate.south) = climate
        }
        let inputs = try NativeCreationTests.inputs()
        var options = NativeCreation.Options(seed: "587420", template: "continents", count: 8, cityCount: 80)
        options.organicBorders = true
        options.realisticGeography = true
        let built = try NativeCreation.generate(options, inputs: inputs, worldId: "v4-world", runId: "v4-run",
                                                 deferStaticsEncoding: true)
        let original = try NativeEngine(created: built)
        let inc = try original.saveV4(isAutosave: true, embedStatics: false)
        let decoded = try SaveFormatV4.decode(inc.archive)
        var raw = try XCTUnwrap(inc.externalStaticsBlob)
        // A valid historical serializer can use different JSON whitespace.
        // Make an equivalent map whose original byte representation matters
        // to the external file's checksum and exact-content check.
        func length(_ offset: Int) -> Int {
            raw.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
        }
        let rest = 9 + length(5)
        var newSize = UInt32(length(rest) + 1).littleEndian
        withUnsafeBytes(of: &newSize) { raw.replaceSubrange(rest..<(rest + 4), with: $0) }
        raw.insert(0x20, at: rest + 4)
        let loaded = try NativeEngine(world: inc.archive, requirePlayableMap: true, staticsResolver: { _ in raw })
        XCTAssertEqual(loaded.computeStaticsHash, inc.staticsHash)
        XCTAssertEqual(loaded.run.world.day.asInt, decoded.header.day)
        let snapshot = try XCTUnwrap(loaded.captureV4SaveSnapshot(isAutosave: true, embedStatics: false))
        XCTAssertEqual(snapshot.rawStaticsForDiskOrEmbed, raw)
        XCTAssertEqual(loaded.captureCompactSaveSnapshot()?.rawStatics, raw)
        XCTAssertNil(loaded.captureV4SaveSnapshot(embedStatics: false, staticsAlreadyOnDisk: true)?.rawStaticsForDiskOrEmbed)
        XCTAssertThrowsError(try NativeEngine(world: inc.archive, requirePlayableMap: true))

        let full = try SaveFormatV4.encode(header: decoded.header, dynamicPayload: decoded.dynamicPayload,
                                           staticsPayload: raw)
        let stale = NativeEngine.DecodedStatics(graph: try XCTUnwrap(built.travelGraph),
                                                statics: JS.object(), labelGrid: nil)
        let reopened = try NativeEngine(world: full, requirePlayableMap: true, decodedStaticsResolver: { _ in
            XCTFail("A complete save must use its own verified map")
            return stale
        })
        let expected = try XCTUnwrap(built.directWorldMap)
        XCTAssertEqual(reopened.directMap?.province, expected.province)
        XCTAssertEqual(reopened.directMap?.elevation, expected.elevation)
        XCTAssertEqual(reopened.captureV4SaveSnapshot(embedStatics: false)?.rawStaticsForDiskOrEmbed, raw)
        _ = try reopened.reclimate(inputs, precipitation: 160, temperatureOffset: 4, north: 0.85, south: -0.85)
        let changed = try XCTUnwrap(reopened.captureV4SaveSnapshot(embedStatics: false))
        XCTAssertNotEqual(changed.header.staticsHash, inc.staticsHash)
        XCTAssertNotEqual(changed.rawStaticsForDiskOrEmbed, raw)
    }
}
