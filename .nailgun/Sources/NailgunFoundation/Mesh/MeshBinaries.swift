import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// Precompiled nailgun for `mesh sync`: once the dotfiles are synced, the machine running it builds nailgun once per
/// platform a machine with a rebuild pending needs (`scripts/nailgun-package`), sends it there over the mesh in chunks
/// (`uploadEvent`), and has it installed (`installEvent`) instead of built: a Mac signs the app again with its own
/// identity, so the permissions granted there hold, Linux swaps `nailgun-core` and restarts its mesh service. A machine
/// on another commit, of a platform not built here, or whose install fails rebuilds as before.
public enum MeshBinaries {
  /// Asks a machine whether a rebuild is pending there, and what it runs (`Platform`).
  public static let pendingEvent = "home.pending"
  /// Sends a chunk of a build: its name, the index of the chunk, how many there are, the build's size in bytes, then
  /// the chunk in base64.
  public static let uploadEvent = "home.upload"
  /// Installs the build of that name, uploaded whole.
  public static let installEvent = "home.install"

  /// How each machine handling them describes the events, which the apps do not offer.
  public static let infos = [
    MeshEventInfo(
      event: pendingEvent, summary: "Tells whether a mesh sync left a rebuild pending, and the platform to build for",
      reply: "yes or no, the OS, the architecture, the commit of nailgun, the glibc version on Linux", offered: false),
    MeshEventInfo(
      event: uploadEvent, summary: "Receives a chunk of a build of nailgun made by another machine",
      reply: "ok, else why it failed", offered: false),
    MeshEventInfo(
      event: installEvent, summary: "Installs a build of nailgun received whole, instead of rebuilding it",
      reply: "none once installed without a restart, else why it failed; no reply once the daemon restarts",
      offered: false),
  ]

  /// Bytes of a build in each upload, under a megabyte once in base64.
  static let chunkBytes = 512 * 1024

  /// What a machine runs, to build nailgun for it.
  public struct Platform: Equatable, Sendable {
    /// Whether a mesh sync left a rebuild pending there.
    public var pending: Bool
    /// `macos` or `linux`.
    public var os: String
    /// As `uname -m` prints it, e.g. `arm64`, `x86_64`, `aarch64`.
    public var arch: String
    /// The last dotfiles commit changing nailgun, empty when unknown.
    public var commit: String
    /// The version of glibc on Linux, e.g. `2.39`, the oldest a build may need there.
    public var glibc: String?

    public init(pending: Bool, os: String, arch: String, commit: String, glibc: String? = nil) {
      self.pending = pending
      self.os = os
      self.arch = arch
      self.commit = commit
      self.glibc = glibc
    }

    /// Reads the reply of `pendingEvent`, nil when it is not one.
    public init?(reply: [String]) {
      guard reply.count >= 4, ["yes", "no"].contains(reply[0]) else {
        return nil
      }
      self.init(
        pending: reply[0] == "yes", os: reply[1], arch: reply[2], commit: reply[3],
        glibc: reply.count > 4 && !reply[4].isEmpty ? reply[4] : nil)
    }

    /// The reply of `pendingEvent` telling it.
    public var reply: [String] {
      return [pending ? "yes" : "no", os, arch, commit, glibc ?? ""]
    }

    /// The name of the build for it, at `commit`.
    public var buildName: String {
      return "\(commit.prefix(12))-\(os)-\(arch)" + (os == "macos" ? ".tar.gz" : ".gz")
    }
  }

  /// Returns this machine's platform, a rebuild pending or not.
  public static func here(pending: Bool) -> Platform {
    #if os(Linux)
      let os = "linux"
      let glibc = glibcVersion()
    #else
      let os = "macos"
      let glibc: String? = nil
    #endif
    return Platform(pending: pending, os: os, arch: machine(), commit: nailgunCommit(), glibc: glibc)
  }

  #if os(Linux)
    /// Returns the version of glibc here, e.g. `2.39`, nil when it does not tell.
    static func glibcVersion() -> String? {
      var buffer = [CChar](repeating: 0, count: 64)
      guard confstr(Int32(_CS_GNU_LIBC_VERSION), &buffer, buffer.count) > 0 else {
        return nil
      }
      return String(cString: buffer).split(separator: " ").last.map(String.init)
    }
  #endif

  /// Returns the architecture, as `uname -m` prints it.
  static func machine() -> String {
    var names = utsname()
    uname(&names)
    return withUnsafeBytes(of: &names.machine) { bytes in
      String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
  }

  /// Returns the last dotfiles commit changing nailgun, empty when git cannot tell.
  static func nailgunCommit() -> String {
    let captured = try? Shell.capture(
      "git", ["log", "-1", "--format=%H", "--", ".nailgun"], in: Paths.expand("~"),
      environment: GitSync.homeEnvironment, timeout: 30)
    let commit =
      captured.flatMap { $0.status == 0 ? String(decoding: $0.output, as: UTF8.self) : nil }?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard commit.isEmpty else {
      return commit
    }
    // Without the dotfiles (e.g. a machine put in the mesh by `mesh bootstrap`): the commit of the build installed.
    let installed = Paths.expand("~/\(coreDirectory)/nailgun-core.commit")
    return (try? String(contentsOfFile: installed, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
      ?? ""
  }

  /// Whether `commit` and `other` are the same commit, either possibly cut short (a build's name keeps 12 characters).
  public static func sameCommit(_ commit: String, _ other: String) -> Bool {
    return !commit.isEmpty && !other.isEmpty && (commit.hasPrefix(other) || other.hasPrefix(commit))
  }

  /// What to do for a machine whose reply to `pendingEvent` is `platform`, this one being `here`.
  public enum Plan: Equatable, Sendable {
    /// Nothing: no rebuild is pending there.
    case none
    /// Install the build for it, made here.
    case install
    /// Let it rebuild itself, as a build from here would not do, for this reason.
    case rebuild(String)
  }

  /// Returns what to do for `platform`, this machine being `here`, and Docker available here or not to build for
  /// Linux.
  public static func plan(for platform: Platform, here: Platform, docker: Bool) -> Plan {
    guard platform.pending else {
      return .none
    }
    guard sameCommit(platform.commit, here.commit) else {
      return .rebuild("it is on another commit of nailgun than this machine")
    }
    switch platform.os {
    case "macos":
      guard here.os == "macos", platform.arch == here.arch else {
        return .rebuild("no build for macOS on \(platform.arch) here")
      }
      return .install
    case "linux":
      guard docker else {
        return .rebuild("no Docker here to build for Linux")
      }
      return .install
    default:
      return .rebuild("no build for \(platform.os) here")
    }
  }

  /// Returns the platform to build for ahead of the sync of a machine whose reply to `pendingEvent` is `platform`, this
  /// one being `here`: its own at this machine's commit, when a rebuild is pending there or its nailgun is another
  /// one (its sync is likely to pull this one), and a build from here would do; nil otherwise.
  public static func prebuild(for platform: Platform, here: Platform, docker: Bool) -> Platform? {
    guard platform.pending || !sameCommit(platform.commit, here.commit) else {
      return nil
    }
    var target = platform
    target.pending = true
    target.commit = here.commit
    return plan(for: target, here: here, docker: docker) == .install ? target : nil
  }

  /// Returns whether glibc `version` is at least `minimum`, both like `2.39`.
  public static func glibc(_ version: String, isAtLeast minimum: String) -> Bool {
    let parts = { (text: String) in text.split(separator: ".").map { Int($0) ?? 0 } }
    let (have, need) = (parts(version), parts(minimum))
    for index in 0..<max(have.count, need.count) {
      let (a, b) = (index < have.count ? have[index] : 0, index < need.count ? need[index] : 0)
      if a != b {
        return a > b
      }
    }
    return true
  }

  // MARK: Building

  /// Where the builds made here are kept, by name.
  static var buildDirectory: String { Paths.expand("~/.nailgun/.build/packages") }

  /// Builds nailgun for `platform` here unless built already, calling `print` with what it does; returns its file.
  /// A Linux build that needs a newer glibc than `platform` has fails.
  public static func build(for platform: Platform, print: (String) -> Void) throws -> String {
    let path = try buildFile(for: platform, print: print)
    try checkGlibc(of: path, for: platform)
    return path
  }

  /// Builds nailgun for `platform` here unless built already, calling `print` with what it does; returns its file,
  /// only there once whole: a build cut short leaves no file a later sync would take for one.
  static func buildFile(for platform: Platform, print: (String) -> Void) throws -> String {
    let path = (buildDirectory as NSString).appendingPathComponent(platform.buildName)
    // A build made before its image changed may need a newer glibc than the machine has: made again.
    if FileManager.default.fileExists(atPath: path) {
      do {
        try checkGlibc(of: path, for: platform)
        return path
      } catch {
        try? FileManager.default.removeItem(atPath: path)
      }
    }
    pruneBuilds(keeping: String(platform.commit.prefix(12)))
    print("Building nailgun for \(platform.os) on \(platform.arch) (\(platform.buildName))…\n")
    let partial = path + ".partial"
    let manager = FileManager.default
    try? manager.removeItem(atPath: partial)
    try? manager.removeItem(atPath: partial + ".glibc")
    let arguments = platform.os == "macos" ? ["macos", partial] : ["linux", platform.arch, partial]
    let captured = try Shell.capture(
      Paths.expand("~/.nailgun/scripts/nailgun-package"), arguments, in: Paths.expand("~/.nailgun"),
      timeout: 3600)
    guard captured.status == 0, manager.fileExists(atPath: partial) else {
      let output = String(decoding: captured.errors + captured.output, as: UTF8.self)
      let tail = output.split(separator: "\n").suffix(15).joined(separator: "\n")
      throw MeshFailure(description: "The build for \(platform.os) on \(platform.arch) failed:\n\(tail)")
    }
    if manager.fileExists(atPath: partial + ".glibc") {
      try? manager.removeItem(atPath: path + ".glibc")
      try manager.moveItem(atPath: partial + ".glibc", toPath: path + ".glibc")
    }
    try manager.moveItem(atPath: partial, toPath: path)
    print("Built nailgun for \(platform.os) on \(platform.arch).\n")
    return path
  }

  /// Fails when the Linux build at `path` needs a newer glibc than `platform` has.
  static func checkGlibc(of path: String, for platform: Platform) throws {
    if let have = platform.glibc,
      let need = try? String(contentsOfFile: path + ".glibc", encoding: .utf8).trimmingCharacters(
        in: .whitespacesAndNewlines),
      !glibc(have, isAtLeast: need)
    {
      throw MeshFailure(description: "the Linux build needs glibc \(need) or newer, it has \(have)")
    }
  }

  /// Deletes the builds of another commit than `commit`, its first 12 characters.
  static func pruneBuilds(keeping commit: String, directory: String = buildDirectory) {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    for name in names where !name.hasPrefix(commit + "-") {
      try? FileManager.default.removeItem(atPath: (directory as NSString).appendingPathComponent(name))
    }
  }

  /// Returns the arguments of each `uploadEvent` sending `data` as `name`.
  public static func uploads(of data: Data, name: String) -> [[String]] {
    let total = max((data.count + chunkBytes - 1) / chunkBytes, 1)
    return (0..<total).map { index in
      let start = data.startIndex + index * chunkBytes
      let chunk = data[start..<min(start + chunkBytes, data.endIndex)]
      return [name, String(index), String(total), String(data.count), chunk.base64EncodedString()]
    }
  }

  // MARK: Receiving

  /// Where the builds received are kept.
  public static var uploadDirectory: String { Paths.expand("~/.local/state/nailgun/uploads") }

  /// Appends the chunk the `arguments` of an `uploadEvent` carry to its build in `directory`, the first one starting
  /// it again; the last one checks its size and makes it whole. Throws why it cannot.
  public static func receive(_ arguments: [String], directory: String = uploadDirectory) throws {
    guard arguments.count == 5, let index = Int(arguments[1]), let total = Int(arguments[2]),
      let size = Int(arguments[3]), let chunk = Data(base64Encoded: arguments[4])
    else {
      throw MeshFailure(description: "not an upload: \(arguments.prefix(4).joined(separator: " "))")
    }
    let name = try safeName(arguments[0])
    let manager = FileManager.default
    try manager.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let partial = (directory as NSString).appendingPathComponent(name + ".part")
    if index == 0 {
      manager.createFile(atPath: partial, contents: nil)
    }
    guard let handle = FileHandle(forWritingAtPath: partial) else {
      throw MeshFailure(description: "chunk \(index) of \(name) without its first one")
    }
    defer { try? handle.close() }
    let offset = try handle.seekToEnd()
    guard offset == UInt64(index * chunkBytes) else {
      throw MeshFailure(description: "chunk \(index) of \(name) out of order")
    }
    try handle.write(contentsOf: chunk)
    guard index == total - 1 else {
      return
    }
    let received = try handle.offset()
    guard received == UInt64(size) else {
      throw MeshFailure(description: "\(name) is \(received) bytes, not \(size)")
    }
    let whole = (directory as NSString).appendingPathComponent(name)
    try? manager.removeItem(atPath: whole)
    try manager.moveItem(atPath: partial, toPath: whole)
  }

  /// Returns `name` when it names a file of the upload directory, without any directory.
  static func safeName(_ name: String) throws -> String {
    guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
      throw MeshFailure(description: "not a build name: \(name)")
    }
    return name
  }

  /// Answers `pendingEvent`: whether a rebuild is pending here, and the platform.
  public static func handlePending(_ session: MeshSession) {
    DispatchQueue.global(qos: .utility).async {
      session.reply(here(pending: HomeSync.isRebuildPending()).reply)
    }
  }

  /// Answers `uploadEvent`: `ok` once the chunk is kept, else why not.
  public static func handleUpload(_ session: MeshSession) {
    DispatchQueue.global(qos: .utility).async {
      do {
        try receive(session.arguments)
        session.reply(["ok"])
      } catch {
        session.reply(["\(error)"])
      }
    }
  }

  /// Answers `installEvent`: installs the build named, then restarts nailgun, its log shown on the machine that asked
  /// until the restart ends the session without a reply; else replies why it failed, the rebuild left pending.
  public static func handleInstall(_ session: MeshSession) {
    DispatchQueue.global(qos: .utility).async {
      do {
        let name = try safeName(session.arguments.first ?? "")
        let path = (uploadDirectory as NSString).appendingPathComponent(name)
        let install = try startInstall(path)
        try HomeSync.setRebuildPending(false)
        session.print("Installing the build of nailgun received (\(install.log)), then restarting it\n")
        let status = install.follow { session.print($0) }
        if status != 0 {
          try? HomeSync.setRebuildPending(true)
        }
        session.reply([status == 0 ? "none" : "the install failed with \(status): see \(install.log)"])
      } catch {
        session.reply(["\(error)"])
      }
    }
  }

  /// Installs the build at `path` in the background: on a Mac, `nailgun-core`, then the app through `nailgun-app
  /// install`, restarting the daemon; on Linux, `nailgun-core`, checked to run, then its mesh service restarted.
  static func startInstall(_ path: String) throws -> HomeSync.Rebuild {
    #if os(Linux)
      let log = Paths.expand("~/.local/state/nailgun-core/install.log")
      let script = installScript(build: path, linux: true, app: true)
    #else
      let log = Paths.expand("~/Library/Logs/nailgun/install.log")
      let script = installScript(build: path, linux: false, app: true)
    #endif
    guard FileManager.default.fileExists(atPath: path) else {
      throw MeshFailure(description: "no build received as \((path as NSString).lastPathComponent)")
    }
    return HomeSync.Rebuild(process: try HomeSync.detach("sh", ["-c", script], log: log), log: log)
  }

  /// Where a build installs `nailgun-core`, under the home directory, `~/bin/nailgun-core` linking to it.
  static let coreDirectory = ".local/share/nailgun/bin"

  /// Returns the `sh` script installing the build at `build`, relative to the home directory of the machine running
  /// it or absolute: on Linux, the gzipped `nailgun-core`, checked to run, then its mesh service restarted if it runs;
  /// on a Mac, the `nailgun-core` of the archive, then, with `app`, its app through `nailgun-app install`, which needs
  /// the dotfiles there.
  public static func installScript(build: String, linux: Bool, app: Bool) -> String {
    let build = build.hasPrefix("/") ? Shell.quote(build) : "\"$HOME\"/" + Shell.quote(build)
    let bin = "\"$HOME\"/" + coreDirectory
    let core = """
      mv -f \(bin)/nailgun-core.new \(bin)/nailgun-core
      ln -sf \(bin)/nailgun-core "$HOME/bin/nailgun-core"
      basename \(build) | cut -d- -f1 > \(bin)/nailgun-core.commit
      """
    if linux {
      return """
        set -e
        mkdir -p \(bin) "$HOME/bin"
        gzip --decompress --stdout \(build) > \(bin)/nailgun-core.new
        chmod 755 \(bin)/nailgun-core.new
        \(bin)/nailgun-core.new space version
        \(core)
        if systemctl --user --quiet is-active nailgun-core-mesh 2> /dev/null; then
          systemctl --user restart nailgun-core-mesh
        else
          # A node `mesh serve` started (no service): the next link starts it again, on the new build.
          pkill -f '[n]ailgun-core mesh run' || true
        fi
        """
    }
    let unpacked = "\(build).d"
    let installApp = app ? "cd \"$HOME/.nailgun\" && scripts/nailgun-app install \(unpacked)/Nailgun.app\n" : ""
    return """
      set -e
      rm -rf \(unpacked) && mkdir -p \(unpacked) \(bin) "$HOME/bin"
      tar -xzf \(build) -C \(unpacked)
      install -m 0755 \(unpacked)/nailgun-core \(bin)/nailgun-core.new
      \(bin)/nailgun-core.new space version
      \(core)
      \(installApp)rm -rf \(unpacked)
      """
  }
}
