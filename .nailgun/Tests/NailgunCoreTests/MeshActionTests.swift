import Foundation
import NailgunCore
import Testing

struct MeshActionTests {
  private func action(_ name: String) -> MeshAction {
    return MeshAction.all.first { $0.action == name }!
  }

  @Test func passesNumbersAsNumbersAndTextAsText() {
    #expect(action("audio.changeVolume").actionArguments(["-5"]) == [.number(-5)])
    #expect(action("jobs.run").actionArguments(["backup"]) == [.string("backup")])
  }

  @Test func dropsAnEmptyOptionalArgument() {
    #expect(action("audio.setVolume").actionArguments([]) == [])
    #expect(action("audio.setVolume").actionArguments([" "]) == [])
  }

  @Test func refusesAMissingArgumentOrAWrongNumber() {
    #expect(action("jobs.run").actionArguments([]) == nil)
    #expect(action("display.brightness").actionArguments(["bright"]) == nil)
  }

  @Test func exposesEachActionOnce() {
    #expect(Set(MeshAction.all.map(\.action)).count == MeshAction.all.count)
  }

  @Test func listsThePanesRunningAnAgent() {
    let layout = """
      {"spaces": [{"herdr": {"name": "api", "tabs": [{"panes": [
        {"terminal": "t1", "app": "opencode", "status": "idle"},
        {"terminal": "t2"}
      ]}]}}, {"herdr": null}]}
      """
    #expect(SpaceMeshAgents.lines(layout: Data(layout.utf8)) == ["t1 · api · opencode idle"])
  }
}
