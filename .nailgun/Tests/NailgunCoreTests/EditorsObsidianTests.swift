import Foundation
import Testing

@testable import NailgunCore

@Suite struct EditorsObsidianTests {
  private let zone = TimeZone(identifier: "America/Toronto")!
  private var time: Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 11
    components.day = 17
    components.hour = 8
    components.minute = 19
    components.second = 19
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    return calendar.date(from: components)!
  }
  private let prefix = "2026-11-17T08-19-19 - "

  private func name(_ title: String) -> String {
    return ObsidianDraft.fileName(time: time, title: title, timeZone: zone)
  }

  @Test func fileNameStartsWithTheLocalDateTimeWithDashes() {
    #expect(name("Hello") == prefix + "Hello.md")
  }

  @Test func fileNameReplacesCharactersObsidianForbids() {
    #expect(name("Brave Browser — a/b: c [d] #e?") == prefix + "Brave Browser — a b c d e.md")
  }

  @Test func fileNameFallsBackToDraftWithoutATitle() {
    #expect(name(" :/ ") == prefix + "Draft.md")
  }

  @Test func fileNameTruncatesLongTitlesOnACharacterBoundary() {
    #expect(name(String(repeating: "é", count: 150)) == prefix + String(repeating: "é", count: 100) + ".md")
  }

  @Test func fileNameDropsLeadingDots() {
    #expect(name("..hidden") == prefix + "hidden.md")
  }

  @Test func contentLinksToTheURL() {
    #expect(
      ObsidianDraft.content(title: "A [b]", url: "https://e.com/a b)") == "[A \\[b\\]](https://e.com/a%20b%29)\n\n")
  }

  @Test func newNoteURLEncodesEveryValueAndDropsTheExtension() {
    let url = ObsidianDraft.newNoteURL(vault: "Work", path: "Message Drafts/a+b & c.md", content: "[x](y)\n\n")
    #expect(
      url?.absoluteString
        == "obsidian://new?vault=Work&file=Message%20Drafts%2Fa%2Bb%20%26%20c&content=%5Bx%5D%28y%29%0A%0A")
  }

  @Test func contentIsEmptyWithoutAURL() {
    #expect(ObsidianDraft.content(title: "iTerm2 — zsh", url: nil) == "")
  }

  @Test func parsesTheActiveFile() {
    let file = ObsidianFile.parse(
      output: #"=> {"title":"Note","path":"/v/Note.md","line":3,"endLine":5}"# + "\n")
    #expect(file == ObsidianFile(title: "Note", path: "/v/Note.md", line: 3, endLine: 5))
  }

  @Test func parsesNoActiveFile() {
    #expect(ObsidianFile.parse(output: "=> null") == nil)
    #expect(ObsidianFile.parse(output: "Error: not running") == nil)
  }
}
