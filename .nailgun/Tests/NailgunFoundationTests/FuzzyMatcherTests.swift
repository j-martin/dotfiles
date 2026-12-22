import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct FuzzyMatcherTests {
  private func ranked(_ items: [String], _ query: String, tolerance: TypoTolerance = .standard) -> [String] {
    return FuzzyMatcher.rank(items, query: FuzzyQuery(query, typos: tolerance), text: { $0 }).map(\.item)
  }

  @Test func ranksWordStartsFirst() {
    #expect(ranked(["fuzzyfinder", "fuzzy-finder"], "ff") == ["fuzzy-finder", "fuzzyfinder"])
  }

  @Test func ranksAnExactMatchOfTheWholeQueryFirst() {
    let items = ["the login fix ok", "Fix the Login page"]
    #expect(ranked(items, "fix the login") == ["Fix the Login page", "the login fix ok"])
  }

  @Test func keepsTheOrderWithTheExactMatchesFirst() {
    let items = ["fix later the login", "a fix the login", "fixed: the login", "fix the login b"]
    #expect(
      FuzzyMatcher.exactFirst(items, query: "fix the login", text: { $0 })
        == ["a fix the login", "fix the login b", "fix later the login", "fixed: the login"])
  }

  @Test func putsTheItemsHoldingTheQueryInTheirOwnTextFirst() {
    let items = [
      (own: "https://github.com/o/r/pull/1", title: "Jira sync"), (own: "@Jira mark as cancelled", title: ""),
    ]
    #expect(
      FuzzyMatcher.exactFirst(items, query: "jira", text: { $0.own + " " + $0.title }, own: { $0.own }).map(\.own)
        == ["@Jira mark as cancelled", "https://github.com/o/r/pull/1"])
  }

  @Test func interleavesTwoListsTierByTier() {
    #expect(FuzzyMatcher.interleave([["a"], [], ["b"]], [["1"], ["2"], []]) == ["a", "1", "2", "b"])
  }

  @Test func keepsEveryItemInOrderWithoutQuery() {
    #expect(FuzzyMatcher.exactFirst(["b", "a"], query: " ", text: { $0 }) == ["b", "a"])
  }

  @Test func requiresEveryTerm() {
    #expect(ranked(["org/infra", "org/api", "other/infra"], "org infra") == ["org/infra"])
  }

  @Test func readsAlternatives() {
    #expect(ranked(["api", "web", "infra"], "api | web") == ["api", "web"])
  }

  @Test func excludesNegatedTerms() {
    #expect(ranked(["org/infra", "org/api"], "org !infra") == ["org/api"])
  }

  @Test func readsPrefixAndSuffix() {
    #expect(ranked(["infra-tools", "tools-infra"], "^infra") == ["infra-tools"])
    #expect(ranked(["infra-tools", "tools-infra"], "infra$") == ["tools-infra"])
  }

  @Test func ignoresTheCaseOfAnUppercaseQuery() {
    #expect(ranked(["jira-ticket", "slack"], "JIRA") == ["jira-ticket"])
  }

  @Test func ignoresTheCaseOfAMixedCaseFuzzyQuery() {
    #expect(ranked(["github pull request"], "GhPr") == ["github pull request"])
  }

  @Test func ignoresTheCaseOfExactPrefixAndSuffixTerms() {
    #expect(ranked(["Infra-Tools"], "'TOOLS ^iNFRA tools$") == ["Infra-Tools"])
  }

  @Test func ignoresTheCaseOfATypoMatch() {
    #expect(ranked(["reminders"], "REMIDNERS") == ["reminders"])
  }

  @Test func matchesIgnoreCase() {
    #expect(FuzzyMatcher.matches("my clipboard entry", query: "Clip Entry"))
  }

  @Test func toleratesASwappedLetter() {
    #expect(ranked(["Reminders", "Messages"], "remidners") == ["Reminders"])
  }

  @Test func toleratesAMissingLetter() {
    #expect(ranked(["Reminders", "Messages"], "remnders") == ["Reminders"])
  }

  @Test func toleratesATypoInAWordBeingTyped() {
    #expect(ranked(["Reminders", "Messages"], "remidn") == ["Reminders"])
  }

  @Test func allowsNoTypoInShortTerms() {
    #expect(ranked(["api", "web"], "apo").isEmpty)
  }

  @Test func allowsTwoTyposInLongTerms() {
    #expect(ranked(["infrastructure"], "infarstrcuture") == ["infrastructure"])
  }

  @Test func ranksTypoMatchesAfterFzfMatches() {
    #expect(FuzzyQuery("intra").match("infra")?.typos == 1)
    #expect(ranked(["intra-net", "infra"], "intra") == ["intra-net", "infra"])
  }

  @Test func noTypoToleranceIsFzf() {
    #expect(ranked(["Reminders"], "remidners", tolerance: .none).isEmpty)
  }

  @Test func countsTypos() {
    #expect(FuzzyQuery("remidners").match("Reminders")?.typos == 1)
  }

  @Test func tiebreakOrdersEqualMatches() {
    let frecency = ["b": 2, "a": 1]
    let items = FuzzyMatcher.rank(
      ["a x", "b x"], query: FuzzyQuery("x"), text: { $0 },
      tiebreak: { frecency[String($0.prefix(1))]! > frecency[String($1.prefix(1))]! })
    #expect(items.map(\.item) == ["b x", "a x"])
  }

  @Test func emptyQueryKeepsTheOrder() {
    #expect(ranked(["b", "a"], "") == ["b", "a"])
  }

  @Test func highlightsMatchedRanges() {
    let text = "fuzzy-finder"
    let match = FuzzyQuery("fufi").match(text)!
    let ranges = FuzzyMatcher.ranges(of: match.positions, in: text).map { String(text[$0]) }
    #expect(ranges == ["fu", "fi"])
  }

  @Test func typoMatchHighlightsTheWord() {
    let text = "My Reminders"
    let match = FuzzyQuery("remidners").match(text)!
    #expect(FuzzyMatcher.ranges(of: match.positions, in: text).map { String(text[$0]) } == ["Reminders"])
  }
}
