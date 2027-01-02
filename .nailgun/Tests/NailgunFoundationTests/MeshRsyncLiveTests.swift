import Testing

@testable import NailgunFoundation

@Suite struct MeshRsyncLiveTests {
  @Test func parsesTheOptionsTheMachineAndTheCommand() {
    #expect(
      MeshCLI.RsyncLiveRequest.parse(["--directory", "~/x", "pi", "--", "swift", "test"])
        == MeshCLI.RsyncLiveRequest(machine: "pi", command: ["swift", "test"], directory: "~/x"))
    #expect(MeshCLI.RsyncLiveRequest.parse(["pi", "make"])?.command == ["make"])
    #expect(MeshCLI.RsyncLiveRequest.parse(["pi"]) == nil)
    #expect(MeshCLI.RsyncLiveRequest.parse(["--bogus", "pi", "make"]) == nil)
  }

  @Test func runsTheCommandInTheSameSubdirectoryThroughALoginShell() {
    #expect(
      MeshCLI.rsyncLiveCommand(["swift", "test"], in: "~/src/mesh-rsync-live/app", relative: "pkg")
        == #"cd ~/'src/mesh-rsync-live/app/pkg' && exec "${SHELL:-/bin/sh}" -l -c 'swift test'"#)
    #expect(
      MeshCLI.rsyncLiveCommand(["make && ./run"], in: "/srv/app", relative: "")
        == #"cd '/srv/app' && exec "${SHELL:-/bin/sh}" -l -c 'make && ./run'"#)
  }

  @Test func copiesWhatGitKeepsAndPutsTheChangesInPlaceTogether() {
    let arguments = MeshCLI.rsyncLiveArguments(local: "/tmp/app", alias: "pi.mesh", remote: "~/x", dryRun: true)
    #expect(arguments.contains("--delay-updates"))
    #expect(arguments.contains("--delete"))
    #expect(arguments.contains("--dry-run"))
    #expect(Array(arguments.suffix(2)) == ["/tmp/app/", "pi.mesh:~/x/"])
  }
}
