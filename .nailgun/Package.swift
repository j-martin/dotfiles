// swift-tools-version:6.1
import PackageDescription

var products: [Product] = [
  .executable(name: "stapler", targets: ["Stapler"]),
  // The mesh protocol and its routing, Foundation only, for the iOS app (`Mobile`) too.
  .library(name: "MeshCore", targets: ["MeshCore"]),
]
var dependencies: [Package.Dependency] = [
  .package(url: "https://github.com/jpsim/Yams.git", exact: "5.1.3")
]
// macOS has SQLite as the `SQLite3` module; elsewhere it is the system's libsqlite3 (`libsqlite3-dev`).
#if os(macOS)
  let sqlite: [Target.Dependency] = []
  let sqliteTargets: [Target] = []
#else
  let sqlite: [Target.Dependency] = ["CSQLite"]
  let sqliteTargets: [Target] = [
    .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])])
  ]
#endif
var targets: [Target] =
  sqliteTargets + [
    .target(name: "MeshCore"),
    .target(name: "StaplerCore", dependencies: ["MeshCore", "Yams"] + sqlite),
    .executableTarget(name: "Stapler", dependencies: ["StaplerCore"]),
    .testTarget(name: "MeshCoreTests", dependencies: ["MeshCore"]),
    .testTarget(name: "StaplerCoreTests", dependencies: ["StaplerCore", "Yams"]),
  ]

// nailgun needs AppKit and CoreGraphics: only `stapler` builds elsewhere, e.g. on a Linux box.
#if os(macOS)
  products.append(.executable(name: "nailgun", targets: ["Nailgun"]))
  // Parakeet speech recognition for dictation, with NeMo text normalization for `dictation.numbers`, without its
  // text-to-speech and diarization.
  dependencies.append(
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: ["NemoTextProcessing"]))
  targets += [
    .target(name: "NailgunCore", dependencies: ["StaplerCore", "Yams"]),
    // What the modules share (`Module`, `Automation`, `Picker`, ...), so that a change in a module compiles it alone.
    .target(
      name: "NailgunKit", dependencies: ["StaplerCore", "NailgunCore", "Yams"],
      swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(
      name: "Nailgun",
      dependencies: [
        "StaplerCore", "NailgunCore", "NailgunKit", .product(name: "FluidAudio", package: "FluidAudio"),
      ],
      swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(name: "NailgunCoreTests", dependencies: ["NailgunCore", "Yams"]),
  ]
#endif

let package = Package(
  name: "nailgun",
  platforms: [.macOS(.v14), .iOS("26.0")],
  products: products,
  dependencies: dependencies,
  targets: targets
)
