import Foundation
import NailgunCore

/// `nailgun open <path> [line] [column]`: opens a file in the editor picked by the `editor` setting of `nailgun.yaml`.
enum OpenCommand {
  static let usage = """
    Usage: nailgun open <path> [line] [column]
      Opens the file at its line and column, both optional and possibly empty, in the editor of its extension or the
      default one of the `editor` setting in ~/.config/nailgun/nailgun.yaml.
    """

  /// Seconds the editor command is watched for an early failure, e.g. emacsclient without a server, before it is left
  /// running, e.g. an IDE binary that starts the IDE.
  private static let failureWindow: TimeInterval = 2

  /// Runs the command with its `arguments`, those after `open`.
  static func run(_ arguments: [String]) {
    guard (1...3).contains(arguments.count), let path = arguments.first, !path.isEmpty else {
      fail(usage)
    }
    let line = arguments.dropFirst().first.flatMap { Int($0) }
    let column = arguments.dropFirst(2).first.flatMap { Int($0) }
    let absolute = URL(fileURLWithPath: Paths.expand(path)).standardizedFileURL.path
    let config = Settings().value("editor", as: EditorConfig.self) ?? EditorConfig()
    do {
      let editor = try config.editor(for: absolute)
      let command = EditorChoice.arguments(editor.command.command, path: absolute, line: line, column: column)
      try launch(command)
      if let app = editor.command.app {
        try launch(["/usr/bin/open", "-a", app])
      }
    } catch {
      fail("\(error)")
    }
  }

  private static func launch(_ command: [String]) throws {
    guard let program = command.first, let path = Shell.which(program) else {
      throw Shell.Failure(command: command.joined(separator: " "), status: 127, output: "not found")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = Array(command.dropFirst())
    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = Shell.paths.joined(separator: ":")
    process.environment = environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    let deadline = Date().addingTimeInterval(failureWindow)
    while process.isRunning && Date() < deadline {
      Thread.sleep(forTimeInterval: 0.05)
    }
    if !process.isRunning && process.terminationStatus != 0 {
      throw Shell.Failure(command: command.joined(separator: " "), status: process.terminationStatus, output: "failed")
    }
  }
}
