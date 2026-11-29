import Foundation
import Testing

@testable import NailgunCore

@Suite struct HerdrRequestTests {
  @Test func turnsFlagsIntoArguments() {
    let arguments = HerdrRequest.arguments(flags: ["--pane", "p1", "--confirmed", "--id", "s2"])
    #expect(arguments["pane"] as? String == "p1")
    #expect(arguments["confirmed"] as? Bool == true)
    #expect(arguments["id"] as? String == "s2")
  }

  @Test func buildsACommandRequest() throws {
    let request = HerdrRequest.run("pane.focus", arguments: ["pane": "p1"])
    let data = try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])
    #expect(String(decoding: data, as: UTF8.self) == #"{"args":{"pane":"p1"},"do":"pane.focus"}"#)
  }

  @Test func readsTheErrorOfAResponse() {
    #expect(HerdrRequest.error(of: Data(#"{"error":"no such pane"}"#.utf8)) == "no such pane")
    #expect(HerdrRequest.error(of: Data(#"{"ok":true}"#.utf8)) == nil)
    #expect(HerdrRequest.error(of: Data("[]".utf8)) == nil)
  }
}
