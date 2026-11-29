import Foundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct GeneratorFilesTests {
  @Test func writeSkipsUnchangedContent() throws {
    let path = (try GeneratorFixture.temporaryDirectory() as NSString).appendingPathComponent("snippets.yaml")
    let data = try GeneratedGroup(name: "x", snippets: [GeneratedSnippet(description: "Jane Doe", text: "jdoe")]).yaml()
    #expect(try GeneratorFiles.write(path: path, data: data))
    #expect(try !GeneratorFiles.write(path: path, data: data))
  }

  @Test func writeCreatesTheDirectory() throws {
    let directory = (try GeneratorFixture.temporaryDirectory() as NSString).appendingPathComponent("missing")
    let path = (directory as NSString).appendingPathComponent("snippets.yaml")
    #expect(try GeneratorFiles.write(path: path, data: Data("{}\n".utf8)))
    #expect(FileManager.default.fileExists(atPath: path))
  }

  @Test func yamlReadsBackAsTheGroup() throws {
    let group = GeneratedGroup(
      name: "A", snippets: [GeneratedSnippet(description: "b: c", text: "line 1\nline 2 🙂")])
    #expect(try YAMLDecoder().decode(GeneratedGroup.self, from: group.yaml()) == group)
  }

  @Test func yamlOfAnEmptyGroupHasAnEmptyList() throws {
    let yaml = String(decoding: try GeneratedGroup(name: "A", snippets: []).yaml(), as: UTF8.self)
    #expect(yaml.hasSuffix("name: A\nsnippets: []\n"))
  }

  @Test func groupsAreSortedByDescriptionIgnoringCase() {
    let group = GeneratedGroup(
      name: "G",
      snippets: [GeneratedSnippet(description: "b", text: "1"), GeneratedSnippet(description: "A", text: "2")])
    #expect(group.snippets.map(\.description) == ["A", "b"])
  }

  @Test func safeFileNameSanitizesTheName() {
    #expect(GCPProjects.projectsFile("example.com") == "gcp-projects-example.com.yaml")
    #expect(GCPProjects.projectsFile("My Org / Tests") == "gcp-projects-my-org-tests.yaml")
  }

  @Test func removeStaleFilesKeepsWrittenFiles() throws {
    let directory = try GeneratorFixture.temporaryDirectory()
    for file in ["gcp-projects-a.yaml", "gcp-projects-b.yaml", "coworkers-github.yaml"] {
      try GeneratorFixture.write("{}", to: file, in: directory)
    }
    _ = try GeneratorFiles.removeStaleFiles(
      directory: directory, prefix: GCPProjects.filePrefix, keep: ["gcp-projects-a.yaml"])
    #expect(try GeneratorFixture.files(in: directory) == ["coworkers-github.yaml", "gcp-projects-a.yaml"])
  }

  @Test func removeStaleFilesIgnoresAMissingDirectory() throws {
    let directory = (try GeneratorFixture.temporaryDirectory() as NSString).appendingPathComponent("missing")
    #expect(try GeneratorFiles.removeStaleFiles(directory: directory, prefix: "x", keep: []).isEmpty)
  }

  @Test func concurrentMapKeepsOrder() throws {
    #expect(try Concurrent.map([1, 2, 3], workers: 2) { $0 * 10 } == [10, 20, 30])
  }

  @Test func concurrentMapReturnsErrors() {
    #expect(throws: GeneratorError.self) {
      try Concurrent.map([1, 2], workers: 2) { value in
        if value == 2 {
          throw GeneratorError("denied")
        }
        return value
      }
    }
  }

  @Test func concurrentMapLimitsTheWorkers() throws {
    let running = Concurrent.Locked((current: 0, maximum: 0))
    _ = try Concurrent.map(Array(0..<20), workers: 3) { value in
      running.withLock {
        $0.current += 1
        $0.maximum = max($0.maximum, $0.current)
      }
      Thread.sleep(forTimeInterval: 0.005)
      running.withLock { $0.current -= 1 }
      return value
    }
    #expect(running.withLock { $0.maximum } <= 3)
  }
}

/// A fake `gh` or `gcloud`: returns the stdout of the arguments joined with spaces, or throws its error.
typealias FakeCommand = @Sendable (_ arguments: String) throws -> String

/// Helpers of the generator tests.
enum GeneratorFixture {
  /// Returns a context writing to `directory`, running `command` instead of the real programs, discarding the output.
  static func context(directory: String = "", _ command: @escaping FakeCommand) -> GeneratorContext {
    return GeneratorContext(
      directory: directory,
      runner: { _, arguments in Data(try command(arguments.joined(separator: " ")).utf8) },
      output: { _ in })
  }

  /// Returns a context writing to `directory`, reading `github`, running no program, discarding the output.
  static func context(directory: String = "", github: GitHubSource) -> GeneratorContext {
    return GeneratorContext(
      directory: directory, runner: { program, _ in throw GeneratorError("unexpected \(program)") }, github: github,
      output: { _ in })
  }

  /// Returns a new empty temporary directory.
  static func temporaryDirectory() throws -> String {
    let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("nailgun-generator-\(UUID().uuidString)")
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
  }

  /// Writes `content` to `file` in `directory`.
  static func write(_ content: String, to file: String, in directory: String) throws {
    try content.write(
      toFile: (directory as NSString).appendingPathComponent(file), atomically: true, encoding: .utf8)
  }

  /// Returns the content of `file` in `directory`.
  static func read(_ file: String, in directory: String) throws -> String {
    return try String(contentsOfFile: (directory as NSString).appendingPathComponent(file), encoding: .utf8)
  }

  /// Returns the group of `file` in `directory`.
  static func group(_ file: String, in directory: String) throws -> GeneratedGroup {
    let data = try Data(contentsOf: URL(fileURLWithPath: (directory as NSString).appendingPathComponent(file)))
    return try YAMLDecoder().decode(GeneratedGroup.self, from: data)
  }

  /// Returns the sorted file names of `directory`.
  static func files(in directory: String) throws -> [String] {
    return try FileManager.default.contentsOfDirectory(atPath: directory).sorted()
  }
}
