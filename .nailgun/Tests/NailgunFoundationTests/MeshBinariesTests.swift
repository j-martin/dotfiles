import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshBinariesTests {
  private let here = MeshBinaries.Platform(pending: false, os: "macos", arch: "arm64", commit: "abc123")

  private func directory() -> String {
    return FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
  }

  @Test func aPlatformReadsBackFromItsReply() {
    let linux = MeshBinaries.Platform(pending: true, os: "linux", arch: "x86_64", commit: "abc123", glibc: "2.39")
    #expect(MeshBinaries.Platform(reply: linux.reply) == linux)
    #expect(MeshBinaries.Platform(reply: here.reply) == here)
    #expect(MeshBinaries.Platform(reply: ["none"]) == nil)
    #expect(linux.buildName == "abc123-linux-x86_64.gz")
    #expect(here.buildName == "abc123-macos-arm64.tar.gz")
  }

  @Test func aMachineWithoutARebuildPendingGetsNothing() {
    #expect(MeshBinaries.plan(for: here, here: here, docker: true) == .none)
  }

  @Test func aMacOnTheSameCommitAndArchitectureInstallsTheBuildFromHere() {
    var mac = here
    mac.pending = true
    #expect(MeshBinaries.plan(for: mac, here: here, docker: false) == .install)
  }

  @Test func aMachineRebuildsItselfWhenNoBuildFromHereFitsIt() {
    var mac = here
    mac.pending = true
    mac.arch = "x86_64"
    #expect(MeshBinaries.plan(for: mac, here: here, docker: true) == .rebuild("no build for macOS on x86_64 here"))
    mac.arch = "arm64"
    mac.commit = "def456"
    #expect(
      MeshBinaries.plan(for: mac, here: here, docker: true)
        == .rebuild("it is on another commit of nailgun than this machine"))
    let linux = MeshBinaries.Platform(pending: true, os: "linux", arch: "x86_64", commit: "abc123")
    #expect(MeshBinaries.plan(for: linux, here: here, docker: false) == .rebuild("no Docker here to build for Linux"))
    #expect(MeshBinaries.plan(for: linux, here: here, docker: true) == .install)
  }

  @Test func aMachineOnAnotherNailgunGetsItsBuildStartedBeforeItsSync() {
    var mac = here
    mac.commit = "old000"
    var expected = mac
    expected.pending = true
    expected.commit = here.commit
    #expect(MeshBinaries.prebuild(for: mac, here: here, docker: false) == expected)
    var pending = here
    pending.pending = true
    #expect(MeshBinaries.prebuild(for: pending, here: here, docker: false) == pending)
  }

  @Test func noBuildIsStartedForAMachineOnThisNailgunOrOneItWouldNotFit() {
    #expect(MeshBinaries.prebuild(for: here, here: here, docker: true) == nil)
    let intel = MeshBinaries.Platform(pending: false, os: "macos", arch: "x86_64", commit: "old000")
    #expect(MeshBinaries.prebuild(for: intel, here: here, docker: true) == nil)
    let linux = MeshBinaries.Platform(pending: false, os: "linux", arch: "aarch64", commit: "old000")
    #expect(MeshBinaries.prebuild(for: linux, here: here, docker: false) == nil)
    #expect(MeshBinaries.prebuild(for: linux, here: here, docker: true)?.commit == here.commit)
  }

  @Test func aBuildStartedAheadIsMadeOnceAndWaitedFor() throws {
    let made = Counter()
    let builds = MeshBuilds(
      print: { _ in },
      make: { platform in
        Thread.sleep(forTimeInterval: 0.1)
        made.add()
        return "/builds/" + platform.buildName
      })
    var mac = here
    mac.pending = true
    builds.start(mac)
    builds.start(mac)
    #expect(try builds.file(for: mac) == "/builds/abc123-macos-arm64.tar.gz")
    #expect(try builds.file(for: mac) == "/builds/abc123-macos-arm64.tar.gz")
    #expect(made.count == 1)
  }

  @Test func aFailedBuildFailsEachMachineWaitingForIt() {
    let builds = MeshBuilds(print: { _ in }, make: { _ in throw MeshFailure(description: "no Swift") })
    builds.start(here)
    #expect(throws: MeshFailure.self) { try builds.file(for: here) }
  }

  @Test func comparesGlibcVersionsNumerically() {
    #expect(MeshBinaries.glibc("2.39", isAtLeast: "2.39"))
    #expect(MeshBinaries.glibc("2.41", isAtLeast: "2.39"))
    #expect(MeshBinaries.glibc("2.100", isAtLeast: "2.39"))
    #expect(!MeshBinaries.glibc("2.35", isAtLeast: "2.39"))
    #expect(!MeshBinaries.glibc("1.99", isAtLeast: "2.0"))
  }

  @Test func aBuildSentInChunksArrivesWhole() throws {
    let data = Data((0..<(MeshBinaries.chunkBytes * 2 + 1000)).map { UInt8($0 % 251) })
    let uploads = MeshBinaries.uploads(of: data, name: "abc-macos-arm64.tar.gz")
    #expect(uploads.count == 3)
    let directory = directory()
    for arguments in uploads {
      try MeshBinaries.receive(arguments, directory: directory)
    }
    #expect(FileManager.default.contents(atPath: directory + "/abc-macos-arm64.tar.gz") == data)
    #expect(!FileManager.default.fileExists(atPath: directory + "/abc-macos-arm64.tar.gz.part"))
  }

  @Test func aChunkOutOfOrderOrAMissingPartFails() throws {
    let data = Data((0..<(MeshBinaries.chunkBytes + 10)).map { UInt8($0 % 7) })
    let uploads = MeshBinaries.uploads(of: data, name: "build.gz")
    let directory = directory()
    #expect(throws: MeshFailure.self) { try MeshBinaries.receive(uploads[1], directory: directory) }
    try MeshBinaries.receive(uploads[0], directory: directory)
    var wrongSize = uploads[1]
    wrongSize[3] = String(data.count + 1)
    #expect(throws: MeshFailure.self) { try MeshBinaries.receive(wrongSize, directory: directory) }
  }

  @Test func refusesANameOutsideTheUploadDirectory() {
    #expect(throws: MeshFailure.self) { try MeshBinaries.safeName("../bin/nailgun") }
    #expect(throws: MeshFailure.self) { try MeshBinaries.safeName(".hidden") }
    #expect((try? MeshBinaries.safeName("abc-linux-x86_64.gz")) == "abc-linux-x86_64.gz")
  }

  @Test func readsThePlatformAMachinePrints() {
    let linux = MeshBinaries.Platform(
      probe: "Linux\nx86_64\nldd (Ubuntu GLIBC 2.39-0ubuntu8) 2.39\n", commit: "abc")
    #expect(linux == MeshBinaries.Platform(pending: false, os: "linux", arch: "x86_64", commit: "abc", glibc: "2.39"))
    let nas = MeshBinaries.Platform(
      probe: "Linux\nx86_64\nGNU C Library (GNU libc) stable release version 2.36.\n", commit: "abc")
    #expect(nas?.glibc == "2.36")
    let mac = MeshBinaries.Platform(probe: "Darwin\narm64\n", commit: "abc")
    #expect(mac == MeshBinaries.Platform(pending: false, os: "macos", arch: "arm64", commit: "abc"))
    #expect(MeshBinaries.Platform(probe: "FreeBSD\namd64\n", commit: "abc") == nil)
  }

  @Test func findsThePairingCodeOnceItsLineIsWhole() {
    #expect(MeshCLI.pairingCode(in: "Pairing code: K7QM-2XHD-9P") == nil)
    #expect(MeshCLI.pairingCode(in: "Pairing code: K7QM-2XHD-9PWA\nOn the other machine: …") == "K7QM-2XHD-9PWA")
    #expect(MeshCLI.pairingCode(in: "Listening…\n") == nil)
  }

  @Test func theMacInstallScriptPutsNailgunCoreInPlaceAndLinksIt() throws {
    let home = directory()
    let manager = FileManager.default
    let staging = home + "/staging"
    try manager.createDirectory(atPath: staging, withIntermediateDirectories: true)
    try "#!/bin/sh\necho 0.1.0\n".write(toFile: staging + "/nailgun-core", atomically: true, encoding: .utf8)
    try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging + "/nailgun-core")
    try manager.createDirectory(atPath: home + "/uploads", withIntermediateDirectories: true)
    try Shell.run("tar", ["-czf", home + "/uploads/build.tar.gz", "-C", staging, "nailgun-core"])
    let script = MeshBinaries.installScript(build: "uploads/build.tar.gz", linux: false, app: false)
    let captured = try Shell.capture("sh", ["-c", script], environment: ["HOME": home])
    #expect(captured.status == 0, "\(String(decoding: captured.errors, as: UTF8.self))")
    let installed = home + "/" + MeshBinaries.coreDirectory + "/nailgun-core"
    #expect(manager.isExecutableFile(atPath: installed))
    #expect(try manager.destinationOfSymbolicLink(atPath: home + "/bin/nailgun-core") == installed)
    #expect(!manager.fileExists(atPath: home + "/uploads/build.tar.gz.d"))
  }

  @Test func aNewBuildDeletesTheBuildsOfOtherCommits() throws {
    let directory = directory()
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    for name in [
      "old000000000-macos-arm64.tar.gz", "new000000000-linux-x86_64.gz", "new000000000-linux-x86_64.gz.glibc",
    ] {
      FileManager.default.createFile(atPath: directory + "/" + name, contents: Data())
    }
    MeshBinaries.pruneBuilds(keeping: "new000000000", directory: directory)
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: directory).sorted()
        == ["new000000000-linux-x86_64.gz", "new000000000-linux-x86_64.gz.glibc"])
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0

  var count: Int {
    lock.lock()
    defer { lock.unlock() }
    return value
  }

  func add() {
    lock.lock()
    value += 1
    lock.unlock()
  }

  @Test func comparesCommitsCutShortByTheBuildNames() {
    #expect(MeshBinaries.sameCommit("0a17c00e1234", "0a17c00e1234abcdef"))
    #expect(!MeshBinaries.sameCommit("0a17c00e1234", "729c76d0abcd"))
    #expect(!MeshBinaries.sameCommit("", "729c76d0abcd"))
  }

  @Test func recordsTheCommitOfTheBuildInstalledAndRestartsANodeWithoutService() {
    let script = MeshBinaries.installScript(build: "uploads/0a17c00e1234-linux-x86_64.gz", linux: true, app: false)
    #expect(script.contains("| cut -d- -f1 > \"$HOME\"/.local/share/nailgun/bin/nailgun-core.commit"))
    #expect(script.contains("pkill -f '[n]ailgun-core mesh run'"))
  }
}
