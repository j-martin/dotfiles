import NailgunCore
import Testing

@Suite struct DotfilesTodoTypeTests {
  private let types = ["nailgun", "snippets", "nailgun, dictation"]

  @Test func listsEveryTypeThenNoneWithoutAQuery() {
    #expect(DotfilesTodo.typeChoices(types, query: " ") == [.known(0), .known(1), .known(2), .none])
  }

  @Test func showsTheMatchesFirstAndTheNewTypeLast() {
    let choices = DotfilesTodo.typeChoices(types, query: "dict")
    #expect(choices.first == .known(2))
    #expect(choices.last == .new("dict"))
  }

  @Test func offersTheNewTypeFirstWhenNothingMatches() {
    #expect(DotfilesTodo.typeChoices(types, query: "herdr") == [.new("herdr"), .none])
  }

  @Test func offersNoNewTypeForAKnownOne() {
    #expect(DotfilesTodo.typeChoices(types, query: "snippets").contains(.new("snippets")) == false)
  }
}
