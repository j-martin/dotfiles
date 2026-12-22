import Foundation
import Testing

@testable import StaplerCore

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
      reach: ["work": "jm@localhost:2222", "pi": "pi@localhost:2223", "other": "jm@box"])
    #expect(
      rows == [
        .added(added[0]), .forgotten(forgotten[1]), .mesh(name: "work", target: "jm@localhost:2222"),
      ])
    #expect(
      HerdrMachines.lines(rows) == [
        "box   connected  jm@box", "pi    removed    pi@pi", "work  not added  jm@localhost:2222",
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
    _ = try machines.toggle(.mesh(name: "work", target: "jm@localhost:2222"))
    #expect(hc.calls.last == ["machine", "add", "--name", "work", "jm@localhost:2222", "--install"])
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
}
