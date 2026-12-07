import Testing

@testable import NailgunCore

private let library = SnippetLibrary(
  snippets: SnippetMatcher.flatten(
    [
      SnippetGroup(snippets: [Snippet(trigger: "sig", text: "Signature", aliases: ["sg"])]),
      SnippetGroup(prefix: "", suffix: .one(""), snippets: [Snippet(trigger: ":)", text: "🙂")]),
    ], prefix: ";", suffix: " "))

private func check(_ query: String) -> SnippetTriggerCheck.Result {
  return SnippetTriggerCheck.check(query, library: library, prefix: ";", suffix: " ")
}

@Suite struct SnippetTriggerCheckTests {
  @Test func emptyMeansNoTrigger() {
    #expect(check("  ") == .none)
  }

  @Test func rejectsWhitespaceInside() {
    #expect(check("my sig") == .invalid("A trigger cannot contain whitespace"))
  }

  @Test func returnsTheTypedTriggerWithoutClashes() {
    #expect(check(" lgtm ") == .valid(trigger: "lgtm", typed: ";lgtm ", clashes: []))
  }

  @Test func findsTheSnippetOfTheSameTrigger() {
    guard case .valid(_, _, let clashes) = check("sig") else {
      Issue.record("expected a valid trigger")
      return
    }
    #expect(clashes.map(\.text) == ["Signature"])
  }

  @Test func findsTheSnippetOfAnAlias() {
    guard case .valid(_, _, let clashes) = check("sg") else {
      Issue.record("expected a valid trigger")
      return
    }
    #expect(clashes.map(\.text) == ["Signature"])
  }

  @Test func ignoresATriggerOfAnotherPrefix() {
    guard case .valid(_, _, let clashes) = check(":)") else {
      Issue.record("expected a valid trigger")
      return
    }
    #expect(clashes.isEmpty)
  }
}
