import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceMachinesTests {
  private func machines(_ listings: [String: String]) -> SpaceMachines {
    return SpaceMachines { arguments in
      if arguments.starts(with: ["machine", "ls"]) {
        return Data(
          #"{"machines":[{"name":"box","state":"connected"},{"name":"old","state":"disconnected"},{"name":"gone","state":"connected"}]}"#
            .utf8)
      }
      let machine = arguments[2]
      guard let listing = listings[machine] else {
        throw SpaceStore.Failure(description: "\(machine) did not answer")
      }
      return Data(listing.utf8)
    }
  }

  @Test func listsTheConnectedMachinesOnly() {
    #expect(machines([:]).connected() == ["box", "gone"])
  }

  @Test func listsEachMachinesSpacesAndTheUnreachableOnes() {
    let listing = #"[{"path":"/s/1-a","folder":"1-a","name":"a","kind":"task","root":"/s/1-a","config":{}}]"#
    let all = machines(["box": listing]).all()
    #expect(all.map(\.machine) == ["box", "gone"])
    #expect(all[0].spaces == [MachineSpace(path: "/s/1-a", folder: "1-a", name: "a")])
    #expect(all[1].spaces == nil)
  }

  @Test func runsTheSpaceCommandThroughHcExec() throws {
    let recorder = Recorder()
    let machines = SpaceMachines { arguments in
      recorder.arguments = arguments
      return Data()
    }
    try machines.run(on: "box", ["sync", "--all"], timeout: 600)
    let seen = recorder.arguments
    #expect(Array(seen.prefix(6)) == ["exec", "--on", "box", "--timeout", "600", "--"])
    #expect(Array(seen.suffix(3)) == ["space", "sync", "--all"])
  }
}

/// The arguments `hc` got last.
private final class Recorder: @unchecked Sendable {
  var arguments: [String] = []
}
