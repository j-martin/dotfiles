import Foundation
import Testing

@testable import NailgunCore

@Suite struct ClipboardScanTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func readsTheFindingsPerClipFromTheReport() {
    let report = Data(
      #"""
      [{"File": "/tmp/scan/3", "RuleID": "github-pat"}, {"File": "/tmp/scan/0", "RuleID": "private-key"},
       {"File": "/tmp/scan/3", "RuleID": "generic-api-key"}, {"File": "/tmp/scan/3", "RuleID": "github-pat"},
       {"File": "/tmp/scan/notes.txt", "RuleID": "x"}]
      """#.utf8)
    #expect(
      ClipboardScan.findings(report: report) == [
        ClipboardFinding(index: 0, rules: ["private-key"]),
        ClipboardFinding(index: 3, rules: ["github-pat", "generic-api-key"]),
      ])
    #expect(ClipboardScan.findings(report: Data("not json".utf8)).isEmpty)
  }

  @Test func splitsTheRecentClipsFromTheOlderOnes() {
    let entries = [
      ClipboardEntry(text: "a", date: now.addingTimeInterval(-60)),
      ClipboardEntry(text: "b", date: now.addingTimeInterval(-3 * 86_400)),
    ]
    let findings = [
      ClipboardFinding(index: 0, rules: ["x"]), ClipboardFinding(index: 1, rules: ["y"]),
      ClipboardFinding(index: 9, rules: ["z"]),
    ]
    let (recent, older) = ClipboardScan.split(findings, entries: entries, now: now)
    #expect(recent.map(\.index) == [0])
    #expect(older.map(\.index) == [1])
  }

  @Test func leavesEmailAddressesOutOfTheFindings() {
    let entries = [
      ClipboardEntry(text: "group@googlegroups.com", date: now),
      ClipboardEntry(text: "ghp_secret", date: now),
    ]
    let findings = [ClipboardFinding(index: 0, rules: ["x"]), ClipboardFinding(index: 1, rules: ["y"])]
    #expect(ClipboardScan.split(findings, entries: entries, now: now).recent.map(\.index) == [1])
  }

  @Test func masksThePreview() {
    #expect(ClipboardScan.maskedPreview("ghp_aB3dE6fG9hJ\nmore") == "ghp_aB… (20 characters)")
  }

  @Test func scansTheDirectoryWithARedactedJSONReport() {
    #expect(ClipboardScan.gitleaksArguments(directory: "/d").prefix(2) == ["dir", "/d"])
    #expect(ClipboardScan.gitleaksArguments(directory: "/d").contains("--redact"))
  }
}
