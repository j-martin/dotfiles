import Foundation
import Testing

@testable import NailgunCore

@Suite struct TypingBufferTests {
  private let library = SnippetLibrary(snippets: [Snippet(trigger: ";lgtm ", text: "Looks good")])

  private func type(_ text: String, into buffer: inout TypingBuffer) -> Snippet? {
    var match: Snippet? = nil
    for character in text {
      match =
        buffer.type(keyCode: 0, characters: String(character), hasModifiers: false, library: library, vim: false)?
        .snippet
        ?? match
    }
    return match
  }

  @Test func returnsTheSnippetOnceItsTriggerIsTypedAndForgetsTheText() {
    var buffer = TypingBuffer()
    #expect(type("ok ;lgtm ", into: &buffer)?.text == "Looks good")
    #expect(buffer.text.isEmpty)
  }

  @Test func deleteRemovesTheLastCharacter() {
    var buffer = TypingBuffer()
    _ = type(";lgtx", into: &buffer)
    _ = buffer.type(
      keyCode: TypingBuffer.deleteKeyCode, characters: "\u{7F}", hasModifiers: false, library: library, vim: false)
    #expect(type("m ", into: &buffer) != nil)
  }

  @Test func modifiersAndCursorKeysResetTheText() {
    var buffer = TypingBuffer()
    _ = type(";lg", into: &buffer)
    _ = buffer.type(keyCode: 123, characters: "", hasModifiers: false, library: library, vim: false)
    #expect(type("tm ", into: &buffer) == nil)
    _ = type(";lg", into: &buffer)
    _ = buffer.type(keyCode: 0, characters: "a", hasModifiers: true, library: library, vim: false)
    #expect(type("tm ", into: &buffer) == nil)
  }

  @Test func keepsOnlyTheLongestTriggerAndTheCharacterBeforeIt() {
    var buffer = TypingBuffer()
    _ = type("a long sentence", into: &buffer)
    #expect(buffer.text == "entence")
  }
}

@Suite struct ClipboardHistoryTests {
  private let date = Date(timeIntervalSince1970: 0)

  @Test func recordsTheMostRecentFirstWithoutDuplicates() {
    var history = ClipboardHistory(size: 3)
    for text in ["a", "b", "a"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    #expect(history.entries.map(\.text) == ["a", "b"])
  }

  @Test func dropsTheOldestPastItsSizeAndIgnoresBlankTexts() {
    var history = ClipboardHistory(size: 2)
    for text in ["a", "b", "c", " \n"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    #expect(history.entries.map(\.text) == ["c", "b"])
  }

  @Test func ignoresConcealedContentAndIgnoredApps() {
    #expect(
      ClipboardHistory.isIgnored(types: ["org.nspasteboard.ConcealedType"], app: nil, exceptions: ClipboardExceptions())
    )
    #expect(
      ClipboardHistory.isIgnored(
        types: ["public.utf8-plain-text"], app: "com.1password.1password",
        exceptions: ClipboardExceptions(apps: ["com.1password.1password"])))
    #expect(
      !ClipboardHistory.isIgnored(
        types: ["public.utf8-plain-text"], app: "com.apple.Safari", exceptions: ClipboardExceptions()))
  }

  @Test func ignoresTheExceptionPasteboardTypesFromAnyApp() {
    let exceptions = ClipboardExceptions(types: ["com.agilebits.onepassword"])
    #expect(
      ClipboardHistory.isIgnored(
        types: ["public.utf8-plain-text", "com.agilebits.onepassword"], app: "com.apple.Safari", exceptions: exceptions)
    )
  }

  @Test func dropsEntriesOlderThanItsMaxAge() {
    let day: TimeInterval = 24 * 60 * 60
    var history = ClipboardHistory(size: 10, maxAge: 7 * day)
    history.record(ClipboardEntry(text: "old", date: date))
    history.record(ClipboardEntry(text: "recent", date: date.addingTimeInterval(6 * day)))
    #expect(history.entries.map(\.text) == ["recent", "old"])
    let pruned = history.prune(now: date.addingTimeInterval(8 * day))
    #expect(pruned)
    #expect(history.entries.map(\.text) == ["recent"])
    let prunedAgain = history.prune(now: date.addingTimeInterval(8 * day))
    #expect(!prunedAgain)
  }

  @Test func removesTheEntriesOfExceptionApps() {
    var history = ClipboardHistory(size: 10)
    history.record(ClipboardEntry(text: "password", date: date, app: "com.1password.1password"))
    history.record(ClipboardEntry(text: "note", date: date, app: "com.apple.Notes"))
    let removed = history.removeExceptions(ClipboardExceptions(apps: ["com.1password.1password"]))
    #expect(removed)
    #expect(history.entries.map(\.text) == ["note"])
  }

  @Test func savesAndReadsItsEntries() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/clipboard.yaml"
    defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "secret", date: date, app: "x"))
    try history.write(path: path)
    #expect(ClipboardHistory.read(path: path, size: 5) == history)
    let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
  }
}
