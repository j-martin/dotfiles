import Foundation
import Testing

@testable import NailgunCore

@Suite struct TerminalLogTests {
  @Test func replacesTheRobbyrussellPrompt() {
    #expect(
      TerminalLog.markdown("➜  catalog git:(main) ✗ ls -l\ntotal 0\n➜  catalog git:(main) ✗ ")
        == "```\n$ ls -l\ntotal 0\n```")
  }

  @Test func replacesThePromptOutsideARepository() {
    #expect(TerminalLog.markdown("➜  ~ echo hi\nhi") == "```\n$ echo hi\nhi\n```")
  }

  @Test func replacesTheBashPrompt() {
    #expect(TerminalLog.markdown("someone@host:~/src$ make\nok") == "```\n$ make\nok\n```")
  }

  @Test func keepsOutputWithoutPrompt() {
    #expect(TerminalLog.markdown("  a  \n\nb\n") == "```\n  a\n\nb\n```")
  }

  @Test func lengthensTheFenceAroundBackticks() {
    #expect(TerminalLog.markdown("```\nx\n```") == "````\n```\nx\n```\n````")
  }

  @Test func returnsNilForABarePrompt() {
    #expect(TerminalLog.markdown("➜  catalog git:(main) \n\n") == nil)
  }

  @Test func recognizesTerminalApps() {
    var entry = ClipboardEntry(text: "ls", date: Date(timeIntervalSince1970: 0), app: "dev.herdr.app")
    #expect(TerminalLog.isTerminal(entry))
    entry.app = "com.google.Chrome"
    #expect(!TerminalLog.isTerminal(entry))
  }
}

@Suite struct TerminalUnwrapTests {
  private let wrapped = """
    The quick brown fox jumps over the lazy dog and keeps on running far
      away from the farm, until night.

    - a short item
    """

  @Test func joinsTheWrappedLines() {
    #expect(
      TerminalLog.unwrapped(wrapped)
        == "The quick brown fox jumps over the lazy dog and keeps on running far away from the farm, until night.\n\n- a short item"
    )
  }

  @Test func keepsShortLines() {
    #expect(TerminalLog.unwrapped("short\nlines") == nil)
  }
}
