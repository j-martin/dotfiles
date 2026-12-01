import Foundation
import Testing

@testable import NailgunCore

@Suite struct TerminalLogTests {
  @Test func replacesTheRobbyrussellPrompt() {
    #expect(
      TerminalLog.markdown("➜  catalog git:(main) ✗ ls -l\ntotal 0\n➜  catalog git:(main) ✗ ")
        == "```console\n$ ls -l\ntotal 0\n```")
  }

  @Test func replacesThePromptOutsideARepository() {
    #expect(TerminalLog.markdown("➜  ~ echo hi\nhi") == "```console\n$ echo hi\nhi\n```")
  }

  @Test func replacesTheBashPrompt() {
    #expect(TerminalLog.markdown("someone@host:~/src$ make\nok") == "```console\n$ make\nok\n```")
  }

  @Test func keepsOutputWithoutPrompt() {
    #expect(TerminalLog.markdown("  a  \n\nb\n") == "```console\n  a\n\nb\n```")
  }

  @Test func lengthensTheFenceAroundBackticks() {
    #expect(TerminalLog.markdown("```\nx\n```") == "````console\n```\nx\n```\n````")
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
