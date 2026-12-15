import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceCdTests {
  private let space = Space(
    path: "/spaces/20261215-PLT-1-fix-login",
    config: SpaceConfig(
      repos: [
        SpaceRepo(path: "api-plt-1", repo: "~/src/github.com/org/api", branch: "feat/PLT-1/fix-login"),
        SpaceRepo(path: "infra-plt-1", repo: "~/src/github.com/org/infra"),
      ],
      prs: [
        SpacePullRequest(
          url: "https://github.com/org/api/pull/12", state: "open", title: "Fix the login",
          branch: "feat/PLT-1/fix-login"),
        SpacePullRequest(url: "https://github.com/org/web/pull/3", state: "merged", branch: "feat/PLT-1/fix-login"),
      ]))

  @Test func listsTheRootFirstThenTheReposByNameOnly() {
    let choices = SpaceCd.choices(in: space)
    #expect(
      choices.map(\.path) == [
        "/spaces/20261215-PLT-1-fix-login", "/spaces/20261215-PLT-1-fix-login/api-plt-1",
        "/spaces/20261215-PLT-1-fix-login/infra-plt-1",
      ])
    #expect(choices.map(\.label) == ["⏎ PLT-1-fix-login (the space root)", "api-plt-1", "infra-plt-1"])
    #expect(choices[0].key == SpaceCd.rootKey(of: space))
  }

  @Test func detailsShowTheTrackingPRLastCommitAndChanges() {
    let outputs = [
      "status": "## feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]\n M Sources/a.swift\n?? b.txt",
      "log": "abc1234 Fix the login (2 hours ago, Jo)",
    ]
    let details = SpaceCd.details(of: space, choice: 1, herdr: nil) { arguments, _ in outputs[arguments[0]] }
    let lines = details.components(separatedBy: "\n")
    #expect(lines.contains("Branch: feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]"))
    #expect(lines.contains("PR: #12 open: Fix the login"))
    #expect(lines.contains("    https://github.com/org/api/pull/12"))
    #expect(lines.contains("Last commit: abc1234 Fix the login (2 hours ago, Jo)"))
    #expect(lines.suffix(3) == ["Changes (2):", "   M Sources/a.swift", "  ?? b.txt"])
    let overview = SpaceCd.details(of: space, choice: 0, herdr: nil) { arguments, _ in outputs[arguments[0]] }
    #expect(overview.contains("  api-plt-1  ⎇ feat/PLT-1/fix-login [ahead 1] · #12 open · 2 changes"))
    #expect(overview.contains("Other PRs:\n  web #3 merged"))
  }

  @Test func showsTheCachedDetailsWhileTheFreshOnesAreComputedThenCachesThem() throws {
    let temp = try TemporaryFolder()
    let path = temp.path + "/space-cd.json"
    let before = Date(timeIntervalSinceNow: -600)
    SpaceCdCache(path: path).store(temp.path, text: "old", updated: before)
    let gate = DispatchSemaphore(value: 0)
    let details = SpaceCd.load(keys: [temp.path, temp.path + "/gone"], cache: SpaceCdCache(path: path)) {
      gate.wait()
    } compute: { _, index in
      "fresh \(index)"
    }
    let cached = details.entry(0)
    #expect(cached.text == "old" && cached.updating)
    #expect(abs((cached.updated ?? .distantPast).timeIntervalSince(before)) < 1)
    #expect(details.text(0).hasPrefix("⟳ Updating… (last updated 10 min ago)\nold"))
    #expect(details.text(1) == "⟳ Loading…")
    gate.signal()
    let deadline = Date(timeIntervalSinceNow: 5)
    while details.version < 2, Date() < deadline {
      usleep(10_000)
    }
    #expect(details.text(0).hasPrefix("Updated just now\nfresh 0"))
    #expect(SpaceCdCache(path: path).entry(temp.path)?.text == "fresh 0")
    #expect(SpaceCdCache(path: path).entry(temp.path + "/gone") == nil, "gone folders are not cached")
  }

  @Test func takesTheOnlyPROfARepoWhoseBranchSyncHasNotRead() {
    let repo = SpaceRepo(path: "api-plt-1", repo: "~/src/github.com/org/api")
    let pr = SpacePullRequest(url: "https://github.com/org/api/pull/12")
    #expect(SpaceCd.pullRequest(of: repo, branch: "x", in: [pr]) == pr)
    let other = SpacePullRequest(url: "https://github.com/org/api/pull/13", branch: "y")
    #expect(SpaceCd.pullRequest(of: repo, branch: "x", in: [other]) == nil)
  }
}
