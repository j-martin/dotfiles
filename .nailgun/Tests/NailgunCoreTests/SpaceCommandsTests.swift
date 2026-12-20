import MinigunCore
import Testing

@testable import NailgunCore

struct SpaceCommandsTests {
  @Test func offersTheSpaceCommandsInASpaceElseTheOnesMakingOne() {
    #expect(
      SpaceCommands.offered(inSpace: true).map(\.id)
        == [
          "add", "agent", "handoff", "resume", "resume-last", "send", "buffer", "submit-idle", "context", "transition",
          "start", "snooze",
          "wake",
          "browse", "changes",
          "sync", "rename",
          "rename-directory",
          "move", "merge", "rm", "rm-keep",
        ])
    #expect(
      SpaceCommands.offered(inSpace: false).map(\.id) == [
        "create", "create-from-checkout", "open", "cd", "resume-all", "review", "checkout", "intake", "restore",
        "prune",
        "rename-all",
        "sync-all", "status", "layout",
        "arrange", "arrange-ask", "rm-done", "rm-pick", "snooze-many",
      ])
  }

  @Test func theMenusCreateShowsTheSpaceInHerdrAndStartsItsAgent() throws {
    #expect(try #require(SpaceCommands.command("create")).kind == .cli(["create", "--show"]))
    #expect(
      try #require(SpaceCommands.command("create-from-checkout")).kind
        == .cli(["create", "--from-checkout", "--show"]))
  }

  @Test func argumentsNameTheSpaceAndAskForJSONPrompts() throws {
    let context = try #require(SpaceCommands.command("context"))
    #expect(
      context.arguments(space: "/s/a", answer: "https://x")
        == ["contexts", "add", "https://x", "--space", "/s/a", "--prompts", "json"])
    #expect(
      try #require(SpaceCommands.command("sync")).arguments(space: nil, answer: nil) == ["sync", "--prompts", "json"])
    #expect(try #require(SpaceCommands.command("agent")).arguments(space: "/s/a", answer: nil).isEmpty)
    #expect(
      try #require(SpaceCommands.command("intake")).arguments(space: nil, answer: "fix the login")
        == ["create", "intake", "fix the login", "--prompts", "json"])
  }

  @Test func cdStartsInTheSpaceOfTheFocusedHerdrTerminal() throws {
    let cd = try #require(SpaceCommands.all.first { $0.id == "cd" })
    let arguments = cd.arguments(space: nil, answer: nil)
    #expect(
      cd.arguments(arguments, startingAt: "t2") == ["cd", "--switch", "--prompts", "json", "--terminal", "t2"])
    #expect(cd.arguments(arguments, startingAt: nil) == arguments)
    let other = try #require(SpaceCommands.all.first { $0.id != "cd" })
    #expect(other.arguments(["x"], startingAt: "t2") == ["x"])
  }

  @Test func gathersTheCommandsRunningTheSameOneWithOtherFlags() {
    let own = SpaceCommands.grouped(SpaceCommands.all).first { $0.group == nil }!.commands
    let gathered = SpaceCommands.byCommand(own, depth: 0)
    #expect(gathered.first { $0.command == "sync" }?.commands.map(\.id) == ["sync-all", "sync"])
    #expect(gathered.first { $0.command == "delete" }?.commands.count == 4)
    #expect(gathered.contains { $0.command == nil && $0.commands.map(\.id) == ["wake"] })
    let agents = SpaceCommands.grouped(SpaceCommands.all).first { $0.group == "agents" }!.commands
    #expect(
      SpaceCommands.byCommand(agents, depth: 1).first { $0.command == "resume" }?.commands.map(\.id)
        == ["resume-all", "resume", "resume-last"])
    #expect(SpaceCommands.byCommand(own, depth: 0).flatMap(\.commands).count == own.count)
  }

  @Test func belongsToTheGroupOfItsSpaceCommand() {
    #expect(SpaceCommands.command("resume")?.group == "agents")
    #expect(SpaceCommands.command("agent")?.group == "agents")
    #expect(SpaceCommands.command("open")?.group == "herdr")
    #expect(SpaceCommands.command("merge")?.group == "prs")
    #expect(SpaceCommands.command("rm")?.group == nil)
    #expect(SpaceCommands.command("create")?.group == "create")
    #expect(SpaceCommands.command("review")?.group == "create")
  }

  @Test func groupsTheCommandsInTheOrderOfTheSpaceCLI() {
    let grouped = SpaceCommands.grouped(SpaceCommands.all)
    #expect(grouped.map(\.group) == ["create", nil, "repositories", "prs", "tasks", "contexts", "agents", "herdr"])
    #expect(grouped[0].commands.map(\.id) == ["create", "create-from-checkout", "review", "intake"])
    let own = grouped[1].commands.compactMap(\.command)
    let order = SpaceCLI.commandTree.nodes.map(\.name)
    #expect(own == own.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! })
    #expect(grouped.flatMap(\.commands).count == SpaceCommands.all.count)
  }
}
