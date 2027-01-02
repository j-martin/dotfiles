import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct PanelessTerminalsTests {
  private func terminals(_ json: String) throws -> [HcCoreTerminal] {
    return try JSONDecoder().decode([HcCoreTerminal].self, from: Data(json.utf8))
  }

  @Test func findsTheLiveTopLevelTerminalsOfASpaceInNoPane() throws {
    let all = try terminals(
      """
      [
      {"address":"t1","state":"live","labels":{"jm.space":"/s/a"}},
      {"address":"t2","state":"live","labels":{"jm.space":"/s/a"}},
      {"address":"t3","state":"live","labels":{"jm.space":"/s/b"}},
      {"address":"t4","state":"live","labels":{"jm.space":"/s/a"}}
      ]
      """)
    #expect(
      PanelessTerminals.find(all, shown: ["t2"], spaces: ["/s/a", "/s/b"]) == ["/s/a": ["t1", "t4"], "/s/b": ["t3"]])
  }

  @Test func findsATerminalLabeledWithTheNameOfItsSpace() throws {
    let all = try terminals(
      """
      [
      {"address":"home/t1","state":"live","labels":{"jm.space":"catchall"}},
      {"address":"t2","state":"live","labels":{"jm.space":"other/catchall"}}
      ]
      """)
    #expect(PanelessTerminals.find(all, shown: [], spaces: ["/s/catchall"]) == ["/s/catchall": ["home/t1"]])
  }

  @Test func leavesOutSubAgentsFinishedOnesThoseBeingShownAndOtherSpaces() throws {
    let all = try terminals(
      """
      [
      {"address":"t1","state":"live","parent":"t9","labels":{"jm.space":"/s/a"}},
      {"address":"t2","state":"finished","labels":{"jm.space":"/s/a"}},
      {"address":"t3","state":"live","labels":{"jm.space":"/s/a","herdr.space":"sp1","herdr.tab":"tb1"}},
      {"address":"t4","state":"live","labels":{"jm.space":"/s/other"}},
      {"address":"t5","state":"live","labels":{}},
      {"address":"t6","state":"live"}
      ]
      """)
    #expect(PanelessTerminals.find(all, shown: [], spaces: ["/s/a"]).isEmpty)
  }
}

@Suite struct SpaceAdoptPlaceTests {
  @Test func herdrPlaceIsItsHerdrSpaceAndTab() {
    #expect(
      SpaceAdopt.herdrPlace(["herdr.space": "sp1", "herdr.tab": "tb1", "jm.space": "/s"])
        == ["herdr.space": "sp1", "herdr.tab": "tb1"])
    #expect(SpaceAdopt.herdrPlace(["herdr.space": "sp1"]).isEmpty)
    #expect(SpaceAdopt.herdrPlace(["herdr.space": "", "herdr.tab": "tb1"]).isEmpty)
  }
}
