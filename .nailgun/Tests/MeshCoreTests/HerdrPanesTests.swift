import Foundation
import Testing

@testable import MeshCore

@Suite struct HerdrPanesTests {
  @Test func listsThePanesOfEverySpace() throws {
    let layout = """
      {"spaces": [{"space": {"name": "api"}, "herdr": {"name": "api", "tabs": [{"name": "1", "panes": [
        {"terminal": "t7", "app": "claude", "status": "blocked", "directory": "/src/api", "liveDirectory": "/src/api/web"}
      ]}]}}, {"space": {"name": "closed"}}],
       "unmanaged": [{"name": "jm", "tabs": [{"name": "2", "panes": [
        {"terminal": "home/t17", "command": ["/bin/sh"], "directory": "/volume1/homes/jm", "state": "live"}
      ]}]}]}
      """
    let lines = HerdrPanes.lines(layout: Data(layout.utf8))
    #expect(lines == ["api\t1\tt7\tclaude · web\tblocked", "jm\t2\thome/t17\tsh · jm\tlive"])
    let pane = try #require(HerdrPanes.parse(lines[1], machine: "mac"))
    #expect(pane.terminal == "home/t17" && pane.space == "jm" && pane.tab == "2")
    #expect(pane.agent.attachCommand.contains("exec hc attach home/t17"))
    #expect(HerdrPanes.parse("a\tb\tt1; rm\tc\td", machine: "mac") == nil)
  }

  @Test func keepsTheEndOfTheScreen() {
    #expect(HerdrPanes.screen("a  \nb\nc\n\n  \n", count: 2) == ["b", "c"])
  }
}
