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

  @Test func flaggedClipsAreSecrets() {
    var entry = ClipboardEntry(text: "https://github.com/o/r/pull/1", date: now)
    entry.secret = ["github-pat"]
    #expect(entry.kind == .secret)
    #expect(ClipboardKind.secret.title == "Secrets")
  }

  @Test func scansTheDirectoryWithARedactedJSONReport() {
    #expect(ClipboardScan.gitleaksArguments(directory: "/d").prefix(2) == ["dir", "/d"])
    #expect(ClipboardScan.gitleaksArguments(directory: "/d").contains("--redact"))
  }
}
