import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceRenameTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func ticketOnly(_ workspace: Workspace, repositories: [RepositoryRequest] = []) throws -> Space {
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.create(typed: "PLT-1", date: date, repositories: repositories, type: "feat")
    let file = space.path + "/" + Space.configFile
    let text = try String(contentsOfFile: file, encoding: .utf8)
    try text.replacingOccurrences(of: "  - PLT-1\n", with: "  - key: PLT-1\n    title: Fix the login\n").write(
      toFile: file, atomically: true, encoding: .utf8)
    return actions.store.load(space.path)
  }

  @Test func proposesTheTicketTitleForATicketOnlySpace() throws {
    let space = try ticketOnly(try Workspace())
    #expect(SpaceRename.proposal(for: space) == "PLT-1-fix-login")
  }

  @Test func proposesNothingForANamedSpace() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix", date: date, repositories: [])
    #expect(SpaceRename.proposal(for: space) == nil)
  }

  private func titled(_ directory: String) -> Space {
    var config = SpaceConfig()
    config.tasks = [SpaceTask(key: "PLT-1", title: "Fix the login")]
    return Space(path: "/spaces/20261205-" + directory, config: config)
  }

  @Test func proposesTheTicketTitleForASpaceNamedBeforeItsTicket() {
    #expect(SpaceRename.proposal(for: titled("login-bug")) == "PLT-1-fix-login")
  }

  @Test func proposesNothingForASpaceNamedAfterItsTicketAndMore() {
    #expect(SpaceRename.proposal(for: titled("PLT-1-my-take")) == nil)
  }

  @Test func proposesNothingForASpaceAlreadyNamedAfterItsTicketTitle() {
    #expect(SpaceRename.proposal(for: titled("PLT-1-fix-login")) == nil)
  }

  @Test func suggestsTheTicketTitleForAnyNamedSpace() {
    #expect(SpaceRename.suggestion(for: titled("PLT-1-my-take")) == "PLT-1-fix-login")
  }

  @Test func suggestsItsNameWithoutATicketTitle() {
    let space = Space(path: "/spaces/20261205-my-thing", config: SpaceConfig())
    #expect(SpaceRename.suggestion(for: space) == "my-thing")
  }

  @Test func renamesTheDirectoryKeepingItsWorktreesTerminalsAndSessions() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/api")
    let space = try ticketOnly(workspace, repositories: [RepositoryRequest(repository: repository)])
    let projects = try workspace.temp.directory("claude-projects")
    let old = space.path + "/api-plt-1"
    try FileManager.default.createDirectory(
      atPath: projects + "/" + SpaceMove.claudeProjectName(old), withIntermediateDirectories: true)
    let terminals = FakeTerminals()
    terminals.running = [SpaceTerminal(address: "t1", cwd: old + "/src")]
    let actions = workspace.actions(ScriptedPrompter())
    let renamed = try #require(
      try SpaceRename(actions: actions, terminals: terminals, claudeProjects: projects).rename(
        space, to: "PLT-1 fix the login", directory: true))
    #expect(renamed.directory == SpaceName.directory(name: "PLT-1-fix-the-login", date: date))
    #expect(!FileManager.default.fileExists(atPath: space.path))
    #expect(try SpaceGit.git(["status", "--porcelain"], in: renamed.path + "/api-plt-1").isEmpty)
    #expect(try SpaceGit.git(["worktree", "list"], in: repository.path).contains(renamed.path + "/api-plt-1"))
    #expect(terminals.labels["t1"] == renamed.path)
    #expect(
      FileManager.default.fileExists(
        atPath: projects + "/" + SpaceMove.claudeProjectName(renamed.path + "/api-plt-1")))
  }

  @Test func keepsItsDirectoryUnlessAskedTo() throws {
    let workspace = try Workspace()
    let space = try ticketOnly(workspace)
    let terminals = FakeTerminals()
    terminals.herdr = "sp1"
    let renamed = try #require(
      try SpaceRename(actions: workspace.actions(ScriptedPrompter()), terminals: terminals).rename(
        space, to: "PLT-1 fix the login"))
    #expect(renamed.path == space.path)
    #expect(renamed.displayName == "PLT-1-fix-the-login")
    #expect(terminals.herdrNames == ["sp1": "PLT-1-fix-the-login"])
  }

  @Test func proposesNothingOnceNamedAfterItsTicketTitle() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).store.rename(
      try ticketOnly(workspace), to: "PLT-1-fix-login")
    #expect(SpaceRename.proposal(for: space) == nil)
  }

  @Test func renamesTheNameOfItsSpaceYAML() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.store.rename(try ticketOnly(workspace), to: "old name")
    let renamed = try #require(
      try SpaceRename(actions: actions, terminals: FakeTerminals()).rename(space, to: "PLT-1 fix the login"))
    #expect(renamed.config.name == "PLT-1-fix-the-login")
  }

  @Test func namesAnUnnamedSpaceYAML() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let renamed = try #require(
      try SpaceRename(actions: actions, terminals: FakeTerminals()).rename(
        try ticketOnly(workspace), to: "PLT-1 fix the login"))
    #expect(renamed.config.name == "PLT-1-fix-the-login")
  }

  @Test func renamesItsHerdrSpace() throws {
    let workspace = try Workspace()
    let terminals = FakeTerminals()
    terminals.herdr = "sp1"
    _ = try SpaceRename(actions: workspace.actions(ScriptedPrompter()), terminals: terminals).rename(
      try ticketOnly(workspace), to: "PLT-1 fix the login")
    #expect(terminals.herdrNames == ["sp1": "PLT-1-fix-the-login"])
  }

  @Test func renamesTheNameAndHerdrSpaceToItsDirectoryName() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let space = try actions.store.rename(try ticketOnly(workspace), to: "review api#1")
    let terminals = FakeTerminals()
    terminals.herdr = "sp1"
    let renamed = try #require(try SpaceRename(actions: actions, terminals: terminals).rename(space, to: "PLT-1"))
    #expect(renamed.path == space.path)
    #expect(renamed.config.name == "PLT-1")
    #expect(terminals.herdrNames == ["sp1": "PLT-1"])
  }

  @Test func renamesEveryDatedSpaceAfterItsSuggestion() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let ticket = try ticketOnly(workspace)
    let review = try actions.store.rename(
      try actions.create(typed: "review api 1", date: date, repositories: []), to: "review api#1")
    let catchall = try actions.store.ensureUndated("catchall")
    #expect(SpaceRename(actions: actions, terminals: FakeTerminals()).renameAll())
    #expect(actions.store.load(ticket.path).config.name == "PLT-1-fix-login")
    #expect(actions.store.load(review.path).config.name == "review-api-1")
    #expect(actions.store.load(catchall.path).config.name == nil)
  }

  @Test func renamesEveryDatedSpaceDirectoryWhenAskedTo() throws {
    let workspace = try Workspace()
    let actions = workspace.actions(ScriptedPrompter())
    let ticket = try ticketOnly(workspace)
    #expect(SpaceRename(actions: actions, terminals: FakeTerminals()).renameAll(directories: true))
    #expect(!FileManager.default.fileExists(atPath: ticket.path))
    #expect(actions.store.find("PLT-1-fix-login")?.config.name == "PLT-1-fix-login")
  }

  @Test func refusesWhileAnAgentIsBusy() throws {
    let workspace = try Workspace()
    let space = try ticketOnly(workspace)
    let terminals = FakeTerminals()
    terminals.running = [SpaceTerminal(address: "t1", cwd: space.path, agent: "claude-code", status: "working")]
    let renamed = try SpaceRename(actions: workspace.actions(ScriptedPrompter()), terminals: terminals).rename(
      space, to: "PLT-1 other", directory: true)
    #expect(renamed == nil)
    #expect(FileManager.default.fileExists(atPath: space.path))
  }
}
