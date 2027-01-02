import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceAgentsFileTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  @Test(arguments: [
    ("https://team.slack.com/archives/C1/p2", "Slack"), ("https://notes.granola.ai/d/abc", "Granola"),
    ("https://x.atlassian.net/wiki/spaces/P/pages/1", "Confluence"), ("https://x.atlassian.net/browse/PLT-1", "Jira"),
    ("https://docs.google.com/document/d/1", "Google Docs"), ("https://github.com/org/repository/pull/1", "GitHub"),
    ("https://example.com/a", "Links"),
  ])
  func detectsTheKindFromTheHost(_ url: String, _ title: String) {
    #expect(SpaceAgentsFile.kind(of: url).title == title)
  }

  private func space(_ workspace: Workspace) throws -> Space {
    let notes = try workspace.temp.directory("notes/projectx")
    let actions = workspace.actions(ScriptedPrompter())
    let space = try workspace.worktree(
      try workspace.repository("org/docs"),
      in: try actions.create(
        typed: "PLT-1 fix login", date: date,
        repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))],
        type: "feat"))
    let text = try String(contentsOfFile: space.configPath, encoding: .utf8)
      .replacingOccurrences(
        of: "contexts: []",
        with: "contexts:\n  - \(notes)\n  - url: https://team.slack.com/archives/C1/p2\n    note: The thread")
    try text.write(toFile: space.configPath, atomically: true, encoding: .utf8)
    return try SpaceSync(settings: workspace.settings).syncLocal(space, store: actions.store)
  }

  @Test func listsTheRepositoriesTasksAndContexts() throws {
    let workspace = try Workspace()
    let text = SpaceAgentsFile.render(try space(workspace))
    #expect(text.contains("- `api-plt-1/`: worktree of"))
    #expect(text.contains("on `feat/PLT-1/fix-login`"))
    #expect(text.contains("- `docs/`: worktree of"))
    #expect(text.contains("- PLT-1\n"))
    #expect(text.contains("- `contexts/projectx` -> "))
    #expect(text.contains("Slack, read through the Slack MCP"))
    #expect(text.contains("- <https://team.slack.com/archives/C1/p2>: The thread"))
    #expect(text.contains("rg --follow"))
  }

  @Test func asksToAddTheSlackThreadsAboutItsTicketsAndPRs() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let text = SpaceAgentsFile.render(space)
    #expect(text.contains("## Related Slack threads"))
    #expect(text.contains("`nailgun-core space contexts add <thread url> --note \"<why>\" --space \(space.directory)`"))
    let empty = try workspace.actions(ScriptedPrompter()).create(typed: "nothing yet", date: date, repositories: [])
    #expect(!SpaceAgentsFile.render(empty).contains("## Related Slack threads"))
  }

  @Test func makesTheRootAgentACoordinator() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    #expect(SpaceAgentsFile.render(space).contains("--label jm.space=\(space.path)"))
  }

  @Test func tellsToAddAMissingRepositoryWithSpaceAdd() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    #expect(
      SpaceAgentsFile.render(space).contains(
        "`nailgun-core space repositories add --space \(space.directory) --repository <org/repository> --directories`"))
    let empty = try workspace.actions(ScriptedPrompter()).create(typed: "nothing yet", date: date, repositories: [])
    #expect(
      SpaceAgentsFile.render(empty).contains(
        "nailgun-core space repositories add --space \(empty.directory) --repository"))
  }

  @Test func makesNotesTheOutputOfAScratchSpace() throws {
    let workspace = try Workspace()
    let scratch = try workspace.actions(ScriptedPrompter()).create(typed: "scratch ask", date: date, repositories: [])
    #expect(SpaceAgentsFile.render(scratch).contains("`NOTES.md` is the output of this space"))
  }

  @Test func makesNotesTheOutputOfASpaceWithNotes() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    #expect(!SpaceAgentsFile.render(space).contains("is the output of this space"))
    try "# Notes".write(toFile: space.path + "/NOTES.md", atomically: true, encoding: .utf8)
    #expect(SpaceAgentsFile.render(space).contains("`NOTES.md` is the output of this space"))
  }

  @Test func syncWritesItWithClaudeLinkingToIt() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    let written = try String(contentsOfFile: space.path + "/AGENTS.md", encoding: .utf8)
    #expect(written == SpaceAgentsFile.render(space))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: space.path + "/CLAUDE.md") == "AGENTS.md")
  }

  @Test func keepsAHandWrittenClaudeFile() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    try FileManager.default.removeItem(atPath: space.path + "/CLAUDE.md")
    try "mine".write(toFile: space.path + "/CLAUDE.md", atomically: true, encoding: .utf8)
    try SpaceAgentsFile.write(space)
    #expect(try String(contentsOfFile: space.path + "/CLAUDE.md", encoding: .utf8) == "mine")
  }

  @Test func needsTheContextDirectories() throws {
    let workspace = try Workspace()
    let space = try space(workspace)
    #expect(SpaceAgentsFile.extraDirectories(space) == [workspace.temp.path + "/notes/projectx"])
  }
}

@Suite struct SpaceAgentsFileOriginTests {
  let url = "https://team.slack.com/archives/C1/p1700000000000100"

  private func render(origin: String?) -> String {
    return SpaceAgentsFile.render(Space(path: "/s/20261208-PLT-1-x", config: SpaceConfig(origin: origin)))
  }

  @Test func startsATicketStillToDoExceptInAReviewSpace() {
    let tasks = SpaceConfig(tasks: [SpaceTask(key: "PLT-1")])
    let start = "`nailgun-core space tasks transition --start`"
    #expect(SpaceAgentsFile.render(Space(path: "/s/20261208-PLT-1-x", config: tasks)).contains(start))
    var review = tasks
    review.type = .ephemeral
    review.subtype = .review
    #expect(!SpaceAgentsFile.render(Space(path: "/s/20261208-PLT-1-x", config: review)).contains(start))
  }

  @Test func writesTheTodosInPlaceOfTheFormerKey() throws {
    let text = SpaceYAML.replace(
      todos: SpaceTodos(list: "Homelab", types: ["dns"]), in: "name: x\ntodo_list: Homelab\n")
    #expect(text == "name: x\ntodos:\n  list: Homelab\n  types:\n    - dns\n")
    #expect(try SpaceConfig.parse(text).todos == SpaceTodos(list: "Homelab", types: ["dns"]))
  }

  @Test func aTodoListGivesATodosSection() throws {
    #expect(try SpaceConfig.parse("todo_list: Homelab\ncontexts_ignored: [a]\n").todos == SpaceTodos(list: "Homelab"))
    #expect(try SpaceConfig.parse("contexts_ignored: [a]\n").contextsIgnored == ["a"])
    let config = try SpaceConfig.parse("name: Homelab IaC\ntodos:\n  list: Homelab\n  types: [dns]\n")
    #expect(config.todos == SpaceTodos(list: "Homelab", types: ["dns"]))
    #expect(SpaceAgentsFile.render(Space(path: "/s/20261208-homelab", config: config)).contains("Their types: `dns`"))
    let text = SpaceAgentsFile.render(Space(path: "/s/20261208-homelab", config: config))
    #expect(text.contains("## Todos"))
    #expect(text.contains("the `Homelab` Reminders list"))
    #expect(!SpaceAgentsFile.render(Space(path: "/s/20261208-x", config: SpaceConfig())).contains("## Todos"))
  }

  @Test func withoutOriginThereIsNoOriginSection() {
    #expect(!render(origin: nil).contains("## Origin"))
  }

  @Test func originSectionMakesTheHandoffTheBrief() {
    #expect(render(origin: url).contains("This work comes from <\(url)> (Slack, read through the Slack MCP)"))
    #expect(render(origin: url).contains("The `## Handoff` section of `NOTES.md` is the brief"))
  }

  @Test func originSectionDraftsTheUpdateAsABotAndPostsItOnceApproved() {
    let text = render(origin: url)
    #expect(text.contains("Its first line says it is a bot, Claude Code posting on the user's behalf"))
    #expect(text.contains("only once the user approves it"))
  }

  @Test func originSectionMapsTheParticipantsToReviewers() {
    let text = render(origin: url)
    #expect(text.contains("`slack_read_user_profile`"))
    #expect(text.contains("coworkers-email-nestoca.yaml") && text.contains("coworkers-github-nestoca.yaml"))
    #expect(text.contains("`gh pr edit <pr> --add-reviewer <login>,<login>`"))
    #expect(text.contains("say who could not be mapped"))
  }
}
