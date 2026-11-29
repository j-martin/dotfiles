import Testing

@testable import NailgunCore

private let teams = ["afakecompany": "T00000000", "other.slack.com": "T11111111"]

@Suite struct SlackLinksTests {
  @Test func convertsAChannelMessageToADeepLink() {
    let url = "https://afakecompany.slack.com/archives/C0A439Q0PNG/p1793123686123989"
    #expect(
      SlackLinks.deepLink(url, teamMapping: teams, encodedParams: "a=b")
        == "slack://channel?team=T00000000&id=C0A439Q0PNG&message=1793123686.123989&a=b")
  }

  @Test func convertsADirectMessageChannelToAUserLink() {
    let url = "https://afakecompany.slack.com/archives/DA123ABC"
    #expect(
      SlackLinks.deepLink(url, teamMapping: teams)
        == "slack://user?team=T00000000&id=DA123ABC&message=&")
  }

  @Test func needsAKnownWorkspace() {
    #expect(SlackLinks.deepLink("https://unknown.slack.com/archives/C1", teamMapping: teams) == nil)
  }

  @Test func needsAChannel() {
    #expect(SlackLinks.deepLink("https://afakecompany.slack.com/team/U1", teamMapping: teams) == nil)
  }

  @Test func cleansWindowTitles() {
    #expect(SlackLinks.cleanTitle("* Mike (DM) - Workspace - 2 new items - Slack") == "Mike (DM) - Workspace")
    #expect(SlackLinks.cleanTitle("general - Workspace [Main]") == "general - Workspace")
  }

  @Test func recognizesMessagePermalinks() {
    #expect(SlackLinks.messagePermalink("https://a-b.slack.com/archives/C1/p123?thread_ts=1") != nil)
    #expect(SlackLinks.messagePermalink("https://a-b.slack.com/archives/C1") == nil)
  }

  @Test func recognizesTheTodosTab() {
    #expect(SlackLinks.isTodosURL("https://app.slack.com/client/T0/to-dos"))
    #expect(!SlackLinks.isTodosURL("https://app.slack.com/client/T0/home"))
  }

  @Test func findsTheHostOfATeam() {
    #expect(SlackLinks.host(forTeam: "T00000000", mapping: teams) == "afakecompany.slack.com")
    #expect(SlackLinks.host(forTeam: "T11111111", mapping: teams) == "other.slack.com")
    #expect(SlackLinks.host(forTeam: "T2", mapping: teams) == nil)
  }

  @Test func buildsTodoLinks() {
    #expect(
      SlackLinks.todoURL(host: "x.slack.com", teamID: "T0", channel: "C1", ts: "1.2")
        == "https://x.slack.com/archives/C1/p12")
    #expect(
      SlackLinks.todoURL(host: nil, teamID: "T0", channel: "C1", ts: "1.2")
        == "slack://channel?team=T0&id=C1&message=1.2"
    )
    #expect(SlackLinks.todoURL(host: nil, teamID: nil, channel: "C1", ts: "1.2") == nil)
  }

  @Test func parsesATodoRow() {
    let todo = SlackTodo.parse(
      identifier: "C0A439Q0PNG-1793123686.123989_x",
      description:
        "Reminder due Tomorrow at 10:54. jm. In ext-google-cloud. @alex To be clear… Message from jm. At 10:00 AM.",
      host: "x.slack.com", teamID: "T0")
    #expect(todo.key == "C0A439Q0PNG-1793123686.123989")
    #expect(todo.due == "Tomorrow at 10:54")
    #expect(todo.author == "jm")
    #expect(todo.location == "ext-google-cloud")
    #expect(todo.text == "@alex To be clear…")
    #expect(todo.url == "https://x.slack.com/archives/C0A439Q0PNG/p1793123686123989")
  }

  @Test func parsesATodoRowWithoutDueDateNorLocation() {
    let todo = SlackTodo.parse(identifier: "row-7", description: "Just text", host: nil, teamID: nil)
    #expect(todo.key == "row-7")
    #expect(todo.text == "Just text")
    #expect(todo.author == nil)
    #expect(todo.url == nil)
  }
}
