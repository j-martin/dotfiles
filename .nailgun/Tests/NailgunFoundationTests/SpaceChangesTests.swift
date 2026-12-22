import Testing

@testable import NailgunFoundation

@Suite struct SpaceChangesTests {
  /// A git answering each command by its subcommand, the `-c` option skipped.
  private func git(_ outputs: [String: String]) -> SpaceChanges.Git {
    return { arguments, _ in
      let command = arguments.first == "-c" ? arguments[2] : arguments[0]
      let key = command == "diff" ? command + " " + (arguments.contains("--name-only") ? "HEAD" : "base") : command
      return outputs[key]
    }
  }

  @Test func listsTheBranchChangesAndTheUntrackedOnesByPath() {
    let changes = SpaceChanges.changes(
      in: "/s/api", repository: "api",
      git: git([
        "merge-base": "abc", "diff base": "M\0b.swift\0A\0a b.swift\0D\0c.swift\0", "diff HEAD": "b.swift\0",
        "ls-files": "new.txt\0",
      ]))
    #expect(changes.map(\.path) == ["a b.swift", "b.swift", "c.swift", "new.txt"])
    #expect(changes.map(\.status) == ["A", "M", "D", "?"])
    #expect(changes.map(\.uncommitted) == [false, true, false, true])
    #expect(changes[0].file == "/s/api/a b.swift")
    #expect(changes.map(SpaceChanges.label)[1...2] == ["M* api/b.swift", "D  api/c.swift"])
  }

  @Test func withoutABaseOnlyTheUncommittedChanges() {
    var bases: [String] = []
    let changes = SpaceChanges.changes(in: "/s/x", repository: "x") { arguments, _ in
      if arguments.contains("--name-status") {
        bases.append(arguments.last ?? "")
        return "M\0a\0"
      }
      return arguments.contains("--name-only") ? "a\0" : nil
    }
    #expect(bases == ["HEAD"])
    #expect(changes.map(\.uncommitted) == [true])
  }
}
