// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "LieguojiCore",
    // The app targets iOS 17; the simulation uses Swift actors. Linux ignores platforms.
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "LieguojiCore", targets: ["LieguojiCore"]),
        .executable(name: "LieguojiServer", targets: ["LieguojiServer"]),
        .executable(name: "LieguojiBench", targets: ["LieguojiBench"]),
    ],
    targets: [
        .target(
            name: "LieguojiCore",
            resources: [
                .copy("Resources/ContentPacks"),
            ]
        ),
        // 远程计算: the simulation on a computer, the phone only draws (built for Windows by CI).
        .executableTarget(name: "LieguojiServer", dependencies: ["LieguojiCore"]),
        // 离线确定性性能基准 CLI（M1-01）：分段量化 ms/day 与各子系统耗时占比。
        .executableTarget(name: "LieguojiBench", dependencies: ["LieguojiCore"]),
        .testTarget(name: "LieguojiCoreTests", dependencies: ["LieguojiCore"]),
    ]
)
