// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "nailgun",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "nailgun", targets: ["Nailgun"]),
    .executable(name: "minigun", targets: ["Minigun"]),
  ],
  dependencies: [
    .package(url: "https://github.com/jpsim/Yams.git", exact: "5.1.3")
  ],
  targets: [
    .target(name: "MinigunCore", dependencies: ["Yams"]),
    .target(name: "NailgunCore", dependencies: ["MinigunCore", "Yams"]),
    .executableTarget(name: "Minigun", dependencies: ["MinigunCore"]),
    .executableTarget(
      name: "Nailgun", dependencies: ["MinigunCore", "NailgunCore"],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "MinigunCoreTests", dependencies: ["MinigunCore", "Yams"]),
    .testTarget(name: "NailgunCoreTests", dependencies: ["NailgunCore", "Yams"]),
  ]
)
