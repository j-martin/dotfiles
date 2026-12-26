import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceCdCopyTests {
  @Test func copiesThePathEachRowLeadsTo() {
    #expect(SpaceCd.path(of: .cd("/s/api")) == "/s/api")
    #expect(SpaceCd.path(of: .show("/s/api")) == "/s/api")
    #expect(SpaceCd.path(of: .open("/s/api/README.md")) == "/s/api/README.md")
  }

  @Test func asksTheTerminalToCopyWithoutAProgram() {
    #expect(TerminalClipboard.osc52("hi") == "\u{1b}]52;c;aGk=\u{7}")
  }
}
