import Testing

@testable import MinigunCore

@Suite struct CommandHelpTests {
  let help = CommandHelp(aliases: ["a": "arrange", "g": "git"], passThrough: ["git"])
  let usage = """
    Usage: x <command>

    Commands:
      arrange [--dry-run]                      Lay Herdr out
                                               after the spaces
      browser|finder <command>                 Script apps
      pr add <url>                             Append a PR
      pr checkout <url>                        Check out a PR

    A note.
    """

  @Test func expandsAShortAlias() {
    #expect(help.expand(["a", "--dry-run"]) == ["arrange", "--dry-run"])
  }

  @Test func asksForTheHelpOfACommand() {
    #expect(help.helpTopic(["arrange", "--dry-run", "--help"]) == "arrange")
  }

  @Test func asksForTheHelpOfAnAliasNamedAfterHelp() {
    #expect(help.helpTopic(["help", "a"]) == "arrange")
  }

  @Test func leavesAHelpAfterTheOptionsEnd() {
    #expect(help.helpTopic(["arrange", "--", "--help"]) == nil)
  }

  @Test func leavesTheHelpOfAPassedThroughCommandToIt() {
    #expect(help.helpTopic(["git", "log", "--help"]) == nil)
  }

  @Test func answersALoneHelpOfAPassedThroughCommand() {
    #expect(help.helpTopic(["git", "--help"]) == "git")
  }

  @Test func printsTheEntryOfACommandWithItsAlias() {
    #expect(
      help.entries(of: "arrange", in: usage)
        == """
          arrange [--dry-run]                      Lay Herdr out
                                                   after the spaces

        Alias: a
        """)
  }

  @Test func printsEveryEntryOfACommandFamily() {
    #expect(help.entries(of: "pr", in: usage)?.components(separatedBy: "\n").count == 2)
  }

  @Test func findsACommandSharingItsEntry() {
    #expect(help.entries(of: "finder", in: usage)?.contains("Script apps") == true)
  }

  @Test func findsNoEntryOfAnUnknownCommand() {
    #expect(help.entries(of: "nope", in: usage) == nil)
  }
}
