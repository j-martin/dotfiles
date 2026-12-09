import Testing

@testable import NailgunCore

struct SpaceCommandsTests {
  @Test func offersTheSpaceCommandsInASpaceElseTheOnesMakingOne() {
    #expect(
      SpaceCommands.offered(inSpace: true).map(\.id)
        == ["add", "agent", "context", "transition", "browse", "sync", "rename", "move", "rm"])
    #expect(
      SpaceCommands.offered(inSpace: false).map(\.id) == [
        "create", "create-from-checkout", "open", "review", "checkout", "restore", "prune", "rename-all", "sync-all",
        "arrange", "rm-done", "rm-pick",
      ])
  }

  @Test func argumentsNameTheSpaceAndAskForJSONPrompts() throws {
    let context = try #require(SpaceCommands.command("context"))
    #expect(
      context.arguments(space: "/s/a", answer: "https://x")
        == ["context", "add", "https://x", "--space", "/s/a", "--prompts", "json"])
    #expect(
      try #require(SpaceCommands.command("sync")).arguments(space: nil, answer: nil) == ["sync", "--prompts", "json"])
    #expect(try #require(SpaceCommands.command("agent")).arguments(space: "/s/a", answer: nil).isEmpty)
  }
}
