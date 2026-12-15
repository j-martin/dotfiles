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

  @Test func offersTheRootFirstThenEachRepoWithItsBranchAndPR() {
    let choices = SpaceCd.choices(in: space) { arguments, folder in
      arguments == ["branch", "--show-current"] && folder.hasSuffix("infra-plt-1") ? "feat/PLT-1/infra" : nil
    }
    #expect(
      choices.map(\.path) == [
        "/spaces/20261215-PLT-1-fix-login", "/spaces/20261215-PLT-1-fix-login/api-plt-1",
        "/spaces/20261215-PLT-1-fix-login/infra-plt-1",
      ])
    #expect(choices[0].label.contains("the space root"))
    #expect(choices[1].label == "api-plt-1  ⎇ feat/PLT-1/fix-login  #12 open: Fix the login")
    #expect(choices[2].label == "infra-plt-1  ⎇ feat/PLT-1/infra")
  }

  @Test func detailsShowTheTrackingPRLastCommitAndChanges() {
    let outputs = [
      "status": "## feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]\n M Sources/a.swift\n?? b.txt",
      "log": "abc1234 Fix the login (2 hours ago, Jo)",
    ]
    let choices = SpaceCd.choices(in: space) { arguments, _ in outputs[arguments[0]] }
    let lines = choices[1].details.components(separatedBy: "\n")
    #expect(lines.contains("Branch: feat/PLT-1/fix-login...origin/feat/PLT-1/fix-login [ahead 1]"))
    #expect(lines.contains("PR: #12 open: Fix the login"))
    #expect(lines.contains("    https://github.com/org/api/pull/12"))
    #expect(lines.contains("Last commit: abc1234 Fix the login (2 hours ago, Jo)"))
    #expect(lines.suffix(3) == ["Changes (2):", "   M Sources/a.swift", "  ?? b.txt"])
    #expect(choices[0].details.contains("PR: web #3 merged"))
  }

  @Test func takesTheOnlyPROfARepoWhoseBranchSyncHasNotRead() {
    let repo = SpaceRepo(path: "api-plt-1", repo: "~/src/github.com/org/api")
    let pr = SpacePullRequest(url: "https://github.com/org/api/pull/12")
    #expect(SpaceCd.pullRequest(of: repo, branch: "x", in: [pr]) == pr)
    let other = SpacePullRequest(url: "https://github.com/org/api/pull/13", branch: "y")
    #expect(SpaceCd.pullRequest(of: repo, branch: "x", in: [other]) == nil)
  }
}
