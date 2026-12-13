import Foundation
import LieguojiCore

/// Compile with App/PalaceVisit.swift and LieguojiCore. Optionally pass full
/// LGC4 snapshots to verify the same metadata path against real archives.
@main enum PalaceVisitProbe {
    static func check(_ data: Data, _ visit: PalaceVisit) throws {
        let before = try SaveFormatV4.decode(data)
        let updated = PalaceVisit.attached(visit, to: data)
        let after = try SaveFormatV4.decode(updated)
        precondition(PalaceVisit.embedded(in: updated) == visit)
        precondition(after.header == before.header && after.thumbnail == before.thumbnail)
        precondition(after.dynamicPayload == before.dynamicPayload && after.staticsPayload == before.staticsPayload)
        precondition(PalaceVisit.attached(visit, to: updated) == updated)
        precondition(updated.count - data.count < 1500)
    }
    static func main() throws {
        let position = MapCamera(centerX: 326.48, centerY: 416.81, scale: 31.25)
            .oriented(heading: -1.634, pitch: MapCamera.tabletopPitch(at: 31.25))
        let visit = PalaceVisit(camera: position, subject: .army, target: "force-19")
        let copy = try JSONDecoder().decode(PalaceVisit.self, from: JSONEncoder().encode(visit))
        let recovered = copy.camera(width: 1600, height: 900)!
        precondition(copy == visit && recovered.centerX == position.centerX && recovered.centerY == position.centerY)
        precondition(recovered.scale == position.scale && abs(recovered.heading-position.heading) < 0.000001)
        precondition(recovered.pitch == position.pitch && copy.camera(width: 10, height: 10) == nil)
        let huge = PalaceVisit(camera: position, subject: .fleet, target: String(repeating: "军", count: 80))
        precondition(huge.target == nil && huge.subject == nil)
        precondition(PalaceVisit.uniqueIndex("f2", in: ["f1","f2"], key: { $0 }) == 1)
        precondition(PalaceVisit.uniqueIndex("f2", in: ["f2","f1"], key: { $0 }) == 0)
        precondition(PalaceVisit.uniqueIndex("f2", in: ["f2","f2"], key: { $0 }) == nil)
        precondition(PalaceVisit.uniqueIndex("f2", in: ["f1","f3"], key: { $0 }) == nil)
        func bytes(_ saved: Int64, _ thumb: Data? = nil, _ payload: String = "day-34") throws -> Data {
            let head = SaveFormatV4.SaveHeader(worldId: "world-A", title: "海岸", dateText: "34", staticsHash: "A01",
                                               day: 34, nationCount: 3, provinceCount: 6, armyCount: 2,
                                               fleetCount: 1, savedAtUnixMs: saved)
            return try SaveFormatV4.encode(header: head, dynamicPayload: Data(payload.utf8),
                                           staticsPayload: Data("statics".utf8), thumbnail: thumb)
        }
        let a = try bytes(1)
        let b = try bytes(3, Data("thumbnail".utf8))
        let c = try bytes(3, nil, "changed")
        try check(a, visit)
        try check(b, visit)
        func identity(_ data: Data) -> Data {
            let wrapped = PalaceVisit.attached(visit, to: data)
            let (head, offset) = PalaceVisit.identityPieces(wrapped)
            return head + wrapped[offset...]
        }
        precondition(identity(a) == identity(b))
        precondition(identity(a) != identity(c))
        precondition(PalaceVisit.embedded(in: a) == nil)
        for data in [Data(), Data("LGC2".utf8), Data(a.dropLast()), Data("{}".utf8)] {
            precondition(PalaceVisit.attached(visit, to: data) == data && PalaceVisit.embedded(in: data) == nil)
        }
        for path in CommandLine.arguments.dropFirst() {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            if SaveFormatV4.isLGC4(data) {
                try check(data, visit)
                print("LGC4", data.count, "body and metadata verified")
            } else {
                precondition(PalaceVisit.attached(visit, to:data) == data)
                print("legacy archive untouched", data.count)
            }
        }
        precondition(PalaceRecovery.opening.busy && PalaceRecovery.validating.busy)
        precondition(!PalaceRecovery.failed.busy && !PalaceRecovery.interrupted.busy && !PalaceRecovery.opened.busy)
        print("PASS view pose, ID resolution, legacy/invalid data, V4 body and thumbnail, retry identity and recovery stages")
    }
}
