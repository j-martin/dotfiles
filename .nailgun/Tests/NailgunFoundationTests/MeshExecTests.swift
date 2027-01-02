import Testing

@testable import NailgunFoundation

@Suite struct MeshExecTests {
  @Test func parsesTheOptionsTheMachineAndTheCommand() {
    #expect(
      MeshCLI.ExecRequest.parse(["-w", "--directory", "~/x", "pi", "--", "swift", "test"])
        == MeshCLI.ExecRequest(machine: "pi", command: ["swift", "test"], watch: true, directory: "~/x"))
    #expect(MeshCLI.ExecRequest.parse(["pi", "make"])?.command == ["make"])
    #expect(MeshCLI.ExecRequest.parse(["pi"]) == nil)
    #expect(MeshCLI.ExecRequest.parse(["--bogus", "pi", "make"]) == nil)
  }

  @Test func runsTheCommandInTheSameSubdirectoryThroughALoginShell() {
    #expect(
      MeshCLI.execCommand(["swift", "test"], in: "~/src/mesh-exec/app", relative: "pkg")
        == #"cd ~/'src/mesh-exec/app/pkg' && exec "${SHELL:-/bin/sh}" -l -c 'swift test'"#)
    #expect(
      MeshCLI.execCommand(["make && ./run"], in: "/srv/app", relative: "")
        == #"cd '/srv/app' && exec "${SHELL:-/bin/sh}" -l -c 'make && ./run'"#)
  }

  @Test func copiesWhatGitKeepsAndPutsTheChangesInPlaceTogether() {
    let arguments = MeshCLI.execRsyncArguments(local: "/tmp/app", alias: "pi.mesh", remote: "~/x", dryRun: true)
    #expect(arguments.contains("--delay-updates"))
    #expect(arguments.contains("--delete"))
    #expect(arguments.contains("--dry-run"))
    #expect(Array(arguments.suffix(2)) == ["/tmp/app/", "pi.mesh:~/x/"])
  }
}
