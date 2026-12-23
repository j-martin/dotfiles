import Foundation

/// The builds of nailgun a `mesh sync` makes (`MeshBinaries`), one at a time on a background queue, as two at once
/// would share the build directory and `Package.resolved`: one started before a machine's sync is ready, or nearly,
/// once the machine needs it; each made once, by build name.
public final class MeshBuilds: @unchecked Sendable {
  private final class Build: @unchecked Sendable {
    let done = DispatchGroup()
    var result: Result<String, Error>?
  }

  private let lock = NSLock()
  private let queue = DispatchQueue(label: "nailgun.mesh.builds", qos: .utility)
  private var builds: [String: Build] = [:]
  private let make: @Sendable (MeshBinaries.Platform) throws -> String

  /// Builds with `make`, `MeshBinaries.buildFile` calling `print` by default.
  public init(
    print: @escaping @Sendable (String) -> Void,
    make: (@Sendable (MeshBinaries.Platform) throws -> String)? = nil
  ) {
    self.make = make ?? { try MeshBinaries.buildFile(for: $0, print: print) }
  }

  /// Starts building for `platform` in the background, unless started already.
  public func start(_ platform: MeshBinaries.Platform) {
    _ = build(platform)
  }

  /// Returns the file of the build for `platform`, waiting for it, started first when it was not; fails when the
  /// build failed, or when it needs a newer glibc than `platform` has.
  public func file(for platform: MeshBinaries.Platform) throws -> String {
    let build = build(platform)
    build.done.wait()
    guard let result = build.result else {
      throw MeshFailure(description: "no build for \(platform.buildName)")
    }
    let path = try result.get()
    try MeshBinaries.checkGlibc(of: path, for: platform)
    return path
  }

  private func build(_ platform: MeshBinaries.Platform) -> Build {
    lock.lock()
    defer { lock.unlock() }
    if let build = builds[platform.buildName] {
      return build
    }
    let build = Build()
    build.done.enter()
    builds[platform.buildName] = build
    queue.async { [make] in
      build.result = Result { try make(platform) }
      build.done.leave()
    }
    return build
  }
}
