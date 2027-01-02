import Foundation
import Testing

@testable import NailgunCore

@Suite struct ClipKeyActionTests {
  private let date = Date(timeIntervalSince1970: 0)

  private func pullRequest(_ text: String = "https://github.com/o/r/pull/1") -> ClipboardEntry {
    return ClipboardEntry(
      text: text, date: date,
      pullRequest: ClipPullRequest(repository: "o/r", number: 1, title: "t", author: "a", state: "Open"))
  }

  @Test func shortcutsAreUnique() {
    let shortcuts = ClipKeyAction.allCases.map(\.shortcut)
    #expect(Set(shortcuts).count == shortcuts.count)
  }

  @Test func shortcutsShowTheirModifiers() {
    #expect(
      ClipKeyAction.allCases.map(\.shortcut) == [
        "⌘⏎", "⌘S", "⌘I", "⌘M", "⌘L", "⌘O", "⌘E", "⌘R", "⇧⌘C", "⇧⌘S", "⇧⌘D", "⌘B",
      ])
  }

  @Test func aPullRequestWithSeveralCopiesPicksOneOfThem() {
    #expect(
      ClipKeyAction.applying(to: pullRequest(), copies: 3) == [
        .pickCopies, .space, .intake, .pasteAs, .link, .open, .remind, .save,
      ])
  }

  @Test func aTextGoesToTheOtherMachinesOnlyWithAMesh() {
    let text = ClipboardEntry(text: "a", date: date)
    #expect(ClipKeyAction.sendToMachines.applies(to: text, mesh: true))
    #expect(!ClipKeyAction.sendToMachines.applies(to: text))
    #expect(!ClipKeyAction.sendToMachines.applies(to: .redacted(date: date, app: nil), mesh: true))
    #expect(
      !ClipKeyAction.sendToMachines.applies(to: ClipboardEntry(text: "", date: date, image: "/a.png"), mesh: true))
    #expect(ClipKeyAction.hints(for: text, mesh: true).last == "⌘B sends to every machine's clipboard")
  }

  @Test func aTextOrImageClipTakesAReminder() {
    #expect(ClipKeyAction.remind.applies(to: pullRequest()))
    #expect(!ClipKeyAction.remind.applies(to: .redacted(date: date, app: nil)))
    #expect(ClipKeyAction.remind.applies(to: ClipboardEntry(text: "", date: date, image: "/a.png")))
    #expect(!ClipKeyAction.remind.applies(to: ClipboardEntry(text: "a", date: date, files: ["/a"])))
  }

  @Test func onlyAClipWithAPageOrTitleTakesAMarkdownLink() {
    #expect(ClipKeyAction.link.applies(to: pullRequest()))
    #expect(!ClipKeyAction.link.applies(to: ClipboardEntry(text: "hello", date: date)))
  }

  @Test func aSingleCopyHasNoCopiesToPick() {
    #expect(!ClipKeyAction.pickCopies.applies(to: pullRequest()))
  }

  @Test func hintsFollowTheTable() {
    #expect(
      ClipKeyAction.hints(for: pullRequest(), copies: 2) == [
        "⌘⏎ picks one of its 2 copies", "⌘S space…", "⌘I starts work from it (intake)", "⌘M pastes as…",
        "⌘L pastes as a Markdown link",
        "⌘O opens in the browser", "⌘R adds a reminder…",
        "⇧⌘S saves as a snippet",
      ])
  }

  @Test func theAlertOfATextCopyOffersTheSpaceIntakeAndReminderActions() {
    #expect(ClipKeyAction.alertActions(for: pullRequest()) == [.space, .intake, .remind])
  }

  @Test func theAlertKeysWorkInSlackAndChromiumBrowsersOnly() {
    for app in ["com.tinyspeck.slackmacgap", "com.brave.Browser", "com.google.Chrome", "com.brave.Browser.app.abc"] {
      #expect(ClipKeyAction.alertKeysWork(inApp: app))
    }
    for app in ["org.gnu.Emacs", "com.apple.Safari", "com.brave.BrowserX", nil] {
      #expect(!ClipKeyAction.alertKeysWork(inApp: app))
    }
  }

  @Test func theAlertOfACopyInHerdrOnlyPromptsAnAgent() {
    let entry = ClipboardEntry(text: "a selection", date: date)
    #expect(ClipKeyAction.alertActions(for: entry, inApp: ClipKeyAction.herdr) == [.prompt])
    #expect(ClipKeyAction.alertKeysWork(inApp: ClipKeyAction.herdr))
    #expect(
      ClipKeyAction.alertMessage(for: entry, inApp: ClipKeyAction.herdr)
        == "Copied: a selection\n⌘I prompts an agent with it")
    #expect(!ClipKeyAction.allCases.contains(.prompt))
  }

  @Test func theAlertOfASecretOffersNoAction() {
    #expect(ClipKeyAction.alertActions(for: .redacted(date: date, app: nil)).isEmpty)
  }

  @Test func theAlertMessageShowsTheHintsOnTheirOwnLine() {
    #expect(
      ClipKeyAction.alertMessage(for: ClipboardEntry(text: "hello", date: date))
        == "Copied: hello\n⌘S space… · ⌘I starts work from it (intake) · ⌘R adds a reminder…")
  }

  @Test func theAlertMessageOfASecretHasNoHint() {
    #expect(ClipKeyAction.alertMessage(for: .redacted(date: date, app: nil)) == "Copied a secret, not recorded")
  }

  @Test func anImagePromptsAnAgentOpensInPreviewAndCopiesItsPath() {
    let entry = ClipboardEntry(text: "Image", date: date, image: "/a.png")
    #expect(
      ClipKeyAction.hints(for: entry) == [
        "⌘S space…", "⌘O opens in Preview", "⌘E annotates in Preview, an arrow placed", "⌘R adds a reminder…",
        "⇧⌘C copies the paths",
      ])
  }

  @Test func theAlertOfAnImageOpensAnnotatesOrRemindsOfItInAnyApp() {
    let entry = ClipboardEntry(text: "Image", date: date, image: "/a.png")
    #expect(ClipKeyAction.alertActions(for: entry, inApp: "org.gnu.Emacs") == [.open, .markup, .remind])
    #expect(ClipKeyAction.alertKeysWork(for: entry, inApp: "org.gnu.Emacs"))
    #expect(!ClipKeyAction.alertKeysWork(for: ClipboardEntry(text: "x", date: date), inApp: "org.gnu.Emacs"))
  }

  @Test func filesOpenAndCopyTheirPaths() {
    let entry = ClipboardEntry(text: "a", date: date, files: ["/a", "/b"])
    #expect(ClipKeyAction.hints(for: entry) == ["⌘O opens", "⇧⌘C copies the paths"])
  }

  @Test func aSecretDeletesAllTheSecretsWhereverItIsListed() {
    var entry = ClipboardEntry(text: "token", date: date)
    entry.secret = ["generic-api-key"]
    #expect(ClipKeyAction.deleteSecrets.applies(to: entry))
  }

  @Test func aRedactedClipHasNoAction() {
    #expect(ClipKeyAction.applying(to: ClipboardEntry(text: "x", date: date, redacted: true)).isEmpty)
  }

  @Test func copiesGroupThePagesOfTheSamePullRequest() {
    let entries = [
      pullRequest(), ClipboardEntry(text: "hello", date: date), pullRequest("https://github.com/o/r/pull/1/changes"),
    ]
    #expect(ClipKeyAction.copies(in: entries)["github:o/r#1"]?.map(\.text) == [entries[0].text, entries[2].text])
  }
}
