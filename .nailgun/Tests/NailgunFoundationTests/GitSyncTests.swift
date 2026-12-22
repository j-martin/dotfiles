import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct GitSyncTests {
  @Test func readsTheAutocommitListWithItsExclusions() {
    let list = GitAutocommit.parse("# apps\n\ndir/*.md\n!dir/notes.md\nfile.json")
    #expect(list.paths == [":(top)dir/*.md", ":(top)file.json"])
    #expect(list.excluded == [":(top,exclude)dir/notes.md"])
    #expect(GitAutocommit.name(":(top)dir/*.md") == "dir/*.md")
  }

  @Test func startsNoRebuildWhenNoMeshSyncLeftOnePending() throws {
    let store = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: store) }
    var printed: [String] = []
    #expect(try !HomeSync.rebuildPending(print: { printed.append($0) }, storePath: store))
    try HomeSync.setRebuildPending(false, storePath: store)
    #expect(try !HomeSync.rebuildPending(print: { printed.append($0) }, storePath: store))
    try HomeSync.setRebuildPending(true, storePath: store)
    #expect(try NailgunStore(path: store).read(HomeSync.rebuildDocument, as: Bool.self) == true)
    #expect(printed.isEmpty)
  }

  @Test func installsTheMiseToolsThenRebuildsOnANailgunChangeElseReloads() {
    #expect(
      HomeSync.actions(changed: [".nailgun/Sources/A.swift"], linux: false) == [.installMiseTools, .rebuildNailgun])
    #expect(
      HomeSync.actions(changed: [".nailgun/Sources/A.swift"], linux: true) == [.installMiseTools, .rebuildNailgunCore])
    #expect(HomeSync.actions(changed: [".config/x"], linux: false) == [.installMiseTools, .reloadConfig])
    #expect(HomeSync.actions(changed: [], linux: true) == [.installMiseTools])
    #expect(
      HomeSync.actions(changed: [".spacemacs.d/spacemacs.lock"], linux: false)
        == [.installMiseTools, .reloadConfig, .checkSpacemacsLock])
  }

  @Test func findsTheWordWipOnly() {
    #expect(GitSync.isWip("abc1234 WIP: half done"))
    #expect(GitSync.isWip("abc1234 nailgun, wip"))
    #expect(!GitSync.isWip("abc1234 nailgun, wipe the cache"))
    #expect(!GitSync.isWip("abc1234 swipe_wip_x"))
  }

  @Test func readsTheOptions() throws {
    let options = try GitCLI.syncOptions(["--no-pull", "--base", "abc", "--leak-check", "claude", "--from-part", "3"])
    #expect(!options.pull)
    #expect(options.base == "abc")
    #expect(options.leakCheck == "claude")
    #expect(options.fromPart == 3)
    #expect(throws: GitFailure.self) { try GitCLI.syncOptions(["--from-part", "0"]) }
    #expect(throws: GitFailure.self) { try GitCLI.syncOptions(["--push"]) }
  }

  @Test func keepsTheHeadersAndAddedLinesThenTheMessages() {
    let diff = "diff --git a/f b/f\nindex 1..2\n--- a/f\n+++ b/f\n@@ -1 +1 @@\n-old\n+new\n"
    #expect(
      GitLeakCheck.leakDiff(diff: diff, messages: "title\n\nbody\n")
        == "diff --git a/f b/f\n+++ b/f\n+new\ndiff --git a/COMMIT_MESSAGES b/COMMIT_MESSAGES\n+title\n+\n+body\n")
    #expect(GitLeakCheck.leakDiff(diff: diff, messages: "") == "diff --git a/f b/f\n+++ b/f\n+new\n")
  }

  @Test func locatesTheFindingsOfGitleaksInTheirFile() {
    let diff =
      "diff --git a/f b/f\n+++ b/f\n+one\ndiff --git a/Mobile/Key.swift b/Mobile/Key.swift\n+++ b/Mobile/Key.swift\n+key\n"
    let report = Data(#"[{"StartLine": 6, "RuleID": "generic-api-key", "Secret": "REDACTED"}]"#.utf8)
    #expect(
      GitLeakCheck.locate(report: report, in: diff)
        == ["In Mobile/Key.swift, line 6 of the diff (generic-api-key)"])
    #expect(GitLeakCheck.file(ofLine: 3, in: diff) == "f")
    #expect(GitLeakCheck.file(ofLine: 0, in: diff) == nil)
    #expect(GitLeakCheck.locate(report: Data("not json".utf8), in: diff).isEmpty)
  }

  @Test func cutsTheDiffBeforeAFileOrRepeatsItsHeader() {
    let diff = "diff --git a\n+1\n+2\ndiff --git b\n+3\n"
    #expect(GitLeakCheck.chunks(diff, maxBytes: 100) == [diff])
    #expect(
      GitLeakCheck.chunks(diff, maxBytes: 18) == ["diff --git a\n+1\n", "diff --git a\n+2\n", "diff --git b\n+3\n"])
  }

  @Test func readsTheFindingsInProseKeepingUserPathsOnly() {
    let reply = """
      Here: ```{"findings": [
        {"type": "secret", "file": "a", "value": "tok", "reason": "a token"},
        {"type": "path", "file": "b", "value": "/usr/bin/x", "reason": "system"},
        {"type": "path", "file": "c", "value": "/Users/x/y", "reason": "home"}]}```
      """
    #expect(
      GitLeakCheck.findings(in: reply) == ["- [secret] a: tok\n  a token", "- [path] c: /Users/x/y\n  home"])
    #expect(GitLeakCheck.findings(in: #"{"findings": []}"#) == [])
    #expect(GitLeakCheck.findings(in: "no JSON") == nil)
  }

  @Test func pullsUnattendedRunningTheHooksAndAutocommit() throws {
    let temp = try TemporaryDirectory()
    let origin = temp.path + "/origin.git"
    let here = temp.path + "/here"
    let there = temp.path + "/there"
    try Shell.run("git", ["init", "--quiet", "--bare", "--initial-branch=main", origin])
    let noHooks = temp.path + "/no-hooks"
    try FileManager.default.createDirectory(atPath: noHooks, withIntermediateDirectories: true)
    for clone in [here, there] {
      try Shell.run("git", ["clone", "--quiet", origin, clone])
      let settings = [
        ("user.name", "t"), ("user.email", "t@t"), ("commit.gpgsign", "false"), ("pull.rebase", "false"),
        ("core.hooksPath", noHooks),
      ]
      for (key, value) in settings {
        try Shell.run("git", ["-C", clone, "config", key, value])
      }
    }
    try "a\n".write(toFile: there + "/a", atomically: true, encoding: .utf8)
    try Shell.run("git", ["-C", there, "add", "a"])
    try Shell.run("git", ["-C", there, "commit", "--quiet", "--message", "a"])
    try Shell.run("git", ["-C", there, "push", "--quiet", "origin", "main"])
    try Shell.run("git", ["-C", here, "pull", "--quiet", "origin", "main"])
    try Shell.run("git", ["-C", here, "branch", "--quiet", "--set-upstream-to=origin/main"])

    try "b\n".write(toFile: there + "/b", atomically: true, encoding: .utf8)
    try Shell.run("git", ["-C", there, "add", "b"])
    try Shell.run("git", ["-C", there, "commit", "--quiet", "--message", "b"])
    try Shell.run("git", ["-C", there, "push", "--quiet"])

    let hooks = here + "/.git-sync-hooks/post-pull"
    try FileManager.default.createDirectory(atPath: hooks, withIntermediateDirectories: true)
    let hook = hooks + "/10-record"
    try "#!/bin/sh\necho \"$GIT_SYNC_BEFORE $GIT_SYNC_AFTER\" > \"$PWD/.pulled\"\necho hook ran\n"
      .write(toFile: hook, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook)
    try ".git-sync-hooks\n.pulled\nnotes\n".write(
      toFile: here + "/.git/info/exclude", atomically: true, encoding: .utf8)
    try "notes\n".write(toFile: here + "/.git-sync-autocommit", atomically: true, encoding: .utf8)
    try Shell.run("git", ["-C", here, "add", ".git-sync-autocommit"])
    try Shell.run("git", ["-C", here, "commit", "--quiet", "--message", "autocommit list"])
    try "n\n".write(toFile: here + "/notes", atomically: true, encoding: .utf8)
    let before = try Self.git(here, "rev-parse", "HEAD")

    let log = temp.path + "/log"
    let output = open(log, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    let input = open("/dev/null", O_RDONLY)
    var options = GitSync.Options()
    options.pullOnly = true
    try GitSync(
      options: options, console: GitConsole(input: input, output: output, prompter: nil), directory: here
    ).run()
    close(output)
    close(input)

    let printed = try String(contentsOfFile: log, encoding: .utf8)
    #expect(printed.contains("Auto-committed: notes"))
    #expect(printed.contains("hook ran"))
    #expect(printed.contains("Pulled; 3 commits left to push here (--pull-only)."))
    #expect(FileManager.default.fileExists(atPath: here + "/b"))
    let recorded = try String(contentsOfFile: here + "/.pulled", encoding: .utf8)
    let autocommitted = try Self.git(here, "rev-parse", "HEAD^1")
    #expect(autocommitted != before)
    #expect(try Self.git(here, "log", "-1", "--format=%s", autocommitted) == "sync, auto-commit notes")
    #expect(recorded == "\(autocommitted) \(try Self.git(here, "rev-parse", "HEAD"))\n")
  }

  @Test func stopsOnUncommittedChangesWithoutAsking() throws {
    let temp = try TemporaryDirectory()
    try Shell.run("git", ["init", "--quiet", temp.path])
    try "x\n".write(toFile: temp.path + "/x", atomically: true, encoding: .utf8)
    let output = open("/dev/null", O_WRONLY)
    defer { close(output) }
    let sync = GitSync(
      options: GitSync.Options(), console: GitConsole(input: nil, output: output, prompter: nil), directory: temp.path)
    #expect { try sync.run() } throws: { ($0 as? GitFailure)?.description.hasPrefix("Uncommitted changes") == true }
  }

  private static func git(_ directory: String, _ arguments: String...) throws -> String {
    return String(decoding: try Shell.run("git", ["-C", directory] + arguments), as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
