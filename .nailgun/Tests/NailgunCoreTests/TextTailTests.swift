import NailgunCore
import Testing

@Suite struct TextTailTests {
  @Test func keepsATextThatFits() {
    #expect(TextTail.fitting("open Herdr") { $0.count <= 20 } == "open Herdr")
  }

  @Test func cutsTheStartAtAWordKeepingTheEnd() {
    let text = "one two three four five"
    #expect(TextTail.fitting(text) { $0.count <= 12 } == "…four five")
    #expect(TextTail.fitting(text) { $0.count <= 16 } == "…three four five")
  }

  @Test func givesAnEllipsisWhenNoWordFits() {
    #expect(TextTail.fitting("one twentytwo") { $0.count <= 4 } == "…")
  }
}
