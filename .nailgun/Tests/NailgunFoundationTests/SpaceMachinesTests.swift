import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceMachinesTests {
  private func machines(_ listings: [String: String]) -> SpaceMachines {
    return SpaceMachines(
      machines: {
        [
          HcSocket.Machine(name: "box", state: "connected"), HcSocket.Machine(name: "old", state: "disconnected"),
          HcSocket.Machine(name: "gone", state: "connected"),
        ]
      },
      exec: { machine, _, _ in
        guard let listing = listings[machine] else {
          throw SpaceStore.Failure(description: "\(machine) did not answer")
        }
        return Data(listing.utf8)
      })
  }

  @Test func listsTheConnectedMachinesOnly() {
    #expect(machines([:]).connected() == ["box", "gone"])
  }

  @Test func listsEachMachinesSpacesAndTheUnreachableOnes() {
    let listing = #"[{"path":"/s/1-a","folder":"1-a","name":"a","kind":"task","root":"/s/1-a","config":{}}]"#
    let all = machines(["box": listing]).all()
    #expect(all.map(\.machine) == ["box", "gone"])
    #expect(all[0].spaces == [MachineSpace(path: "/s/1-a", directory: "1-a", name: "a")])
    #expect(all[1].spaces == nil)
  }

  @Test func readsTheDirectoryOfASpaceAndTheFolderOfAnOlderSpace() throws {
    let space = MachineSpace(path: "/s/1-a", directory: "1-a", name: "a")
    #expect(try JSONDecoder().decode(MachineSpace.self, from: JSONEncoder().encode(space)) == space)
    let older = #"{"path":"/s/1-a","folder":"1-a","name":"a","kind":"task"}"#
    #expect(try JSONDecoder().decode(MachineSpace.self, from: Data(older.utf8)) == space)
  }

  @Test func runsTheSpaceCommandOnTheMachine() throws {
    let recorder = Recorder()
    let machines = SpaceMachines(
      machines: { [] },
      exec: { machine, argv, timeout in
        recorder.call = (machine, argv, timeout)
        return Data()
      })
    try machines.run(on: "box", ["sync", "--all"], timeout: 600)
    let seen = recorder.call
    #expect(seen?.machine == "box")
    #expect(seen?.timeout == 600)
    #expect(Array(seen?.argv.prefix(2) ?? []) == ["sh", "-c"])
    #expect(Array(seen?.argv.suffix(3) ?? []) == ["space", "sync", "--all"])
  }
}

/// The last program run on a machine.
private final class Recorder: @unchecked Sendable {
  var call: (machine: String, argv: [String], timeout: Int)?
}
