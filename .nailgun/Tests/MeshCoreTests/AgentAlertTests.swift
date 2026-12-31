import Testing

@testable import MeshCore

@Suite struct AgentAlertTests {
  @Test func namesTheAgentByItsTitleElseItsDirectory() {
    let titled = AgentAlert.notification(
      arguments: AgentAlert.arguments(terminal: "t7", title: "Fix the build", directory: "~/src/api"), from: "mac")
    #expect(titled.title == "Fix the build needs you")
    #expect(titled.body == "On mac")
    let untitled = AgentAlert.notification(arguments: ["t7", "", "~/src/api"], from: "mac")
    #expect(untitled.title == "api needs you")
    #expect(AgentAlert.notification(arguments: ["t7"], from: "mac").title == "t7 needs you")
  }
}
