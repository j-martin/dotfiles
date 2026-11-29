// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "nailgun",
  platforms: [.macOS(.v14)],
  products: [
    .executable(name: "nailgun", targets: ["Nailgun"])
  ],
  dependencies: [
    .package(url: "https://github.com/jpsim/Yams.git", exact: "5.1.3")
  ],
  targets: [
    .target(name: "NailgunCore", dependencies: ["Yams"]),
    .executableTarget(
      name: "Nailgun", dependencies: ["NailgunCore"],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "NailgunCoreTests", dependencies: ["NailgunCore", "Yams"]),
  ]
)
