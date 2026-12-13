import Foundation

/// Offline input for bake.py. Never ship the full floating-point meshes in the IPA.
@main enum Export {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1],isDirectory:true)
        for i in Array(0...15) + [60,61,62] {
            let v = SettlementArt.mesh(i,detail:true)
            try v.withUnsafeBytes { try Data($0).write(to:root.appendingPathComponent("\(i).mesh")) }
        }
    }
}
