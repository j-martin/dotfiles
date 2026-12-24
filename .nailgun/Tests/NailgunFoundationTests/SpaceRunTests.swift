import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceRunTests {
  private let directories: Set<String> = ["/src/repository", "."]
  private let commands: Set<String> = ["npm", "claude", "ll"]

  private func request(_ arguments: [String]) throws -> SpaceRun.Request {
    return try SpaceRun.request(
      arguments, exists: { directories.contains($0) }, isDirectory: { directories.contains($0) },
      isCommand: { commands.contains($0) })
  }

  @Test func theSpacePickerStartsWithANewSpaceFromARepo() {
    let spaces = [Space(path: "/spaces/20261206-a"), Space(path: "/spaces/20261206-b")]
    let choices = SpaceRun.spaceChoices(spaces, query: "")
    #expect(choices.labels == [SpaceRun.newFromRepository, "20261206-a", "20261206-b"])
    #expect(choices.spaces.first == .some(nil))
  }

  @Test func aQueryMatchingSpacesLeavesOutTheNewSpace() {
    let choices = SpaceRun.spaceChoices(
      [Space(path: "/spaces/20261206-a"), Space(path: "/spaces/20261206-b")], query: "b")
    #expect(choices.labels == ["20261206-b"])
  }

  @Test func aQueryMatchingNoSpaceOffersTheNewSpace() {
    #expect(
      SpaceRun.spaceChoices([Space(path: "/spaces/20261206-a")], query: "zzz").labels == [SpaceRun.newFromRepository])
  }

  @Test func aSpaceFromARepoIsNamedAfterIt() {
    #expect(SpaceRun.spaceName(for: LocalRepository(path: "/src/github.com/org/infra", name: "org/infra")) == "infra")
  }

  @Test func noArgumentsPicks() throws {
    #expect(try request([]) == .pick(query: ""))
  }

  @Test func aSingleWordIsTheQueryOfThePick() throws {
    #expect(try request(["catalog"]) == .pick(query: "catalog"))
  }

  @Test func aSingleCommandRunsHere() throws {
    #expect(try request(["ll"]) == .run(directory: nil, command: ["ll"]))
  }

  @Test func aDirectoryFirstIsWhereTheRestRuns() throws {
    #expect(try request(["/src/repository", "claude"]) == .run(directory: "/src/repository", command: ["claude"]))
  }

  @Test func aDirectoryAloneRunsAShell() throws {
    #expect(try request(["."]) == .run(directory: ".", command: []))
  }

  @Test func aCommandRunsInTheCurrentDirectory() throws {
    #expect(try request(["npm", "test", "--watch"]) == .run(directory: nil, command: ["npm", "test", "--watch"]))
  }

  @Test func aMissingPathFails() {
    #expect(throws: SpaceStore.Failure.self) { try request(["/nope", "npm"]) }
  }

  @Test func directoriesAreTheRootThenTheRepositories() {
    var config = SpaceConfig()
    config.repositories = [SpaceRepository(path: "infra", repository: "org/infra")]
    let space = Space(path: "/spaces/20261206-a", config: config)
    #expect(
      SpaceRun.directories(of: space) == [
        SpaceRun.Directory(path: "/spaces/20261206-a", label: "a (root)"),
        SpaceRun.Directory(path: "/spaces/20261206-a/infra", label: "infra"),
      ])
  }

  @Test func preselectedIsTheOneDirectoryTheQueryMatches() {
    let directories = [
      SpaceRun.Directory(path: "/a", label: "a (root)"), SpaceRun.Directory(path: "/a/infra", label: "infra"),
      SpaceRun.Directory(path: "/a/web", label: "web"),
    ]
    #expect(SpaceRun.preselected(directories, query: "infra") == 1)
    #expect(SpaceRun.preselected(directories, query: "") == nil)
  }

  @Test func programRunsTheCommandThenStaysInZsh() {
    #expect(
      SpaceRun.program(command: ["npm", "test"], shell: "/bin/zsh")
        == ["env", "__HOME_SYNC_QUIET=1", "zsh", "-i", "-c", "npm test; exec zsh -i"])
  }

  @Test func programWithoutACommandIsTheShell() {
    #expect(SpaceRun.program(command: [], shell: "/bin/bash") == ["env", "__HOME_SYNC_QUIET=1", "/bin/bash", "-i"])
  }

  @Test func theAgentIsTheOnePreferredElseOpenCode() {
    #expect(SpaceRun.agent(preferred: "copilot") == "copilot")
    #expect(SpaceRun.agent(preferred: "vim") == "opencode")
    #expect(SpaceRun.agent(preferred: nil) == "opencode")
  }

  @Test func theDotfilesSpaceDefaultsToOpenCodeEvenWhenAgentIsClaude() {
    let dotfiles = Space(path: "/spaces/dotfiles")
    let work = Space(path: "/spaces/20261216-PLT-1-fix")
    #expect(SpaceRun.agent(for: dotfiles, preferred: "claude") == "opencode")
    #expect(SpaceRun.agent(for: dotfiles, preferred: "claude", dotfilesPreferred: "claude") == "claude")
    #expect(SpaceRun.agent(for: work, preferred: "claude") == "claude")
    #expect(SpaceRun.agent(for: work, preferred: nil) == nil)
  }

  @Test func agentProgramStartsItAtTheRootThenStaysInZsh() {
    #expect(
      SpaceRun.agentProgram(tool: "claude")
        == [
          "env", "__HOME_SYNC_QUIET=1", "AGENT=claude", "zsh", "-i", "-c",
          #"__space_agent_start "$1" here; exec zsh -i"#, "zsh", "claude",
        ])
  }

  @Test func quotedQuotesOnlyWhatNeedsIt() {
    #expect(SpaceRun.quoted(["echo", "it's", "a b", "", "~/x"]) == "echo 'it'\\''s' 'a b' '' '~/x'")
  }

  @Test func paneOfFindsTheTerminalsPane() {
    let window = HerdrWindow(spaces: [
      HerdrWindow.HerdrSpace(
        id: "s", name: "a",
        tabs: [HerdrWindow.Tab(id: "t", name: "1", terminals: [HerdrWindow.Terminal(terminal: "t4", pane: "p2")])])
    ])
    #expect(window.pane(of: "t4") == "p2")
    #expect(window.pane(of: "t5") == nil)
    #expect(window.spaces[0].shows("t4"))
  }

  @Test func openTargetCreatesCatchallAndStartsAtHome() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    let store = SpaceStore(root: root)
    let target = try SpaceRun.openTarget(["catchall"], in: store)
    #expect(target.space.directory == "catchall")
    #expect(target.directory == Paths.expand("~"))
    #expect(target.argv == [])
    #expect(FileManager.default.fileExists(atPath: root + "/catchall/space.yaml"))
  }

  @Test func openTargetUsesGivenDirectoryAndArgv() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    let store = SpaceStore(root: root)
    let target = try SpaceRun.openTarget(["catchall", "/tmp", "zsh", "-i"], in: store)
    #expect(target.directory == "/tmp")
    #expect(target.argv == ["zsh", "-i"])
  }

  @Test func openTargetRejectsMissingSpaceOrNoArguments() {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    let store = SpaceStore(root: root)
    #expect(throws: SpaceStore.Failure.self) { try SpaceRun.openTarget([], in: store) }
    #expect(throws: SpaceStore.Failure.self) { try SpaceRun.openTarget(["missing"], in: store) }
  }
}

@Suite struct SpaceScratchTests {
  @Test func titleIsTheFirstSixWordsOfThePrompt() {
    #expect(
      SpaceScratch.title(prompt: "fix the flaky login test in the web app please") == "fix the flaky login test in")
  }

  @Test func titleOfAPromptWithoutWordsIsEmpty() {
    #expect(SpaceScratch.title(prompt: "  \n ") == "")
  }

  @Test func programStartsTheAgentHereOnTheEditedPromptThenStaysInZsh() {
    #expect(
      SpaceScratch.program(prompt: "it's a test")
        == [
          "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "zsh", "-i", "-c",
          #"atmp --here --edit "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#, "zsh", "it's a test",
        ])
  }
}

@Suite struct SpaceIntakeTests {
  let slack = "https://team.slack.com/archives/C1/p1700000000000100"

  @Test func originOfASingleURLIsTheURL() {
    #expect(SpaceIntake.origin(of: " \(slack)\n") == slack)
  }

  @Test func textHasNoOrigin() {
    #expect(SpaceIntake.origin(of: "fix the login, see \(slack)") == nil)
  }

  @Test func briefUsesDefaultPromptWithoutPrivateInstructions() {
    let brief = SpaceIntake.brief(input: "fix the login", command: "nailgun space")
    #expect(brief.contains("# Start work from a request"))
    #expect(!brief.contains("## Additional instructions"))
    #expect(!brief.contains("PLT"))
  }

  @Test func briefAppendsPrivateInstructionsWhenSet() {
    let brief = SpaceIntake.brief(
      input: "fix the login", command: "nailgun space", instructions: "Use project ACME and field X.")
    #expect(brief.contains("## Additional instructions\n\nUse project ACME and field X."))
    let blank = SpaceIntake.brief(input: "fix the login", command: "nailgun space", instructions: " \n ")
    #expect(!blank.contains("## Additional instructions"))
  }

  @Test func briefQuotesTheInputVerbatim() {
    let input = "The login breaks when `x` is \"empty\"\nsecond line"
    #expect(SpaceIntake.brief(input: input, command: "nailgun space").contains("````\n\(input)\n````"))
  }

  @Test func briefsSearchTheClonesOnOriginHead() {
    #expect(SpaceIntake.brief(input: "fix the login", command: "space").contains("grep <pattern> origin/HEAD"))
    #expect(SpaceIntake.brief(input: "PLT-1", command: "space").contains("grep <pattern> origin/HEAD"))
  }

  @Test func briefsAddTheRelatedSlackThreadsToTheSpace() {
    for input in ["fix the login", "PLT-1"] {
      let brief = SpaceIntake.brief(input: input, command: "space")
      #expect(brief.contains("slack_search_public_and_private"))
      #expect(brief.contains("`space contexts add <thread url> --note \"<why>\" --space <space path>`"))
    }
  }

  @Test func briefCreatesTheSpaceWithItsOriginThenHandsOff() {
    let brief = SpaceIntake.brief(input: slack, command: "nailgun space")
    #expect(
      brief.contains("`nailgun space create <TICKET> --repository <org/repository>... --origin \(slack) --no-show`"))
    #expect(brief.contains("`## Handoff` section"))
    #expect(brief.contains("`nailgun space agents handoff <space path> --close-caller`"))
  }

  @Test func briefQuotesTheDetailsTheUserAdded() {
    let brief = SpaceIntake.brief(input: slack, details: "only the login page", command: "nailgun space")
    #expect(brief.contains("## Details"))
    #expect(brief.contains("````\nonly the login page\n````"))
  }

  @Test func briefWithBlankDetailsHasNoDetailsSection() {
    #expect(!SpaceIntake.brief(input: slack, details: " \n", command: "nailgun space").contains("## Details"))
  }

  @Test func briefRunsInTheIntakeSpace() {
    #expect(SpaceIntake.brief(input: slack, command: "nailgun space").contains("`nailgun space create intake`"))
  }

  @Test func directoryOfTextIsTheTimeThenItsFirstWords() {
    let date = Date(timeIntervalSince1970: 0)
    #expect(
      SpaceIntake.directory(input: "Fix the login redirect", date: date, timeZone: TimeZone(identifier: "UTC")!)
        == "19700101-000000-fix-the-login-redirect")
  }

  @Test func directoryOfAURLIsItsHostAndLastPathPart() {
    let directory = SpaceIntake.directory(
      input: slack, date: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!)
    #expect(directory == "19700101-000000-team-p1700000000000100")
  }

  @Test func directoryWithoutInputIsARequest() {
    let directory = SpaceIntake.directory(
      input: nil, date: Date(timeIntervalSince1970: 0), timeZone: TimeZone(identifier: "UTC")!)
    #expect(directory == "19700101-000000-request")
  }

  @Test func intakeAsksForTheRequestWhenNoneIsGiven() throws {
    let prompter = ScriptedPrompter()
    prompter.texts = ["fix the login"]
    let request = try SpaceCLI.intakeRequest(try Arguments([], valued: ["details"]), prompter: prompter)
    #expect(request.input == "fix the login")
    #expect(prompter.asked == ["Request: a Slack URL, a URL or text"])
  }

  @Test func intakeStartsNothingWithoutARequest() throws {
    let prompter = ScriptedPrompter()
    prompter.texts = [" "]
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceCLI.intakeRequest(try Arguments([], valued: ["details"]), prompter: prompter)
    }
  }

  @Test func intakeAsksNothingInTheTerminalGivenARequest() throws {
    let prompter = ScriptedPrompter()
    let request = try SpaceCLI.intakeRequest(try Arguments(["fix", "it"], valued: ["details"]), prompter: prompter)
    #expect(request.input == "fix it")
    #expect(prompter.asked.isEmpty)
  }

  @Test func fromAndItsAliasRunIntake() {
    #expect(SpaceCLI.commandTree.expand(["c", "from", "x"]) == ["create", "intake", "x"])
    #expect(SpaceCLI.commandTree.expand(["create", "f"]) == ["create", "intake"])
    #expect(SpaceCLI.commandTree.expand(["c", "i"]) == ["create", "intake"])
  }

  @Test func aTicketKeyOrURLIsATicket() {
    #expect(SpaceIntake.ticket(of: " PLT-12 ") == "PLT-12")
    #expect(SpaceIntake.ticket(of: "https://acme.atlassian.net/browse/PLT-12") == "PLT-12")
    #expect(SpaceIntake.ticket(of: "fix PLT-12") == nil)
  }

  @Test func briefOfATicketDraftsNoTicketAndStartsItsSpace() {
    let brief = SpaceIntake.brief(input: "https://acme.atlassian.net/browse/PLT-12", command: "nailgun space")
    #expect(brief.contains("`nailgun space create PLT-12-<short-title-slug> --type <type>"))
    #expect(brief.contains("then STOP and wait for the user to confirm or change them"))
    #expect(brief.contains("`nailgun space agents handoff <space path> --close-caller`"))
  }

  @Test func briefOfATicketAppendsPrivateInstructionsWhenSet() {
    let brief = SpaceIntake.brief(
      input: "PLT-12", command: "nailgun space", instructions: "Include Classification field.")
    #expect(brief.contains("## Additional instructions\n\nInclude Classification field."))
  }

  @Test func briefOfTextCreatesTheSpaceWithoutOrigin() {
    #expect(!SpaceIntake.brief(input: "fix the login", command: "nailgun-core space").contains("--origin"))
  }

  @Test func briefWithoutInputAsksTheUserForTheRequestFirst() {
    let brief = SpaceIntake.brief(input: nil, command: "nailgun space")
    #expect(brief.contains("ask the user to write the request"))
    #expect(!brief.contains("````"))
  }

  @Test func briefWithoutInputAddsTheOriginOnlyForASingleURL() {
    let brief = SpaceIntake.brief(input: " \n", command: "nailgun space")
    #expect(
      brief.contains("`nailgun space create <TICKET> --repository <org/repository>...[ --origin <url>] --no-show`"))
    #expect(brief.contains("`--origin <url>` only when the request is a single URL"))
  }

  @Test func personalBriefSkipsJiraAndSlack() {
    let brief = SpaceIntake.brief(
      input: "build a habit tracker", details: "in Swift", command: "nailgun space", personal: true)
    #expect(!brief.contains("Slack"))
    #expect(!brief.contains("Jira"))
    #expect(!brief.contains("<TICKET>"))
    #expect(brief.contains("`nailgun space create <slug> --repository <org/repository>... --no-show`"))
    #expect(brief.contains("`nailgun space agents handoff <space path> --close-caller`"))
    #expect(brief.contains("in Swift"))
  }

  @Test func agentRespectsPreferredElseDefaultsToOpenCode() {
    #expect(SpaceIntake.agent(preferred: nil) == "opencode")
    #expect(SpaceIntake.agent(preferred: "") == "opencode")
    #expect(SpaceIntake.agent(preferred: "unknown") == "opencode")
    #expect(SpaceIntake.agent(preferred: "claude") == "claude")
    #expect(SpaceIntake.agent(preferred: "copilot") == "copilot")
    #expect(SpaceIntake.agent(preferred: "opencode") == "opencode")
  }

  @Test func programStartsDefaultOpenCodeOrClaudeOnTheBriefThenStaysInZsh() {
    #expect(
      SpaceIntake.program(brief: "it's a brief")
        == [
          "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "AGENT=opencode", "zsh", "-i", "-c",
          #"_agent_run opencode "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#, "zsh", "it's a brief",
        ])
    #expect(
      SpaceIntake.program(brief: "it's a brief", agent: "claude")
        == [
          "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "AGENT=claude", "__AGENT_PERMISSION_MODE=auto", "zsh",
          "-i", "-c", #"__agent_claude_trust_dirs "$PWD"; _agent_run claude "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#,
          "zsh",
          "it's a brief",
        ])
  }

  @Test func handoffProgramStartsDefaultOpenCodeOrClaudeAtTheSpaceRoot() {
    #expect(
      SpaceIntake.handoffProgram(name: "fix-login")
        == [
          "env", "__HOME_SYNC_QUIET=1", "AGENT=opencode", "zsh", "-i", "-c",
          #"__space_agent_start opencode here "$1"; exec zsh -i"#, "zsh",
          "Read the Handoff in NOTES.md and do the work, following AGENTS.md",
        ])
    #expect(
      SpaceIntake.handoffProgram(name: "PLT-1-fix-login", agent: "claude")
        == [
          "env", "__HOME_SYNC_QUIET=1", "AGENT=claude", "zsh", "-i", "-c",
          #"__space_agent_start claude here "$1" --name "$2"; exec zsh -i"#, "zsh",
          "Read the Handoff in NOTES.md and do the work, following AGENTS.md", "PLT-1-fix-login",
        ])
  }

  @Test func terminalOfAReplyIsItsTerminalField() {
    #expect(SpaceRun.terminal(inReply: #"{"space":"s","tab":"t","terminal":"w1"}"#) == "w1")
    #expect(SpaceRun.terminal(inReply: "nope") == nil)
  }

  @Test func aRepositoryInNoSpaceOffersANewSpaceFirst() {
    #expect(SpaceRun.homelessChoices(inRepository: true) == [.newSpace, .addToSpace, .catchall])
    #expect(SpaceRun.homelessChoices(inRepository: false) == [.catchall])
  }
}
