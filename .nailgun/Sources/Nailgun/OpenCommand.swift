import AppKit
import MinigunCore
import NailgunCore

/// `nailgun open`: opens files in the editor picked by the `editor` setting of `nailgun.yaml`.
enum OpenCommand {
  static let usage = """
    Usage: nailgun open [--editor <name>] <path> [line] [column] | <path>... | <reminder-id|url> | -
      Opens the file at its line and column, both optional and possibly empty, or every path, in the editor named, else
      of its extension, else the default one of the `editor` setting in ~/.config/nailgun/nailgun.yaml. A Reminders
      UUID (from `nailgun todo list`) or `x-apple-reminderkit://…` URL opens that task directly in Reminders. `-` opens
      stdin in a temporary file. When the editor command fails, e.g. emacsclient while Emacs is not running, its app is
      started and the command retried until the app is ready. A project based editor (GoLand, IntelliJ) first opens
      the project of the space holding the file (the one shown in Herdr when several do, else the first), then the
      file through the space directory. Paths keep their symlinks, a relative one being taken from $PWD.
    """

  /// Seconds the editor command is watched for an early failure, e.g. emacsclient without a server, before it is left
  /// running, e.g. an IDE binary that starts the IDE.
  private static let failureWindow: TimeInterval = 2
  /// Seconds an editor app just launched is given to start, e.g. Emacs to load its configuration and start its server.
  private static let appStartTimeout: TimeInterval = 60
  /// Seconds between the tries of the editor command while its app starts.
  private static let appStartRetryInterval: TimeInterval = 1

  /// Runs the command with its `arguments`, those after `open`.
  static func run(_ arguments: [String]) {
    let (editor, rest) = OpenArguments.editorOption(arguments)
    guard let request = OpenArguments.parse(rest) else {
      fail(usage)
    }
    let config = Settings().value("editor", as: EditorConfig.self) ?? EditorConfig()
    switch request {
    case .position(let path, let line, let column):
      open(path, line: line, column: column, editor: editor, config: config)
    case .paths(let paths):
      for path in paths {
        open(path, line: nil, column: nil, editor: editor, config: config)
      }
    case .stdin:
      open(stdinFile(), line: nil, column: nil, editor: editor, config: config)
    }
  }

  /// Returns the path of a temporary file holding what is read on stdin.
  private static func stdinFile() -> String {
    let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("editor-stdin-\(UUID().uuidString).txt")
    do {
      try FileHandle.standardInput.readDataToEndOfFile().write(to: URL(fileURLWithPath: path))
    } catch {
      fail("Could not write stdin to \(path): \(error)")
    }
    return path
  }

  private static func open(_ path: String, line: Int?, column: Int?, editor name: String?, config: EditorConfig) {
    if name == nil, let reminderURL = OpenArguments.reminderURL(of: path) {
      Output.log("Opening reminder \(reminderURL.absoluteString)", logger: "open")
      guard NSWorkspace.shared.open(reminderURL) else {
        fail("Could not open reminder \(reminderURL.absoluteString)")
      }
      return
    }
    let absolute = URL(fileURLWithPath: Paths.resolve(path, base: Paths.currentDirectory())).standardizedFileURL.path
    do {
      let editor = try name.map(config.editor(named:)) ?? config.editor(for: absolute).command
      var target = absolute
      if let projectCommand = editor.project, let project = EditorChoice.project(of: spaceMatch(absolute)) {
        try launch(EditorChoice.arguments(projectCommand, path: project.directory, line: nil, column: nil))
        target = project.path
      }
      let command = EditorChoice.arguments(editor.command, path: target, line: line, column: column)
      Output.log("Opening \(target) with \(command.joined(separator: " "))", logger: "open")
      guard let app = editor.app else {
        try launch(command)
        return
      }
      do {
        try launch(command)
        try activate(app)
      } catch let failure as Shell.Failure where failure.status == 127 {
        throw failure
      } catch {
        try activate(app)
        try launchOnceStarted(command)
      }
    } catch {
      Output.log("Could not open \(absolute): \(error)", level: "error", logger: "open")
      fail("\(error)")
    }
  }

  /// Returns the space holding `path`, the one shown in Herdr when several do.
  private static func spaceMatch(_ path: String) -> HerdrSpaceMatch? {
    let layout = HerdrClient(log: { _, _ in }).layout()
    return HerdrSpaceFinder.find(path, store: SpaceStore(root: SpacesSettings.load().root), layout: layout)
  }

  /// Launches or brings forward the app named `app`, like `open -a`, waiting for it to be.
  private static func activate(_ app: String) throws {
    guard let url = AppSwitcher.path(of: app) else {
      throw Shell.Failure(command: "activate \(app)", status: 127, output: "app not found")
    }
    let done = DispatchSemaphore(value: 0)
    var failure: Error?
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
      failure = error
      done.signal()
    }
    done.wait()
    if let failure {
      throw failure
    }
  }

  /// Runs `command` until it succeeds, while its editor app starts, e.g. `emacsclient` until Emacs started its server.
  private static func launchOnceStarted(_ command: [String]) throws {
    let deadline = Date().addingTimeInterval(appStartTimeout)
    while true {
      do {
        try launch(command)
        return
      } catch {
        if Date() >= deadline {
          throw error
        }
        Thread.sleep(forTimeInterval: appStartRetryInterval)
      }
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
