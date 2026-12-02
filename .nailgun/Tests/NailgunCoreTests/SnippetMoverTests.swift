import Foundation
import Testing

@testable import NailgunCore

@Suite struct SnippetMoverTests {
  private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path

  private var publicDirectory: String { root + "/public" }
  private var privateDirectory: String { root + "/private" }

  private var config: SnippetsConfig {
    var config = SnippetsConfig()
    config.directories = [publicDirectory, root + "/generated", privateDirectory]
    config.newSnippetsFile = privateDirectory + "/new.yaml"
    return config
  }

  private func write(_ content: String, to path: String) throws {
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try content.write(toFile: path, atomically: true, encoding: .utf8)
  }

  private func read(_ path: String) throws -> String {
    return try String(contentsOfFile: path, encoding: .utf8)
  }

  @Test func tellsPublicPrivateAndOtherSnippetsApart() {
    #expect(
      SnippetMover.visibility(
        of: Snippet(text: "a", source: publicDirectory + "/a.yaml", sourceIndex: 0), config: config)
        == .public)
    #expect(
      SnippetMover.visibility(
        of: Snippet(text: "a", source: privateDirectory + "/a.yaml", sourceIndex: 0), config: config) == .private)
    #expect(
      SnippetMover.visibility(
        of: Snippet(text: "a", source: root + "/generated/a.yaml", sourceIndex: 0), config: config)
        == .other)
    #expect(SnippetMover.visibility(of: Snippet(text: "a"), config: config) == .other)
  }

  @Test func fileSnippetsBelongToTheDirectoryOfTheirGroup() {
    let snippet = Snippet(text: "a", source: publicDirectory + "/code/hbash.sh")
    #expect(SnippetMover.visibility(of: snippet, config: config) == .public)
    #expect(SnippetMover.destination(of: snippet, config: config) == nil)
  }

  @Test func movesToTheFileOfTheSameNameInTheOtherDirectory() {
    let snippet = Snippet(text: "a", source: publicDirectory + "/gcp.yaml", sourceIndex: 1)
    #expect(SnippetMover.destination(of: snippet, config: config) == privateDirectory + "/gcp.yaml")
    let back = Snippet(text: "a", source: privateDirectory + "/gcp.yaml", sourceIndex: 0)
    #expect(SnippetMover.destination(of: back, config: config) == publicDirectory + "/gcp.yaml")
  }

  @Test func movesASnippetToANewFileWithTheGroupHeader() throws {
    let source = publicDirectory + "/gcp.yaml"
    try write(
      """
      name: GCP
      prefix: ';g'
      snippets:
        - trigger: a
          text: A
        # About b
        - trigger: b
          text: B

      """, to: source)
    let loaded = SnippetLoader.load(directories: [publicDirectory])
    let snippet = try #require(loaded.groups.first?.snippets.first)
    let destination = try #require(SnippetMover.destination(of: snippet, config: config))
    try SnippetMover.move(snippet, to: destination)
    let (moved, _) = try SnippetLoader.loadFile(path: destination)
    #expect(moved == SnippetGroup(name: "GCP", prefix: ";g", snippets: [Snippet(trigger: "a", text: "A")]))
    #expect(
      try read(source) == """
        name: GCP
        prefix: ";g"
        snippets:
          # About b
          - trigger: b
            text: B

        """)
  }

  @Test func appendsASnippetToAnExistingListFile() throws {
    try write("- trigger: x\n  text: X\n", to: privateDirectory + "/misc.yaml")
    try write("- trigger: y\n  text: Y\n", to: publicDirectory + "/misc.yaml")
    let snippet = Snippet(text: "X", source: privateDirectory + "/misc.yaml", sourceIndex: 0)
    try SnippetMover.move(snippet, to: publicDirectory + "/misc.yaml")
    #expect(try SnippetLoader.loadFile(path: publicDirectory + "/misc.yaml").0.snippets.map(\.text) == ["Y", "X"])
    #expect(try SnippetLoader.loadFile(path: privateDirectory + "/misc.yaml").0.snippets.isEmpty)
  }

  @Test func deletesASnippetOfAGroupFile() throws {
    try write("- trigger: x\n  text: X\n- trigger: y\n  text: Y\n", to: privateDirectory + "/misc.yaml")
    try SnippetMover.delete(Snippet(text: "X", source: privateDirectory + "/misc.yaml", sourceIndex: 0))
    #expect(try SnippetLoader.loadFile(path: privateDirectory + "/misc.yaml").0.snippets.map(\.text) == ["Y"])
  }

  @Test func deletesTheFileOfAFileSnippet() throws {
    try write("echo hi\n", to: publicDirectory + "/code/hi.sh")
    try SnippetMover.delete(Snippet(text: "echo hi", source: publicDirectory + "/code/hi.sh"))
    #expect(!FileManager.default.fileExists(atPath: publicDirectory + "/code/hi.sh"))
  }

  @Test func refusesToDeleteASnippetWhoseFileChanged() throws {
    try write("- trigger: x\n  text: X\n", to: privateDirectory + "/misc.yaml")
    #expect(throws: SnippetMover.MoveError.self) {
      try SnippetMover.delete(Snippet(text: "Old", source: privateDirectory + "/misc.yaml", sourceIndex: 0))
    }
    #expect(try SnippetLoader.loadFile(path: privateDirectory + "/misc.yaml").0.snippets.map(\.text) == ["X"])
  }

  @Test func refusesToMoveASnippetWhoseFileChanged() throws {
    try write("- trigger: x\n  text: X\n", to: privateDirectory + "/misc.yaml")
    let snippet = Snippet(text: "Old", source: privateDirectory + "/misc.yaml", sourceIndex: 0)
    #expect(throws: SnippetMover.MoveError.self) {
      try SnippetMover.move(snippet, to: publicDirectory + "/misc.yaml")
    }
    #expect(!FileManager.default.fileExists(atPath: publicDirectory + "/misc.yaml"))
  }

  @Test func keepsTheCommentsOfARemovedLastSnippetAtTheEnd() {
    let (comments, trailing) = SnippetFormatter.commentsWithout(
      1, comments: [0: ["# a"], 1: ["# b"]], trailing: ["# end"], count: 1)
    #expect(comments == [0: ["# a"]])
    #expect(trailing == ["# b", "# end"])
  }
}
