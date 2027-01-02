import NailgunFoundation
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
          "browse",
          "sync", "rename",
          "rename-directory",
          "move", "merge", "rm", "rm-keep",
        ])
    #expect(
      SpaceCommands.offered(inSpace: false).map(\.id) == [
        "create", "create-from-checkout", "open", "cd", "resume-all", "review", "checkout", "intake", "restore",
        "prune",
        "rename-all",
        "sync-all", "status", "layout", "put-back",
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
    let own = SpaceCommands.all.filter { $0.group == nil }
    let gathered = SpaceCommands.byCommand(own, depth: 0)
    #expect(gathered.first { $0.command == "sync" }?.commands.map(\.id) == ["sync-all", "sync"])
    #expect(gathered.first { $0.command == "delete" }?.commands.count == 4)
    #expect(gathered.contains { $0.command == nil && $0.commands.map(\.id) == ["wake"] })
    let agents = SpaceCommands.all.filter { $0.group == "agents" }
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

  @Test func theMenuPlacesEveryCommandOnce() {
    let placed = SpaceMenu.places(SpaceMenu.items(SpaceCommands.all)).map(\.command.id)
    #expect(placed.sorted() == SpaceCommands.all.map(\.id).sorted())
  }

  @Test func theLayoutNamesOnlyKnownCommands() {
    func ids(_ entries: [SpaceMenuEntry]) -> [String] {
      entries.flatMap { entry -> [String] in
        switch entry {
        case .command(let id): return [id]
        case .submenu(_, let children): return ids(children)
        default: return []
        }
      }
    }
    for id in ids(SpaceMenu.layout) {
      #expect(SpaceCommands.command(id) != nil, "\(id)")
    }
  }

  @Test func theMenuGoesToASpaceFirstThenCreatesAndManagesThem() {
    let items = SpaceMenu.items(SpaceCommands.all)
    let titles = items.map { item -> String in
      switch item {
      case .command(let command): return command.id
      case .submenu(let title, _): return title
      case .separator: return "-"
      }
    }
    #expect(
      titles == [
        "cd", "-", "Create", "Management", "browse", "-", "Pull Requests", "Agents", "Herdr",
      ])
    let places = Dictionary(
      uniqueKeysWithValues: SpaceMenu.places(items).map { ($0.command.id, $0.place) })
    #expect(places["status"] == "Management")
    #expect(places["sync-all"] == "Management › Sync")
    #expect(places["snooze-many"] == "Management › Archive and Snooze › Snooze")
    #expect(places["restore"] == "Management › Archive and Snooze")
    #expect(places["review"] == "Create")
    #expect(places["add"] == "Management › Repositories")
    #expect(places["transition"] == "Management › Tasks › Transition")
    #expect(places["context"] == "Management › Contexts")
    #expect(places["resume-last"] == "Agents › Resume")
    #expect(places["cd"] == .some(nil))
  }

  @Test func aSubmenuOfOneCommandIsTheCommandAlone() {
    let inSpace = SpaceMenu.places(SpaceMenu.items(SpaceCommands.offered(inSpace: true)))
    let places = Dictionary(uniqueKeysWithValues: inSpace.map { ($0.command.id, $0.place) })
    #expect(places["snooze"] == "Management › Archive and Snooze")
    #expect(places["sync"] == "Management")
  }
}
