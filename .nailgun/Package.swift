// swift-tools-version:6.1
import PackageDescription

var products: [Product] = [
  .executable(name: "nailgun-core", targets: ["NailgunCoreCLI"]),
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
    .target(name: "NailgunFoundation", dependencies: ["MeshCore", "Yams"] + sqlite),
    .executableTarget(name: "NailgunCoreCLI", dependencies: ["NailgunFoundation"]),
    .testTarget(name: "MeshCoreTests", dependencies: ["MeshCore"]),
    .testTarget(name: "NailgunFoundationTests", dependencies: ["NailgunFoundation", "Yams"]),
  ]

/// A target of the nailgun app, over `NailgunFoundation` and `NailgunCore`, in the Swift 5 language mode.
func nailgunTarget(_ name: String, _ dependencies: [Target.Dependency] = []) -> Target {
  return .target(
    name: name, dependencies: ["NailgunFoundation", "NailgunCore", "Yams"] + dependencies,
    swiftSettings: [.swiftLanguageMode(.v5)])
}

// nailgun needs AppKit and CoreGraphics: only `nailgun-core` builds elsewhere, e.g. on a Linux box.
#if os(macOS)
  products.append(.executable(name: "nailgun", targets: ["Nailgun"]))
  // Parakeet speech recognition for dictation, with NeMo text normalization for `dictation.numbers`, without its
  // text-to-speech and diarization.
  dependencies.append(
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: ["NemoTextProcessing"]))
  targets += [
    .target(name: "NailgunCore", dependencies: ["NailgunFoundation", "Yams"]),
    // What the modules share (`Module`, `Automation`, `Picker`, ...), and the modules by feature over it: a release
    // build compiles a changed target whole, so a change in a module compiles its feature alone.
    nailgunTarget("NailgunKit"),
    nailgunTarget("NailgunAudio", ["NailgunKit"]),
    nailgunTarget(
      "NailgunDictation", ["NailgunKit", "NailgunAudio", .product(name: "FluidAudio", package: "FluidAudio")]),
    nailgunTarget("NailgunHerdr", ["NailgunKit"]),
    nailgunTarget("NailgunReminders", ["NailgunKit"]),
    nailgunTarget("NailgunSpaces", ["NailgunKit", "NailgunHerdr", "NailgunReminders"]),
    nailgunTarget("NailgunApps", ["NailgunKit", "NailgunReminders"]),
    .executableTarget(
      name: "Nailgun",
      dependencies: [
        "NailgunFoundation", "NailgunCore", "NailgunKit", "NailgunAudio", "NailgunDictation", "NailgunHerdr",
        "NailgunReminders", "NailgunSpaces", "NailgunApps", .product(name: "FluidAudio", package: "FluidAudio"),
      ],
      swiftSettings: [
        .swiftLanguageMode(.v5),
        // The values of its App Intents, which `scripts/nailgun-app` turns into `Metadata.appintents`, as Xcode does.
        .unsafeFlags([
          "-emit-const-values", "-Xfrontend", "-const-gather-protocols-file", "-Xfrontend",
          "\(Context.packageDirectory)/App/AppIntentsProtocols.json",
        ]),
      ],
      // The linker's inputs, which tell `appintentsmetadataprocessor` that it links AppIntents.
      linkerSettings: [
        .unsafeFlags([
          "-Xlinker", "-dependency_info", "-Xlinker", "\(Context.packageDirectory)/.build/nailgun-dependency-info.dat",
        ])
      ]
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
