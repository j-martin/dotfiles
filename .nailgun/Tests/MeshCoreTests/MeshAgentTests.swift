import Foundation
import Testing

@testable import MeshCore

@Suite struct MeshAgentTests {
  @Test func readsALineOfSpaceAgents() {
    let agent = MeshAgent.parse("t2gz · 20261231-nailgun · opencode working", machine: "mac")
    #expect(
      agent == MeshAgent(machine: "mac", address: "t2gz", space: "20261231-nailgun", app: "opencode", status: "working")
    )
  }

  @Test func aNewShellAttachesToANewHerdrTerminal() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-agent-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let bin = home.appendingPathComponent(".local/bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let hc = bin.appendingPathComponent("hc")
    let fake = """
      #!/bin/sh
      if [ "$1" = run ]; then echo "$*" > "$HOME/run"; echo '{"address":"t42","agent":"zsh"}'; else echo "$*"; fi
      """
    try fake.write(to: hc, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hc.path)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", MeshAgent.newShellCommand]
    process.environment = ["HOME": home.path, "SHELL": "/bin/sh", "PATH": "/usr/bin:/bin"]
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    process.waitUntilExit()
    let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    #expect(printed == "attach t42\n")
    let run = try String(contentsOf: home.appendingPathComponent("run"), encoding: .utf8)
    #expect(run.contains("--label jm.space=catchall"))
  }

  @Test func refusesWhatIsNotAnAgent() {
    #expect(MeshAgent.parse("No agent", machine: "mac") == nil)
    #expect(MeshAgent.parse("t1; rm · s · claude idle", machine: "mac") == nil)
  }

  @Test func putsTheAgentsNeedingTheUserFirst() {
    let agents = ["t1 · a · claude idle", "t2 · a · claude blocked", "t3 · a · claude working", "t4 · a · claude done"]
      .compactMap { MeshAgent.parse($0, machine: "mac") }
    #expect(MeshAgent.board(agents).map(\.address) == ["t2", "t3", "t4", "t1"])
  }

  @Test func attachesThroughALoginShell() {
    let agent = MeshAgent(machine: "mac", address: "t7", space: "s", app: "claude", status: "idle")
    #expect(
      agent.attachCommand == "exec \"${SHELL:-/bin/sh}\" -l -c 'PATH=\"$HOME/.local/bin:$PATH\" exec hc attach t7'")
  }
}
