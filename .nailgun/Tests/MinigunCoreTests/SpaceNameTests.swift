import Foundation
import Testing

@testable import MinigunCore

@Suite struct SlugTests {
  @Test func replacesRunsOfPunctuationWithOneDash() {
    #expect(Slug.make("Fix the login: redirect!") == "fix-the-login-redirect")
  }

  @Test func dropsAccents() {
    #expect(Slug.make("Réglage été") == "reglage-ete")
  }

  @Test func cutsAtTheLastDashWithinTheLimit() {
    #expect(Slug.make("fix the login redirect", maxLength: 12) == "fix-the")
  }

  @Test func cutsAtTheLimitWithoutADash() {
    #expect(Slug.make("abcdefghij", maxLength: 4) == "abcd")
  }
}

@Suite struct SpaceNameTests {
  @Test func prefixesTheDate() {
    let date = Date(timeIntervalSince1970: 1_796_000_000)
    let utc = TimeZone(identifier: "UTC")!
    #expect(SpaceName.folder(name: "my-thing", date: date, timeZone: utc) == "20261130-my-thing")
  }

  @Test func readsTheDate() {
    #expect(SpaceName.date(of: "20261205-my-thing") == "20261205")
  }

  @Test func undatedFoldersHaveNoDate() {
    #expect(SpaceName.date(of: "catchall") == nil)
  }

  @Test func dropsTheDate() {
    #expect(SpaceName.undated("20261205-PLT-1-x") == "PLT-1-x")
  }

  @Test(arguments: [
    ("20261205-scratch-notes", SpaceKind.scratch),
    ("20261205-review-api-12-fix", SpaceKind.review),
    ("20261205-PLT-1-x", SpaceKind.task),
    ("dotfiles", SpaceKind.undated),
  ])
  func tellsTheKind(folder: String, kind: SpaceKind) {
    #expect(SpaceName.kind(of: folder) == kind)
  }

  @Test func findsAnIssueKey() {
    #expect(SpaceName.ticket(in: "feat/PLT-1234/fix-login") == "PLT-1234")
  }

  @Test func keepsTheTypedKeyAndSlugsTheTitle() {
    #expect(SpaceName.name(typed: "PLT-1234", title: "Fix the login") == "PLT-1234-fix-the-login")
  }

  @Test func prefersTheTypedWordsOverTheTitle() {
    #expect(SpaceName.name(typed: "PLT-1234 short one", title: "Fix the login") == "PLT-1234-short-one")
  }

  @Test func slugsAName() {
    #expect(SpaceName.name(typed: "My thing") == "my-thing")
  }
}

@Suite struct BranchTemplateTests {
  @Test func rendersTheStandardTemplate() {
    let branch = BranchTemplate().render(type: "feat", ticket: "PLT-1", title: "Fix the login")
    #expect(branch == "feat/PLT-1/fix-the-login")
  }

  @Test func leavesTheTicketOutWithoutOne() {
    #expect(BranchTemplate().render(type: "fix", ticket: nil, title: "Login") == "fix/login")
  }

  @Test func cutsTheTitle() {
    let branch = BranchTemplate(maxTitleLength: 9).render(type: "feat", ticket: "PLT-1", title: "Fix the login")
    #expect(branch == "feat/PLT-1/fix-the")
  }

  @Test func readsTheTicketWhereTheTemplatePutsIt() {
    #expect(BranchTemplate("{ticket}-{title}").ticket(in: "123-fix-login") == "123")
  }

  @Test func fallsBackToAnyIssueKey() {
    #expect(BranchTemplate().ticket(in: "jm/PLT-9-thing") == "PLT-9")
  }

  @Test func resolvesTheRepoBeforeItsOrg() {
    let template = BranchTemplate.resolve(
      space: nil, repo: "org/api", branches: ["org": "{type}/{title}", "org/api": "{ticket}/{title}"], global: nil,
      maxTitleLength: nil)
    #expect(template.template == "{ticket}/{title}")
  }

  @Test func resolvesTheSpaceFirst() {
    let template = BranchTemplate.resolve(
      space: "{title}", repo: "org/api", branches: ["org": "{type}/{title}"], global: nil, maxTitleLength: nil)
    #expect(template.template == "{title}")
  }
}
