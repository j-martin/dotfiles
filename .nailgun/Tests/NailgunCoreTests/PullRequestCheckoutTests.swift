import Testing

@testable import NailgunCore

@Suite struct PullRequestCheckoutTests {
  private let pullRequest = ClipPullRequest(
    repository: "nestoca/catalog", number: 42, title: "Add the thing", author: "someone", state: "Open")

  @Test func linksThePullRequest() {
    #expect(PullRequestCheckout.url(pullRequest) == "https://github.com/nestoca/catalog/pull/42")
  }

  @Test func startsInTheCloneWhenItExists() {
    #expect(
      PullRequestCheckout.startFolder(pullRequest, home: "/Users/someone") { _ in true }
        == "/Users/someone/src/github.com/nestoca/catalog")
  }

  @Test func startsInTheSourcesWithoutAClone() {
    #expect(PullRequestCheckout.startFolder(pullRequest, home: "/Users/someone") { _ in false } == "/Users/someone/src")
  }

  @Test func passesTheURLAsAnArgumentOfGco() {
    let argv = PullRequestCheckout.argv(pullRequest)
    #expect(argv.last == "https://github.com/nestoca/catalog/pull/42")
    #expect(argv.contains("__GIT_CHECKOUT_HERE=1"))
  }
}
