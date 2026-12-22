import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct HerdrMachinesTests {
  /// The `hc` calls made, answering `machine ls --json` with `listing`.
  final class FakeHc: @unchecked Sendable {
    var listing: [HerdrMachine]
    var calls: [[String]] = []

    init(_ listing: [HerdrMachine]) {
      self.listing = listing
    }

    func run(_ arguments: [String]) throws -> Data {
      calls.append(arguments)
      if arguments == ["machine", "ls", "--json"] {
        return try JSONEncoder().encode(["machines": listing])
      }
      if arguments.prefix(2) == ["machine", "rm"] {
        listing.removeAll { $0.name == arguments[2] }
      }
      return Data()
    }
  }

  private func temporaryPath(_ name: String) -> String {
    return FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())-\(name)").path
  }

  @Test func offersTheMachinesAddedThenRemovedThenTheMeshOnesNotAdded() {
    let added = [HerdrMachine(name: "box", target: "jm@box", state: "connected")]
    let forgotten = [HerdrMachine(name: "box", target: "jm@box"), HerdrMachine(name: "pi", target: "pi@pi")]
    let rows = HerdrMachines.rows(
      added: added, forgotten: forgotten,
      reach: ["remote": "jm@localhost:2222", "pi": "pi@localhost:2223", "other": "jm@box"])
    #expect(
      rows == [
        .added(added[0]), .forgotten(forgotten[1]), .mesh(name: "remote", target: "jm@localhost:2222"),
      ])
    #expect(
      HerdrMachines.lines(rows) == [
        "box     connected  jm@box", "pi      removed    pi@pi", "remote  not added  jm@localhost:2222",
      ])
  }

  @Test func removesAMachineKeepingItThenAddsItBack() throws {
    let machine = HerdrMachine(name: "box", target: "jm@box", session: "s", state: "connected")
    let hc = FakeHc([machine, HerdrMachine(name: "tmp", target: "x", temporary: true)])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    let rows = try machines.rows(reach: [:])
    #expect(rows == [.added(machine)])
    _ = try machines.toggle(rows[0])
    #expect(hc.calls.last == ["machine", "rm", "box"])
    #expect(try machines.forgotten() == [HerdrMachine(name: "box", target: "jm@box", session: "s")])
    hc.listing = []
    let removed = try machines.rows(reach: [:])
    #expect(removed == [.forgotten(HerdrMachine(name: "box", target: "jm@box", session: "s"))])
    _ = try machines.toggle(removed[0])
    #expect(hc.calls.last == ["machine", "add", "--name", "box", "--session", "s", "jm@box", "--install"])
    #expect(try machines.forgotten().isEmpty)
  }

  @Test func addsAMachineOfTheMeshThroughItsTunnel() throws {
    let hc = FakeHc([])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    _ = try machines.toggle(.mesh(name: "remote", target: "jm@localhost:2222"))
    #expect(hc.calls.last == ["machine", "add", "--name", "remote", "jm@localhost:2222", "--install"])
  }

  @Test func removesTheUnreachableMachines() throws {
    let hc = FakeHc([
      HerdrMachine(name: "box", target: "jm@box", state: "unreachable"),
      HerdrMachine(name: "pi", target: "pi@pi", state: "connected"),
    ])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    #expect(try machines.removeUnreachable() == ["box"])
    #expect(hc.calls.last == ["machine", "rm", "box"])
  }

  @Test func importsTheMachinesTheShellRemovedOnce() throws {
    let legacy = temporaryPath("forgotten-machines.jsonl")
    try """
    {"name":"box","target":"jm@box","via":false,"session":null}
    {"name":"wsl","target":"wsl.exe -d Ubuntu -e sh -c","via":true}

    """.write(toFile: legacy, atomically: true, encoding: .utf8)
    let machines = HerdrMachines(storePath: temporaryPath("store.sqlite"), legacyPath: legacy, hc: FakeHc([]).run)
    let expected = [
      HerdrMachine(name: "box", target: "jm@box", via: false),
      HerdrMachine(name: "wsl", target: "wsl.exe -d Ubuntu -e sh -c", via: true),
    ]
    #expect(try machines.forgotten() == expected)
    #expect(!FileManager.default.fileExists(atPath: legacy))
    #expect(try machines.forgotten() == expected)
    #expect(expected[1].addArguments == ["machine", "add", "--name", "wsl", "--via", "wsl.exe -d Ubuntu -e sh -c"])
  }

  @Test func removesAMachineOutOfTheMeshAMinuteThenAddsItBackOnceInIt() throws {
    let box = HerdrMachine(name: "box", target: "jm@box", state: "connected", host: "box-1")
    let hc = FakeHc([box, HerdrMachine(name: "vps", target: "vps", state: "connected")])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    var logs: [String] = []
    let sync = HerdrMeshSync(machines: machines) { logs.append($0) }
    let start = Date()
    let linked = MeshStatus(name: "mac", links: ["box"], machines: ["mac": ["box"], "box": ["mac"]], down: [:])
    try sync.check(linked, now: start)
    let alone = MeshStatus(name: "mac", links: [], machines: ["mac": []], down: ["box-1.local": "refused"])
    try sync.check(alone, now: start + 10)
    #expect(!hc.calls.contains(["machine", "rm", "box"]))
    try sync.check(alone, now: start + 10 + HerdrMeshSync.unreachableSeconds)
    #expect(hc.calls.last == ["machine", "rm", "box"])
    #expect(!hc.calls.contains(["machine", "rm", "vps"]))
    #expect(
      try machines.states { HerdrMeshSync.isMesh($0, status: alone) }
        == ["box": "removed from Herdr while unreachable"])
    try sync.check(linked, now: start + 100)
    #expect(hc.calls.last == ["machine", "add", "--name", "box", "jm@box", "--install"])
    #expect(try machines.forgotten().isEmpty)
    #expect(logs.count == 2)
  }

  @Test func leavesAMachineRemovedByHandOut() throws {
    let hc = FakeHc([HerdrMachine(name: "box", target: "jm@box", state: "connected")])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    _ = try machines.toggle(.added(hc.listing[0]))
    let linked = MeshStatus(name: "mac", links: ["box"], machines: ["mac": ["box"], "box": ["mac"]], down: [:])
    try HerdrMeshSync(machines: machines) { _ in }.check(linked)
    #expect(!hc.calls.contains { $0.prefix(2) == ["machine", "add"] })
  }

  @Test func theStatusTellsTheHerdrStateOfTheMachines() {
    var status = MeshStatus(name: "mac", links: ["box"], machines: ["mac": ["box"], "box": ["mac"]], down: [:])
    status.herdr = ["box": "in Herdr", "pi": "removed from Herdr while unreachable"]
    #expect(
      status.text() == "mac: links to box\nbox: links to mac, in Herdr\npi: removed from Herdr while unreachable")
  }

  @Test func deletesAMachineNoLongerKeepingIt() throws {
    let box = HerdrMachine(name: "box", target: "jm@box", state: "connected")
    let hc = FakeHc([box])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    _ = try machines.toggle(.added(box))
    _ = try machines.delete(.forgotten(HerdrMachine(name: "box", target: "jm@box")))
    #expect(try machines.forgotten().isEmpty)
    hc.listing = [HerdrMachine(name: "pi", target: "pi@pi", state: "connected")]
    _ = try machines.delete(.added(hc.listing[0]))
    #expect(hc.calls.last == ["machine", "rm", "pi"])
    #expect(try machines.forgotten().isEmpty)
  }

  @Test func addsTheMachinesOfTheMeshWhoseTunnelOpensHereEvenRemovedByHand() throws {
    let hc = FakeHc([])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    let sync = HerdrMeshSync(machines: machines) { _ in }
    let status = MeshStatus(
      name: "mac", links: ["box"], machines: ["mac": ["box"], "box": ["mac"], "pi": ["box"]], down: [:])
    try sync.check(
      status, reach: ["box": "jm@localhost:2222", "pi": "pi@localhost:2223", "gone": "jm@localhost:2224"])
    #expect(
      hc.calls.filter { $0.prefix(2) == ["machine", "add"] } == [
        ["machine", "add", "--name", "box", "jm@localhost:2222", "--install"],
        ["machine", "add", "--name", "pi", "pi@localhost:2223", "--install"],
      ])
    let pi = HerdrMachine(name: "pi", target: "ssh://pi@localhost:2223", state: "connected")
    hc.listing = [pi]
    _ = try machines.toggle(.added(pi))
    hc.calls = []
    hc.listing = [HerdrMachine(name: "box", target: "ssh://jm@localhost:2222", state: "connected")]
    try sync.check(status, reach: ["box": "jm@localhost:2222", "pi": "pi@localhost:2223"])
    #expect(
      hc.calls.filter { $0.prefix(2) == ["machine", "add"] } == [
        ["machine", "add", "--name", "pi", "pi@localhost:2223", "--install"]
      ])
    #expect(try machines.forgotten().isEmpty)
  }

  @Test func removesAMachineOutOfTheMeshSeenBeforeARestart() throws {
    let remote = HerdrMachine(name: "remote", target: "jm@localhost:2222", state: "connected", host: "other")
    let hc = FakeHc([remote])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    let linked = MeshStatus(
      name: "mac", links: ["remote"], machines: ["mac": ["remote"], "remote": ["mac"]], down: [:])
    try HerdrMeshSync(machines: machines) { _ in }.check(linked)
    let alone = MeshStatus(name: "mac", links: [], machines: ["mac": []], down: [:])
    let restarted = HerdrMeshSync(machines: machines) { _ in }
    let start = Date()
    try restarted.check(alone, now: start)
    try restarted.check(alone, now: start + HerdrMeshSync.unreachableSeconds)
    #expect(hc.calls.last == ["machine", "rm", "remote"])
    #expect(try machines.meshNames() == ["remote"])
  }

  @Test func keepsAMachineTheMeshNamesAfterItsHost() throws {
    let box = HerdrMachine(name: "box", target: "jm@box", state: "connected", host: "box-1")
    let hc = FakeHc([box])
    let machines = HerdrMachines(
      storePath: temporaryPath("store.sqlite"), legacyPath: temporaryPath("none"), hc: hc.run)
    try machines.addMeshNames(["box"])
    let sync = HerdrMeshSync(machines: machines) { _ in }
    let renamed = MeshStatus(
      name: "mac", links: ["box-1"], machines: ["mac": ["box-1"], "box-1": ["mac"]], down: [:])
    let start = Date()
    try sync.check(renamed, now: start)
    try sync.check(renamed, now: start + HerdrMeshSync.unreachableSeconds)
    #expect(!hc.calls.contains(["machine", "rm", "box"]))
  }
}
