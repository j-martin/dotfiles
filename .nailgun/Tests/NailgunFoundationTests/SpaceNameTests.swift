import Foundation
import Testing

@testable import NailgunFoundation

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
    #expect(SpaceName.directory(name: "my-thing", date: date, timeZone: utc) == "20261130-my-thing")
  }

  @Test func readsTheDate() {
    #expect(SpaceName.date(of: "20261205-my-thing") == "20261205")
  }

  @Test func undatedDirectoriesHaveNoDate() {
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
  func tellsTheKind(directory: String, kind: SpaceKind) {
    #expect(SpaceName.kind(of: directory) == kind)
  }

  @Test func findsAnIssueKey() {
    #expect(SpaceName.ticket(in: "feat/PLT-1234/fix-login") == "PLT-1234")
  }

  @Test func keepsTheTypedKeyAndSlugsTheTitle() {
    #expect(SpaceName.name(typed: "PLT-1234", title: "Fix the login") == "PLT-1234-fix-login")
  }

  @Test func keepsAFewWordsOfALongTitle() {
    #expect(
      SpaceName.name(typed: "PLT-1234", title: "Fix the login redirect when the session expires on Safari")
        == "PLT-1234-fix-login-redirect-session")
  }

  @Test func prefersTheTypedWordsOverTheTitle() {
    #expect(SpaceName.name(typed: "PLT-1234 short one", title: "Fix the login") == "PLT-1234-short-one")
  }

  @Test func slugsAName() {
    #expect(SpaceName.name(typed: "My thing") == "my-thing")
  }

  @Test(arguments: [
    "https://acme.atlassian.net/browse/PLT-1234",
    " https://acme.atlassian.net/jira/software/projects/PLT/boards/1?selectedIssue=PLT-1234 ",
  ])
  func typesTheKeyOfAnIssueURL(url: String) {
    #expect(SpaceName.typed(url) == "PLT-1234")
  }

  @Test func keepsWhatWasTypedWithoutAnIssueURL() {
    #expect(
      SpaceName.typed("PLT-1234 fix https://example.com/browse/X-1") == "PLT-1234 fix https://example.com/browse/X-1")
  }

  @Test func namesAPullRequestAfterTheTicketOfItsTitle() {
    #expect(
      SpaceName.name(repository: "infra", number: 7, title: "fix(PLT-7775): codify SOAR admin", head: "main")
        == "PLT-7775-codify-soar-admin")
  }

  @Test func namesAPullRequestAfterTheTicketOfItsBranch() {
    #expect(
      SpaceName.name(repository: "infra", number: 7, title: "Codify SOAR admin", head: "fix/PLT-7775/soar")
        == "PLT-7775-codify-soar-admin")
  }

  @Test func namesAPullRequestWithoutTicketAfterItsRepositoryAndNumber() {
    #expect(
      SpaceName.name(repository: "Infra", number: 7, title: "Codify SOAR admin", head: "soar")
        == "infra-7-codify-soar-admin")
  }

  @Test func shortWordsLeaveOutTheTypeAndTheNoTicketPlaceholder() {
    #expect(
      SpaceName.shortWords("fix/no-jira-ticket/prevent-login-failures-due-to-tabs")
        == ["prevent", "login", "failures", "tabs"])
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

  @Test func resolvesTheRepositoryBeforeItsOrg() {
    let template = BranchTemplate.resolve(
      space: nil, repository: "org/api", branches: ["org": "{type}/{title}", "org/api": "{ticket}/{title}"],
      global: nil,
      maxTitleLength: nil)
    #expect(template.template == "{ticket}/{title}")
  }

  @Test func resolvesTheSpaceFirst() {
    let template = BranchTemplate.resolve(
      space: "{title}", repository: "org/api", branches: ["org": "{type}/{title}"], global: nil, maxTitleLength: nil)
    #expect(template.template == "{title}")
  }
}
