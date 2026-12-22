import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpacesHistoryTests {
  private func write(_ text: String, _ path: String) throws {
    try text.write(toFile: path, atomically: true, encoding: .utf8)
  }

  private func tracked(_ history: SpacesHistory) throws -> [String] {
    let listed = String(decoding: try history.git(["ls-files"]), as: UTF8.self)
    return listed.split(separator: "\n").map(String.init).sorted()
  }

  @Test func commitsOnlyTheSpacesOwnFiles() throws {
    let temp = try TemporaryDirectory()
    let space = try temp.directory("spaces/20261201-a")
    try write("name: a\n", space + "/space.yaml")
    try write("notes\n", space + "/NOTES.md")
    try write("generated\n", space + "/AGENTS.md")
    try FileManager.default.createSymbolicLink(atPath: space + "/CLAUDE.md", withDestinationPath: "AGENTS.md")
    let repository = try temp.directory("spaces/20261201-a/api")
    try write("gitdir: /elsewhere\n", repository + "/.git")
    try write("readme\n", repository + "/README.md")
    let notes = try temp.directory("spaces/20261201-a/notes")
    try write("k\n", notes + "/k.txt")
    let contexts = try temp.directory("spaces/20261201-a/contexts")
    try FileManager.default.createSymbolicLink(atPath: contexts + "/etc", withDestinationPath: "/etc")
    let intake = try temp.directory("spaces/intake/20261201-x")
    try write("i\n", intake + "/notes.md")
    try write("{}\n", intake + "/data.json")
    let history = SpacesHistory(root: temp.path + "/spaces")
    #expect(history.commit("sync --all"))
    #expect(
      try tracked(history) == [
        "20261201-a/NOTES.md", "20261201-a/notes/k.txt", "20261201-a/space.yaml", "intake/20261201-x/notes.md",
      ])
    #expect(FileManager.default.fileExists(atPath: temp.path + "/spaces/.git/HEAD"))
    #expect(!history.commit("sync --all"))
  }

  @Test func tracksASpaceMovedToTheArchive() throws {
    let temp = try TemporaryDirectory()
    let space = try temp.directory("spaces/20261201-a")
    try write("name: a\n", space + "/space.yaml")
    let history = SpacesHistory(root: temp.path + "/spaces")
    history.commit("sync a")
    try FileManager.default.createDirectory(atPath: temp.path + "/spaces/.archive", withIntermediateDirectories: true)
    try FileManager.default.moveItem(atPath: space, toPath: temp.path + "/spaces/.archive/20261201-a")
    try write("2026-12-01T00:00:00Z", temp.path + "/spaces/.archive/20261201-a/.archived-at")
    #expect(history.commit("rm 20261201-a"))
    #expect(try tracked(history) == [".archive/20261201-a/space.yaml"])
  }

  @Test func movesTheFormerHistoryInPlace() throws {
    let temp = try TemporaryDirectory()
    let space = try temp.directory("spaces/20261201-a")
    try write("name: a\n", space + "/space.yaml")
    let root = temp.path + "/spaces"
    let former = root + "/.history.git"
    try Shell.run("git", ["init", "--quiet", "--bare", former])
    try Shell.run("git", ["--git-dir", former, "config", "core.bare", "false"])
    try Shell.run("git", ["--git-dir", former, "config", "core.worktree", root])
    let history = SpacesHistory(root: root)
    #expect(history.commit("sync a"))
    #expect(!FileManager.default.fileExists(atPath: former))
    let log = String(decoding: try Shell.run("git", ["-C", space, "log", "--format=%s"]), as: UTF8.self)
    #expect(log == "sync a\n")
  }
}
