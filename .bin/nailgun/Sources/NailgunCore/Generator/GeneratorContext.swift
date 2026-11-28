import Foundation

/// An error of a snippet source, its message giving the context, e.g. `fetching acme: ...`.
public struct GeneratorError: Error, CustomStringConvertible {
  public var description: String

  /// Returns an error with `description`.
  public init(_ description: String) {
    self.description = description
  }
}

/// What the snippet sources need: the output directory, a way to run `gh` and `gcloud`, and to print the outcome.
public struct GeneratorContext: Sendable {
  /// Runs `program` with `arguments` and returns its stdout, throwing with its stderr when it fails.
  public typealias Runner = @Sendable (_ program: String, _ arguments: [String]) throws -> Data

  public var directory: String
  public var runner: Runner
  public var output: @Sendable (String) -> Void

  /// Returns a context writing to `directory`, running commands with `runner` and printing lines with `output`.
  public init(directory: String, runner: @escaping Runner, output: @escaping @Sendable (String) -> Void) {
    self.directory = directory
    self.runner = runner
    self.output = output
  }

  /// Returns the stdout of `program` run with `arguments`.
  func run(_ program: String, _ arguments: String...) throws -> Data {
    return try runner(program, arguments)
  }

  /// Returns the stdout of `program` run with `arguments` as text.
  func text(_ program: String, _ arguments: String...) throws -> String {
    return String(decoding: try runner(program, arguments), as: UTF8.self)
  }

  /// Returns the stdout of `program` run with `arguments` decoded from JSON, `what` naming it in the error.
  func json<T: Decodable>(_ type: T.Type, what: String, _ program: String, _ arguments: String...) throws -> T {
    let data = try runner(program, arguments)
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw GeneratorError("decoding \(what): \(error)")
    }
  }

  /// Returns the path of `file` in the output directory.
  func path(_ file: String) -> String {
    return (directory as NSString).appendingPathComponent(file)
  }

  /// Writes `group` to `file` in the output directory and prints the outcome.
  func write(_ file: String, _ group: GeneratedGroup) throws {
    let path = path(file)
    if try GeneratorFiles.write(path: path, data: try group.yaml()) {
      output("Wrote \(group.snippets.count) snippets to \(path)")
    } else {
      output("\(group.snippets.count) snippets unchanged in \(path)")
    }
  }

  /// Removes the files of the output directory starting with `prefix` that are not in `keep`, e.g. of a removed
  /// organization, and prints each one removed.
  func removeStaleFiles(prefix: String, keep: Set<String>) throws {
    for path in try GeneratorFiles.removeStaleFiles(directory: directory, prefix: prefix, keep: keep) {
      output("Removed \(path)")
    }
  }
}
