// swift-tools-version:6.1
import PackageDescription

var products: [Product] = [.executable(name: "minigun", targets: ["Minigun"])]
var dependencies: [Package.Dependency] = [
  .package(url: "https://github.com/jpsim/Yams.git", exact: "5.1.3")
]
var targets: [Target] = [
  .target(name: "MinigunCore", dependencies: ["Yams"]),
  .executableTarget(name: "Minigun", dependencies: ["MinigunCore"]),
  .testTarget(name: "MinigunCoreTests", dependencies: ["MinigunCore", "Yams"]),
]

// nailgun needs AppKit and CoreGraphics: only `minigun` builds elsewhere, e.g. on a Linux box.
#if os(macOS)
  products.append(.executable(name: "nailgun", targets: ["Nailgun"]))
  // Parakeet speech recognition for dictation, with NeMo text normalization for `dictation.numbers`, without its
  // text-to-speech and diarization.
  dependencies.append(
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: ["NemoTextProcessing"]))
  targets += [
    .target(name: "NailgunCore", dependencies: ["MinigunCore", "Yams"]),
    .executableTarget(
      name: "Nailgun",
      dependencies: ["MinigunCore", "NailgunCore", .product(name: "FluidAudio", package: "FluidAudio")],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "NailgunCoreTests", dependencies: ["NailgunCore", "Yams"]),
  ]
#endif

let package = Package(
  name: "nailgun",
  platforms: [.macOS(.v14)],
  products: products,
  dependencies: dependencies,
  targets: targets
)
