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
        .snippets.first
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

@Suite struct ClipboardKindTests {
  private let date = Date(timeIntervalSince1970: 0)

  @Test func tellsTextImagesAndFilesApart() {
    #expect(ClipboardEntry(text: "a", date: date).kind == .text)
    #expect(ClipboardEntry.redacted(date: date, app: nil).kind == .text)
    #expect(ClipboardEntry.image(at: "/i/a.png", width: 1, height: 1, date: date, app: nil).kind == .image)
    #expect(ClipboardEntry.files(["/a"], date: date, app: nil).kind == .files)
    #expect(ClipboardEntry(text: "someone@example.com", date: date).kind == .email)
    #expect(ClipboardEntry(text: "https://example.com/a\n", date: date).kind == .url)
    #expect(ClipboardEntry(text: "see https://example.com", date: date).kind == .text)
  }

  @Test func listsPullRequestsAndJiraIssuesInTheURLsTabToo() {
    let pullRequest = ClipboardEntry(
      text: "https://github.com/o/r/pull/1", date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
    let jira = ClipboardEntry(text: "ABC-1", date: date, jiraIssue: ClipJiraIssue(key: "ABC-1", url: "u"))
    let text = ClipboardEntry(text: "a", date: date)
    #expect(pullRequest.isListed(in: .url) && pullRequest.isListed(in: .pullRequest))
    #expect(jira.isListed(in: .url) && jira.isListed(in: .jira))
    #expect(!text.isListed(in: .url) && text.isListed(in: nil) && text.isListed(in: .text))
    #expect(!pullRequest.isListed(in: .text))
  }

  @Test func alertTextShowsTheFirstLineAndHowManyMore() {
    #expect(ClipboardEntry(text: "hello", date: date).alertText() == "Copied: hello")
    #expect(ClipboardEntry(text: "\n  a\nb\nc", date: date).alertText() == "Copied: a (+3 more lines)")
    #expect(ClipboardEntry(text: "a\nb", date: date).alertText() == "Copied: a (+1 more line)")
    #expect(ClipboardEntry(text: "abcdef", date: date).alertText(limit: 3) == "Copied: abc…")
    #expect(
      ClipboardEntry.image(at: "/i.png", width: 4, height: 2, date: date, app: nil).alertText() == "Copied: Image 4×2")
    #expect(ClipboardEntry.redacted(date: date, app: nil).alertText() == "Copied a secret, not recorded")
  }

  @Test func aSlackLinkIsListedInTheSlackTabGroupedByMessage() {
    let link = "https://acme.slack.com/archives/C123/p1700000000000100"
    let entry = ClipboardEntry(text: link + "?thread_ts=1700000000.000100&cid=C123", date: date)
    #expect(entry.kind == .slack)
    #expect(entry.isListed(in: .slack))
    #expect(entry.isListed(in: .url))
    #expect(entry.groupKey == "slack:" + link)
    #expect(ClipboardEntry(text: "see " + link, date: date).kind == .text)
  }

  @Test func aLinkLongerThanTheLinkLimitIsText() {
    let link = "https://acme.slack.com/archives/C123/p1?" + String(repeating: "a", count: ClipboardEntry.linkLimit)
    #expect(ClipboardEntry(text: link, date: date).kind == .text)
  }

  @Test func tabsStartWithAllThenEachKind() {
    #expect(
      ClipboardKind.tabs == [
        "All", "Text", "Rich Text", "URLs", "GitHub", "Jira", "Confluence", "Slack", "Emails", "Dictations", "Images",
        "Files", "Secrets", "Automatic",
      ])
    #expect(ClipboardKind.ofTab(0) == nil)
    #expect(ClipboardKind.ofTab(2) == .richText)
    #expect(ClipboardKind.ofTab(3) == .url)
    #expect(ClipboardKind.ofTab(8) == .email)
    #expect(ClipboardKind.ofTab(9) == .dictation)
    #expect(ClipboardKind.ofTab(13) == .automatic)
    #expect(ClipboardKind.ofTab(14) == nil)
  }

  @Test func listsAnEntryNailgunAddedInItsKindsTabAndTheAutomaticTab() {
    var history = ClipboardHistory(size: 10)
    history.record(ClipboardEntry(text: "copied", date: date))
    history.recordBelowLatest(ClipboardEntry(text: "https://example.com/page", date: date))
    let added = history.entries[1]
    #expect(added.isAutomatic)
    #expect(added.isListed(in: .url))
    #expect(added.isListed(in: .automatic))
    #expect(!history.entries[0].isListed(in: .automatic))
  }

  @Test func listsADictationInItsOwnTabAndKeepsItsMark() throws {
    let entry = ClipboardEntry(text: "Open Herdr", date: Date(timeIntervalSince1970: 0), dictated: true)
    #expect(entry.kind == .dictation)
    #expect(entry.isListed(in: .dictation))
    #expect(!entry.isListed(in: .text))
    let decoded = try JSONDecoder().decode(ClipboardEntry.self, from: JSONEncoder().encode(entry))
    #expect(decoded.dictated)
  }
}

@Suite struct ClipboardHistoryTests {
  private let date = Date(timeIntervalSince1970: 0)

  @Test func recentTextsSkipsRedactedImagesAndFiles() {
    let history = ClipboardHistory(
      entries: [
        ClipboardEntry(text: "a", date: date), .redacted(date: date, app: nil),
        .image(at: "/i.png", width: 1, height: 1, date: date, app: nil), ClipboardEntry(text: "b", date: date),
        ClipboardEntry(text: "c", date: date),
      ], size: 10)
    #expect(history.recentTexts(limit: 2) == ["a", "b"])
  }

  @Test func recordsTheMostRecentFirstWithoutDuplicates() {
    var history = ClipboardHistory(size: 3)
    for text in ["a", "b", "a"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    #expect(history.entries.map(\.text) == ["a", "b"])
  }

  @Test func recordsBelowTheLatestEntryWithoutDuplicates() {
    var history = ClipboardHistory(size: 5)
    for text in ["c", "b", "a"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    history.recordBelowLatest(ClipboardEntry(text: "c", date: date))
    #expect(history.entries.map(\.text) == ["a", "c", "b"])
  }

  @Test func recordsBelowTheLatestNothingWhenTheLatestIsTheSame() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "a", date: date))
    let changed = history.recordBelowLatest(ClipboardEntry(text: "a", date: date))
    #expect(!changed)
  }

  @Test func recordsBelowTheLatestFirstInAnEmptyHistory() {
    var history = ClipboardHistory(size: 5)
    history.recordBelowLatest(ClipboardEntry(text: "a", date: date))
    #expect(history.entries.map(\.text) == ["a"])
  }

  @Test func dropsTheOldestPastItsSizeAndIgnoresBlankTexts() {
    var history = ClipboardHistory(size: 2)
    for text in ["a", "b", "c", " \n"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    #expect(history.entries.map(\.text) == ["c", "b"])
  }

  @Test func redactsConcealedContentAndExceptionApps() {
    #expect(
      ClipboardHistory.decision(
        types: ["org.nspasteboard.ConcealedType"], app: nil, exceptions: ClipboardExceptions()) == .redact)
    #expect(
      ClipboardHistory.decision(
        types: ["public.utf8-plain-text"], app: "com.1password.1password",
        exceptions: ClipboardExceptions(apps: ["com.1password.1password"])) == .redact)
    #expect(
      ClipboardHistory.decision(
        types: ["public.utf8-plain-text"], app: "com.apple.Safari", exceptions: ClipboardExceptions()) == .record)
  }

  @Test func redactsTheExceptionPasteboardTypesFromAnyApp() {
    let exceptions = ClipboardExceptions(types: ["com.agilebits.onepassword"])
    #expect(
      ClipboardHistory.decision(
        types: ["public.utf8-plain-text", "com.agilebits.onepassword"], app: "com.apple.Safari",
        exceptions: exceptions) == .redact)
  }

  @Test func skipsTransientAndAutoGeneratedContent() {
    for type in ["org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
      #expect(ClipboardHistory.decision(types: [type], app: nil, exceptions: ClipboardExceptions()) == .skip)
    }
  }

  @Test func keepsOnlyTheLatestRedactedEntryApartFromACopiedRedactedWord() {
    var history = ClipboardHistory(size: 5)
    history.record(.redacted(date: date, app: "a"))
    history.record(ClipboardEntry(text: ClipboardEntry.redactedText, date: date))
    history.record(.redacted(date: date.addingTimeInterval(1), app: "b"))
    #expect(history.entries.map(\.redacted) == [true, false])
    #expect(history.entries.first?.app == "b")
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

  @Test func tellsEmailAddressesApart() {
    #expect(ClipboardEntry(text: " team-eng@googlegroups.com\n", date: date).isEmailAddress)
    #expect(ClipboardEntry(text: "a@nesto.ca, b.c+d@example.co.uk; e@x.io", date: date).isEmailAddress)
    #expect(!ClipboardEntry(text: "write to a@nesto.ca", date: date).isEmailAddress)
    #expect(!ClipboardEntry(text: "@handle", date: date).isEmailAddress)
    #expect(!ClipboardEntry.files(["/tmp/a@b.com"], date: date, app: nil).isEmailAddress)
  }

  @Test func keepsEmailAddressesPastItsSize() {
    var history = ClipboardHistory(size: 2)
    for text in ["group@googlegroups.com", "a", "b", "c"] {
      history.record(ClipboardEntry(text: text, date: date))
    }
    #expect(history.entries.map(\.text) == ["c", "b", "group@googlegroups.com"])
  }

  @Test func keepsEmailAddressesPastItsMaxAge() {
    var history = ClipboardHistory(size: 10, maxAge: 60)
    history.record(ClipboardEntry(text: "group@googlegroups.com", date: date))
    history.record(ClipboardEntry(text: "old", date: date))
    history.prune(now: date.addingTimeInterval(120))
    #expect(history.entries.map(\.text) == ["group@googlegroups.com"])
  }

  @Test func keepsAnEmailAddressOnceWhateverItsPage() {
    var history = ClipboardHistory(size: 10)
    let first = ClipSource(title: "Inbox", url: "https://mail.example.com/1")
    let second = ClipSource(title: "Thread", url: "https://mail.example.com/2")
    history.record(ClipboardEntry(text: "someone@example.com", date: date, source: first))
    history.record(ClipboardEntry(text: "note", date: date))
    history.record(ClipboardEntry(text: "someone@example.com", date: date, source: second))
    #expect(history.entries.map(\.text) == ["someone@example.com", "note"])
    #expect(history.entries.first?.source == second)
  }

  @Test func keepsEmailAddressesWhenReadPastItsSize() {
    let entries = ["a", "b@example.com", "c"].map { ClipboardEntry(text: $0, date: date) }
    #expect(ClipboardHistory(entries: entries, size: 1).entries.map(\.text) == ["a", "b@example.com"])
  }

  @Test func removesTheEntriesOfExceptionApps() {
    var history = ClipboardHistory(size: 10)
    history.record(ClipboardEntry(text: "password", date: date, app: "com.1password.1password"))
    history.record(ClipboardEntry(text: "note", date: date, app: "com.apple.Notes"))
    let removed = history.removeExceptions(ClipboardExceptions(apps: ["com.1password.1password"]))
    #expect(removed)
    #expect(history.entries.map(\.text) == ["note"])
  }

  @Test func removesAnEntryIncludingARedactedOne() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "a", date: date))
    history.record(.redacted(date: date, app: "x"))
    history.remove(.redacted(date: date, app: "x"))
    #expect(history.entries.map(\.text) == ["a"])
  }

  @Test func removesTheEntriesCopiedSinceADate() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "old", date: date))
    history.record(ClipboardEntry(text: "new", date: date.addingTimeInterval(600)))
    #expect(history.removeCopied(since: date.addingTimeInterval(300)) == 1)
    #expect(history.entries.map(\.text) == ["old"])
    #expect(history.removeCopied(since: .distantPast) == 1)
    #expect(history.entries.isEmpty)
  }

  @Test func mergesACopyIntoThePreviousOne() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "first", date: date))
    history.record(ClipboardEntry(text: "second", date: date.addingTimeInterval(1)))
    let merged = history.merge(ClipboardEntry(text: "second", date: date.addingTimeInterval(2)))
    #expect(merged == "first\nsecond")
    #expect(history.entries.map(\.text) == ["first\nsecond"])
  }

  @Test func mergesEvenBeforeTheFirstCopyWasRecordedAndSkipsRedactedEntries() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "first", date: date))
    history.record(.redacted(date: date, app: "x"))
    #expect(history.merge(ClipboardEntry(text: "second", date: date)) == "first\nsecond")
    #expect(history.entries.map(\.text) == ["first\nsecond", ClipboardEntry.redactedText])
  }

  @Test func recordsACopyWithNothingToMergeInto() {
    var history = ClipboardHistory(size: 5)
    #expect(history.merge(ClipboardEntry(text: "only", date: date)) == nil)
    #expect(history.entries.map(\.text) == ["only"])
  }

  @Test func keepsTwoImagesOfTheSameSizeAndDropsACopiedAgainOne() {
    var history = ClipboardHistory(size: 5)
    history.record(.image(at: "/i/a.png", width: 2, height: 2, date: date, app: nil))
    history.record(.image(at: "/i/b.png", width: 2, height: 2, date: date, app: nil))
    history.record(.image(at: "/i/a.png", width: 2, height: 2, date: date, app: nil))
    #expect(history.entries.compactMap(\.image) == ["/i/a.png", "/i/b.png"])
  }

  @Test func listsTheImageAndHTMLFilesNoEntryRefersTo() {
    var history = ClipboardHistory(size: 5)
    history.record(.image(at: "/i/a.png", width: 2, height: 2, date: date, app: nil))
    history.record(ClipboardEntry(text: "t", date: date, html: "/h/a.html"))
    #expect(
      history.unreferencedFiles(in: ["/i/a.png", "/i/old.png", "/h/a.html", "/h/old.html"])
        == ["/i/old.png", "/h/old.html"])
  }

  @Test func groupsTextsCopiedWithHTMLAsRichText() {
    #expect(ClipboardEntry(text: "t", date: date, html: "/h/a.html").kind == .richText)
    #expect(ClipboardEntry(text: "t", date: date).kind == .text)
  }

  @Test func labelsOneClipOfEachKind() {
    #expect(
      ClipboardKind.allCases.map(\.label) == [
        "Text", "Rich Text", "URL", "Pull Request", "Jira Issue", "Confluence Page", "Slack Link", "Email", "Dictation",
        "Image", "Files", "Possible Secret", "Automatic",
      ])
  }

  @Test func alertsARichTextCopyLikeAText() {
    #expect(ClipboardEntry(text: "a\nb", date: date, html: "/h/a.html").alertText() == "Copied: a (+1 more line)")
  }

  @Test func savesTheHTMLPathOfAnEntry() throws {
    let path = NSTemporaryDirectory() + "nailgun-history-\(UUID().uuidString).yaml"
    defer { try? FileManager.default.removeItem(atPath: path) }
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "t", date: date, html: "/h/a.html"))
    try history.write(path: path)
    #expect(ClipboardHistory.read(path: path, size: 5).entries.first?.html == "/h/a.html")
  }

  @Test func neverMergesIntoOrFromFilesOrImages() {
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "text", date: date))
    history.record(.files(["/a"], date: date, app: nil))
    #expect(history.merge(ClipboardEntry(text: "more", date: date)) == "text\nmore")
    #expect(history.merge(.files(["/b"], date: date, app: nil)) == nil)
  }

  @Test func keepsTheRedactedEntriesOfExceptionApps() {
    var history = ClipboardHistory(size: 10)
    history.record(.redacted(date: date, app: "com.1password.1password"))
    let removed = history.removeExceptions(ClipboardExceptions(apps: ["com.1password.1password"]))
    #expect(!removed)
    #expect(history.entries.map(\.redacted) == [true])
  }

  @Test func savesAndReadsItsEntries() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/clipboard.yaml"
    defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
    var history = ClipboardHistory(size: 5)
    history.record(ClipboardEntry(text: "secret", date: date, app: "x"))
    try history.write(path: path)
    #expect(ClipboardHistory.read(path: path, size: 5) == history)
    let permissions =
      try FileManager.default.attributesOfItem(atPath: ClipboardDatabase.path(for: path))[.posixPermissions] as? Int
    #expect(permissions == 0o600)
  }
}
