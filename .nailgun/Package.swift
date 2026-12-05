// swift-tools-version:6.0
import PackageDescription

var products: [Product] = [.executable(name: "minigun", targets: ["Minigun"])]
var targets: [Target] = [
  .target(name: "MinigunCore", dependencies: ["Yams"]),
  .executableTarget(name: "Minigun", dependencies: ["MinigunCore"]),
  .testTarget(name: "MinigunCoreTests", dependencies: ["MinigunCore", "Yams"]),
]

// nailgun needs AppKit and CoreGraphics: only `minigun` builds elsewhere, e.g. on a Linux box.
#if os(macOS)
  products.append(.executable(name: "nailgun", targets: ["Nailgun"]))
  targets += [
    .target(name: "NailgunCore", dependencies: ["MinigunCore", "Yams"]),
    .executableTarget(
      name: "Nailgun", dependencies: ["MinigunCore", "NailgunCore"],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "NailgunCoreTests", dependencies: ["NailgunCore", "Yams"]),
  ]
#endif

let package = Package(
  name: "nailgun",
  platforms: [.macOS(.v14)],
  products: products,
  dependencies: [
    .package(url: "https://github.com/jpsim/Yams.git", exact: "5.1.3")
  ],
  targets: targets
)
