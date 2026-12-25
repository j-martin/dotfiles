import Foundation
import MeshCore
import Testing

struct MeshListedValueTests {
  @Test func takesTheValueBeforeItsDescriptionWithoutTheCurrentMark() {
    #expect(MeshEventInfo.Argument.value(ofListed: "✓ AirPods") == "AirPods")
    #expect(MeshEventInfo.Argument.value(ofListed: "t93 · dotfiles · opencode idle") == "t93")
    #expect(MeshEventInfo.Argument.value(ofListed: "backup") == "backup")
  }

  @Test func decodesAnArgumentFromAMachineThatListsNothing() throws {
    let json = #"{"name": "job", "summary": "s", "optional": false}"#
    let argument = try JSONDecoder().decode(MeshEventInfo.Argument.self, from: Data(json.utf8))
    #expect(argument.listedBy == nil)
  }
}
