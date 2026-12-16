import Foundation

private struct SnapA: Decodable, Sendable {
    let v: String; let id: UUID
    private enum CodingKeys: String, CodingKey { case v }
    init(from d: Decoder) throws { v = try d.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .v); id = UUID() }
}
private struct SnapB: Decodable, Sendable {
    let v: String; let id: UUID
    private enum CodingKeys: String, CodingKey { case v }
    init(from d: Decoder) throws { v = try d.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .v); id = UUID() }
}
private func payload(_ value: String) -> Data { Data("{\"v\":\"\(value)\"}".utf8) }

@main
enum PanelSnapshots674Probe {
    static func main() async {
        let cache = PanelSnapshots()
        let d1 = payload("a")
        let a1 = await cache.read(SnapA.self, data: d1)
        let a2 = await cache.read(SnapA.self, data: payload("a"))
        precondition(a1 != nil && a1?.v == "a" && a1?.id == a2?.id)
        let a3 = await cache.read(SnapA.self, data: payload("b"))
        precondition(a3 != nil && a3?.v == "b" && a3?.id != a1?.id)
        let b1 = await cache.read(SnapB.self, data: d1)
        let b2 = await cache.read(SnapB.self, data: d1)
        let a1Hit = await cache.read(SnapA.self, data: d1)
        precondition(b1 != nil && b1?.v == "a" && b1?.id != a1?.id && b2?.id == b1?.id && a1Hit?.id == a1?.id)
        let bad1 = await cache.read(SnapA.self, data: Data("not-json".utf8))
        let bad2 = await cache.read(SnapA.self, data: Data("{}".utf8))
        precondition(bad1 == nil && bad2 == nil)
        let cap = PanelSnapshots()
        var ids: [UUID] = []
        for i in 0..<12 {
            let r = await cap.read(SnapA.self, data: payload("k\(i)"))
            precondition(r != nil); ids.append(r!.id)
        }
        let k1Hit = await cap.read(SnapA.self, data: payload("k1"))
        let k12 = await cap.read(SnapA.self, data: payload("k12"))
        let k12Hit = await cap.read(SnapA.self, data: payload("k12"))
        let k0Miss = await cap.read(SnapA.self, data: payload("k0"))
        precondition(k1Hit?.id == ids[1] && k12 != nil && k12Hit?.id == k12?.id && k0Miss != nil && k0Miss?.id != ids[0])
        let big = payload(String(repeating: "x", count: 256 * 1024))
        let big1 = await cache.read(SnapA.self, data: big)
        let big2 = await cache.read(SnapA.self, data: big)
        let a1Still = await cache.read(SnapA.self, data: d1)
        precondition(big.count > 256 * 1024 && big1 != nil && big2 != nil && big1?.id != big2?.id && a1Still?.id == a1?.id)
        let fresh = PanelSnapshots()
        let f1 = await fresh.read(SnapA.self, data: d1)
        precondition(f1 != nil && f1?.v == "a" && f1?.id != a1?.id)
        print("PanelSnapshots674Probe OK")
    }
}
