import Foundation

#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

/// Where a git command talks: the terminal, its programs attached to it and its questions asked there, or files for an
/// unattended run (e.g. the mesh's pull), which asks nothing.
public struct GitConsole {
  /// The descriptor the programs read, the terminal's when nil.
  public let input: Int32?
  /// The descriptor everything is written to, stdout when nil.
  public let output: Int32?
  /// Asks the questions; nil when nobody can answer.
  public let prompter: Prompter?

  /// Returns a console on `output`, reading `input`, asking `prompter`.
  public init(input: Int32?, output: Int32?, prompter: Prompter?) {
    self.input = input
    self.output = output
    self.prompter = prompter
  }

  /// The terminal of this process, asking nothing when it has none to ask (e.g. an agent's shell).
  public static var terminal: GitConsole {
    return GitConsole(input: nil, output: nil, prompter: TerminalPrompter.isInteractive() ? TerminalPrompter() : nil)
  }

  /// Whether it writes to a terminal, e.g. a pseudo-terminal prefixing its lines (`PrefixedOutput`).
  public var isTerminal: Bool {
    return isatty(output ?? STDOUT_FILENO) == 1
  }

  /// Writes `text` and a newline, unbuffered so it stays in order with what the programs write.
  public func print(_ text: String = "") {
    write(text + "\n", to: output ?? STDOUT_FILENO)
  }

  /// Writes `text` and a newline to stderr, or to `output` when set.
  public func printError(_ text: String) {
    write(text + "\n", to: output ?? STDERR_FILENO)
  }

  /// Runs `program` attached to the console in `directory`, `environment` added, and returns its exit status.
  public func run(_ program: String, _ arguments: [String], in directory: String, environment: [String: String])
    throws -> Int32
  {
    return try Shell.runAttached(
      program, arguments, in: directory, environment: environment, input: input, output: output)
  }

  /// Returns whether the answer is yes; fails when nobody can answer.
  public func confirm(_ title: String, default fallback: Bool) throws -> Bool {
    guard let prompter else {
      throw GitFailure("No terminal to ask: \(title)")
    }
    return try prompter.confirm(title, default: fallback)
  }

  /// Returns the index of the item of `items` picked; fails when nobody can answer.
  public func pickOne(_ title: String, items: [String]) throws -> Int {
    guard let prompter else {
      throw GitFailure("No terminal to ask: \(title)")
    }
    return try prompter.pickOne(title, items: items, preselected: nil)
  }

  private func write(_ text: String, to descriptor: Int32) {
    var bytes = Array(text.utf8)[...]
    while !bytes.isEmpty {
      let count = bytes.withUnsafeBytes { Foundation.write(descriptor, $0.baseAddress, $0.count) }
      if count <= 0 {
        return
      }
      bytes = bytes.dropFirst(count)
    }
  }
}

/// Why a git command stopped, shown as its failure.
public struct GitFailure: Error, CustomStringConvertible {
  public let description: String

  /// Returns the failure, `description` saying why.
  public init(_ description: String) {
    self.description = description
  }
}
