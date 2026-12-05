import Foundation
import Testing

@testable import MinigunCore

// Cases ported from fzf's `src/algo/algo_test.go` and `src/pattern_test.go` (forward direction).

private typealias A = FzfAlgorithm

private let scoreMatch = A.scoreMatch
private let gapStart = A.scoreGapStart
private let gapExtension = A.scoreGapExtension
private let boundary = A.bonusBoundary
private let nonWord = A.bonusNonWord
private let camel = A.bonusCamel123
private let consecutive = A.bonusConsecutive
private let firstChar = A.bonusFirstCharMultiplier
private let white = A.bonusBoundaryWhite
private let delimiter = A.bonusBoundaryDelimiter

private enum Function {
  case fuzzy, exact, prefix, suffix, equal
}

/// Asserts like fzf's `assertMatch2`: the span of the positions when there are some, else of the result.
private func check(
  _ function: Function, caseSensitive: Bool, normalize: Bool = false, _ input: String, _ pattern: String,
  _ start: Int, _ end: Int, _ score: Int, sourceLocation: SourceLocation = #_sourceLocation
) {
  let text = Array(input.unicodeScalars)
  let query = Array((caseSensitive ? pattern : pattern.lowercased()).unicodeScalars)
  let result: A.Result
  switch function {
  case .fuzzy: result = A.fuzzyMatchV2(caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: query)
  case .exact:
    result = A.exactMatch(
      caseSensitive: caseSensitive, normalize: normalize, boundary: false, text: text, pattern: query)
  case .prefix: result = A.prefixMatch(caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: query)
  case .suffix: result = A.suffixMatch(caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: query)
  case .equal: result = A.equalMatch(caseSensitive: caseSensitive, normalize: normalize, text: text, pattern: query)
  }
  var span = (result.start, result.end)
  if let positions = result.positions, let first = positions.min(), let last = positions.max() {
    span = (first, last + 1)
  }
  #expect(span.0 == start, "start of \(pattern) in \(input)", sourceLocation: sourceLocation)
  #expect(span.1 == end, "end of \(pattern) in \(input)", sourceLocation: sourceLocation)
  #expect(result.score == score, "score of \(pattern) in \(input)", sourceLocation: sourceLocation)
}

@Suite struct FzfAlgorithmTests {
  @Test func fuzzyMatch() {
    check(.fuzzy, caseSensitive: false, "fooBarbaz1", "oBZ", 2, 9, scoreMatch * 3 + camel + gapStart + gapExtension * 3)
    check(
      .fuzzy, caseSensitive: false, "foo bar baz", "fbb", 0, 9,
      scoreMatch * 3 + white * firstChar + white * 2 + 2 * gapStart + 4 * gapExtension)
    check(
      .fuzzy, caseSensitive: false, "/AutomatorDocument.icns", "rdoc", 9, 13,
      scoreMatch * 4 + camel + consecutive * 2)
    check(
      .fuzzy, caseSensitive: false, "/man1/zshcompctl.1", "zshc", 6, 10,
      scoreMatch * 4 + delimiter * firstChar + delimiter * 3)
    check(
      .fuzzy, caseSensitive: false, "/.oh-my-zsh/cache", "zshc", 8, 13,
      scoreMatch * 4 + boundary * firstChar + boundary * 2 + gapStart + delimiter)
    check(.fuzzy, caseSensitive: false, ".vimrc", ".vimrc", 0, 6, scoreMatch * 6 + white * (firstChar + 5))
    check(.fuzzy, caseSensitive: false, "/.vimrc", ".vimrc", 1, 7, scoreMatch * 6 + delimiter * (firstChar + 5))
    check(.fuzzy, caseSensitive: false, "a.vimrc", ".vimrc", 1, 7, scoreMatch * 6 + boundary * (firstChar + 5))
    check(
      .fuzzy, caseSensitive: false, "ab0123 456", "12356", 3, 10,
      scoreMatch * 5 + consecutive * 3 + gapStart + gapExtension)
    check(
      .fuzzy, caseSensitive: false, "abc123 456", "12356", 3, 10,
      scoreMatch * 5 + camel * firstChar + camel * 2 + consecutive + gapStart + gapExtension)
    check(
      .fuzzy, caseSensitive: false, "foo/bar/baz", "fbb", 0, 9,
      scoreMatch * 3 + white * firstChar + delimiter * 2 + 2 * gapStart + 4 * gapExtension)
    check(
      .fuzzy, caseSensitive: false, "fooBarBaz", "fbb", 0, 7,
      scoreMatch * 3 + white * firstChar + camel * 2 + 2 * gapStart + 2 * gapExtension)
    check(
      .fuzzy, caseSensitive: false, "foo barbaz", "fbb", 0, 8,
      scoreMatch * 3 + white * firstChar + white + gapStart * 2 + gapExtension * 3)
    check(.fuzzy, caseSensitive: false, "fooBar Baz", "foob", 0, 4, scoreMatch * 4 + white * firstChar + white * 3)
    check(
      .fuzzy, caseSensitive: false, "xFoo-Bar Baz", "foo-b", 1, 6,
      scoreMatch * 5 + camel * firstChar + camel * 2 + nonWord + boundary)
    check(.fuzzy, caseSensitive: true, "fooBarbaz", "oBz", 2, 9, scoreMatch * 3 + camel + gapStart + gapExtension * 3)
    check(
      .fuzzy, caseSensitive: true, "Foo/Bar/Baz", "FBB", 0, 9,
      scoreMatch * 3 + white * firstChar + delimiter * 2 + gapStart * 2 + gapExtension * 4)
    check(
      .fuzzy, caseSensitive: true, "FooBarBaz", "FBB", 0, 7,
      scoreMatch * 3 + white * firstChar + camel * 2 + gapStart * 2 + gapExtension * 2)
    check(
      .fuzzy, caseSensitive: true, "FooBar Baz", "FooB", 0, 4,
      scoreMatch * 4 + white * firstChar + white * 2 + max(camel, white))
    check(.fuzzy, caseSensitive: true, "foo-bar", "o-ba", 2, 6, scoreMatch * 4 + boundary * 3)
    check(.fuzzy, caseSensitive: true, "fooBarbaz", "oBZ", -1, -1, 0)
    check(.fuzzy, caseSensitive: true, "Foo Bar Baz", "fbb", -1, -1, 0)
    check(.fuzzy, caseSensitive: true, "fooBarbaz", "fooBarbazz", -1, -1, 0)
  }

  @Test func exactMatchNaive() {
    check(.exact, caseSensitive: true, "fooBarbaz", "oBA", -1, -1, 0)
    check(.exact, caseSensitive: true, "fooBarbaz", "fooBarbazz", -1, -1, 0)
    check(.exact, caseSensitive: false, "fooBarbaz", "oBA", 2, 5, scoreMatch * 3 + camel + consecutive)
    check(
      .exact, caseSensitive: false, "/AutomatorDocument.icns", "rdoc", 9, 13, scoreMatch * 4 + camel + consecutive * 2)
    check(
      .exact, caseSensitive: false, "/man1/zshcompctl.1", "zshc", 6, 10, scoreMatch * 4 + delimiter * (firstChar + 3))
    check(
      .exact, caseSensitive: false, "/.oh-my-zsh/cache", "zsh/c", 8, 13,
      scoreMatch * 5 + boundary * (firstChar + 3) + delimiter)
    check(.exact, caseSensitive: false, "foobar foob", "oo", 1, 3, scoreMatch * 2 + consecutive)
  }

  @Test func prefixMatch() {
    let score = scoreMatch * 3 + white * firstChar + white * 2
    check(.prefix, caseSensitive: true, "fooBarbaz", "Foo", -1, -1, 0)
    check(.prefix, caseSensitive: false, "fooBarBaz", "baz", -1, -1, 0)
    check(.prefix, caseSensitive: false, "fooBarbaz", "Foo", 0, 3, score)
    check(.prefix, caseSensitive: false, "foOBarBaZ", "foo", 0, 3, score)
    check(.prefix, caseSensitive: false, "f-oBarbaz", "f-o", 0, 3, score)
    check(.prefix, caseSensitive: false, " fooBar", "foo", 1, 4, score)
    check(.prefix, caseSensitive: false, " fooBar", " fo", 0, 3, score)
    check(.prefix, caseSensitive: false, "     fo", "foo", -1, -1, 0)
  }

  @Test func suffixMatch() {
    check(.suffix, caseSensitive: true, "fooBarbaz", "Baz", -1, -1, 0)
    check(.suffix, caseSensitive: false, "fooBarbaz", "Foo", -1, -1, 0)
    check(.suffix, caseSensitive: false, "fooBarbaz", "baz", 6, 9, scoreMatch * 3 + consecutive * 2)
    check(
      .suffix, caseSensitive: false, "fooBarBaZ", "baz", 6, 9, (scoreMatch + camel) * 3 + camel * (firstChar - 1))
    check(.suffix, caseSensitive: false, "fooBarbaz ", "baz", 6, 9, scoreMatch * 3 + consecutive * 2)
    check(.suffix, caseSensitive: false, "fooBarbaz ", "baz ", 6, 10, scoreMatch * 4 + consecutive * 2 + white)
  }

  @Test func emptyPattern() {
    check(.fuzzy, caseSensitive: true, "foobar", "", 0, 0, 0)
    check(.exact, caseSensitive: true, "foobar", "", 0, 0, 0)
    check(.prefix, caseSensitive: true, "foobar", "", 0, 0, 0)
    check(.suffix, caseSensitive: true, "foobar", "", 6, 6, 0)
  }

  @Test func normalize() {
    check(.fuzzy, caseSensitive: false, normalize: true, "Só Danço Samba", "So", 0, 2, 62)
    check(.prefix, caseSensitive: false, normalize: true, "Só Danço Samba", "So", 0, 2, 62)
    check(.exact, caseSensitive: false, normalize: true, "Só Danço Samba", "So", 0, 2, 62)
    check(.fuzzy, caseSensitive: false, normalize: true, "Só Danço Samba", "sodc", 0, 7, 97)
    for function in [Function.fuzzy, .prefix, .suffix, .exact, .equal] {
      check(function, caseSensitive: false, normalize: true, "Danço", "danco", 0, 5, 140)
    }
  }

  @Test func longString() {
    var text = String(repeating: "x", count: 65535 * 2)
    text.replaceSubrange(
      text.index(text.startIndex, offsetBy: 65535)...text.index(text.startIndex, offsetBy: 65535), with: "z")
    check(.fuzzy, caseSensitive: true, text, "zx", 65535, 65537, scoreMatch * 2 + consecutive)
  }

  @Test func equalMatch() {
    let query = FuzzyQuery("^AbC$")
    let term = query.sets[0][0]
    for (text, start, end) in [("ABC", -1, -1), ("AbC", 0, 3), ("AbC  ", 0, 3), (" AbC ", 1, 4), ("  AbC", 2, 5)] {
      let result = A.equalMatch(
        caseSensitive: term.caseSensitive, normalize: term.normalize, text: Array(text.unicodeScalars),
        pattern: term.text)
      #expect((result.start, result.end) == (start, end), "\(text)")
    }
  }

  @Test func exactTermMatchesTheBoundaryOccurrence() {
    let term = FuzzyQuery("'abc").sets[0][0]
    let result = A.exactMatch(
      caseSensitive: term.caseSensitive, normalize: term.normalize, boundary: false,
      text: Array("aabbcc abc".unicodeScalars), pattern: term.text)
    #expect((result.start, result.end) == (7, 10))
  }
}

@Suite struct FuzzyQueryParsingTests {
  @Test func parsesExtendedTerms() {
    let sets = FuzzyQuery("aaa 'bbb ^ccc ddd$ !eee !'fff !^ggg !hhh$ | ^iii$ ^xxx | 'yyy | zzz$ | !ZZZ |").sets
    let shape = sets.map { $0.map { "\($0.kind)\($0.inverse ? "!" : "")" } }
    #expect(
      shape == [
        ["fuzzy"], ["exact"], ["prefix"], ["suffix"], ["exact!"], ["fuzzy!"], ["prefix!"], ["suffix!", "equal"],
        ["prefix", "exact", "suffix", "exact!"],
      ])
    #expect(sets[..<8].allSatisfy { $0[0].text.count == 3 })
  }

  @Test func dropsEmptyTerms() {
    #expect(FuzzyQuery("' ^ !' !^").isEmpty)
  }

  @Test func isSmartCase() {
    #expect(FuzzyQuery("abc").sets[0][0].caseSensitive == false)
    #expect(FuzzyQuery("Abc").sets[0][0].caseSensitive == true)
  }

  @Test func keepsEscapedSpaces() {
    #expect(String(String.UnicodeScalarView(FuzzyQuery("a\\ b").sets[0][0].text)) == "a b")
  }
}

@Suite struct FzfFallbackTests {
  @Test func backwardScanShortensTheMatch() {
    let result = FzfAlgorithm.fuzzyMatchV1(
      caseSensitive: false, normalize: false, text: Array("foobar fb".unicodeScalars),
      pattern: Array("fb".unicodeScalars))
    #expect((result.start, result.end) == (0, 4))
    #expect(
      result.score
        == FzfAlgorithm.scoreMatch * 2 + FzfAlgorithm.bonusBoundaryWhite * FzfAlgorithm.bonusFirstCharMultiplier
        + FzfAlgorithm.scoreGapStart + FzfAlgorithm.scoreGapExtension)
  }

  @Test func longTextsUseTheLinearMatch() {
    let text = String(repeating: "x", count: 30000) + " Minímal example"
    let result = FzfAlgorithm.fuzzyMatchV2(
      caseSensitive: false, normalize: true, text: Array(text.unicodeScalars), pattern: Array("minim".unicodeScalars))
    #expect((result.start, result.end, result.score) == (30001, 30006, 140))
  }
}
