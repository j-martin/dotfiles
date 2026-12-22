import Foundation
import NailgunFoundation

/// How to open a file in an editor: its command, with `{path}`, `{line}` and `{column}` placeholders, the app to
/// bring to the front after it, and for a project based editor (GoLand, IntelliJ) the command opening, or focusing, a
/// project directory, `{path}`, run first with the space holding the file, so the file opens in that space's window.
public struct EditorCommand: Codable, Equatable, Sendable {
  public var app: String?
  public var command: [String]
  public var project: [String]?

  /// Returns the command of an editor.
  public init(app: String? = nil, command: [String], project: [String]? = nil) {
    self.app = app
    self.command = command
    self.project = project
  }

  /// Returns the command of a JetBrains IDE whose launcher is `launcher`, opening its files at their line and column,
  /// and the projects (directories) it opens before them.
  public static func jetBrains(app: String, launcher: String) -> EditorCommand {
    return EditorCommand(
      app: app, command: [launcher, "--line", "{line}", "--column", "{column}", "{path}"],
      project: [launcher, "{path}"])
  }
}

/// The `editor` setting of `nailgun.yaml`: the default editor, the editors of some file extensions, and the editors'
/// commands, added to the built-in ones.
public struct EditorConfig: Decodable, Equatable, Sendable {
  /// Editors known without configuration.
  public static let builtInEditors: [String: EditorCommand] = [
    "emacs": EditorCommand(app: "Emacs", command: ["emacsclient", "--no-wait", "+{line}:{column}", "{path}"]),
    "goland": .jetBrains(app: "GoLand", launcher: "/Applications/GoLand.app/Contents/MacOS/goland"),
    "intellij": .jetBrains(app: "IntelliJ IDEA", launcher: "/Applications/IntelliJ IDEA.app/Contents/MacOS/idea"),
    "sublime": EditorCommand(
      app: "Sublime Text",
      command: ["/Applications/Sublime Text.app/Contents/SharedSupport/bin/subl", "{path}:{line}:{column}"]),
  ]

  public var `default`: String
  /// Editor name by file extension, without its dot, or by whole file name, in lowercase.
  public var byExtension: [String: String]
  public var editors: [String: EditorCommand]

  public init(
    default: String = "emacs", byExtension: [String: String] = [:], editors: [String: EditorCommand] = [:]
  ) {
    self.default = `default`
    self.byExtension = byExtension
    self.editors = Self.builtInEditors.merging(editors) { _, configured in configured }
  }

  private enum CodingKeys: String, CodingKey {
    case `default`, byExtension, editors
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      default: try container.decodeIfPresent(String.self, forKey: .default) ?? "emacs",
      byExtension: try container.decodeIfPresent([String: String].self, forKey: .byExtension) ?? [:],
      editors: try container.decodeIfPresent([String: EditorCommand].self, forKey: .editors) ?? [:])
  }

  /// Returns the editor opening `path`: the one of its whole file name, e.g. `pom.xml`, else of its extension, else the
  /// default.
  public func editor(for path: String) throws -> (name: String, command: EditorCommand) {
    let fileName = (path as NSString).lastPathComponent.lowercased()
    let fileExtension = (fileName as NSString).pathExtension
    let name = byExtension[fileName] ?? byExtension[fileExtension] ?? `default`
    return (name, try editor(named: name))
  }

  /// Returns the command of the editor named `name`, e.g. from `nailgun open --editor emacs`.
  public func editor(named name: String) throws -> EditorCommand {
    guard let command = editors[name] else {
      throw EditorChoice.UnknownEditor(name: name)
    }
    return command
  }
}

/// Builds the command opening a file in an editor.
public enum EditorChoice {
  /// Returns the project directory a project based editor opens before the file of `match`, and the path to open in it:
  /// the space directory, and the file's path through it (e.g. `<space>/contexts/notes/x.md` for a file of a `contexts/`
  /// directory), so the IDE opens it in the space's window. Nil without a space, or for one standing for another directory
  /// (`root:`), which has no project (see `SpaceIDEProject`).
  public static func project(of match: HerdrSpaceMatch?) -> (directory: String, path: String)? {
    guard let match, match.space.root == match.space.path else {
      return nil
    }
    return (match.space.path, match.path)
  }

  /// Raised for an editor name without command.
  public struct UnknownEditor: Error, Equatable, CustomStringConvertible {
    public var name: String

    public var description: String {
      "Unknown editor \(name), add it to the editors of the editor setting in ~/.config/nailgun/nailgun.yaml"
    }
  }

  /// Returns `command` with its placeholders filled, a column being ignored without a line. Without `column`,
  /// `:{column}` is removed, and a `{column}` argument with the flag before it, e.g. `--column {column}`. Without
  /// `line`, an argument holding `{line}` is removed, with the flag before a lone `{line}`, unless it also holds
  /// `{path}`, which only loses its `:{line}`.
  public static func arguments(_ command: [String], path: String, line: Int?, column: Int?) -> [String] {
    let column = line == nil ? nil : column
    var result: [String] = []
    for argument in command {
      var argument = argument
      if (argument == "{column}" && column == nil) || (argument == "{line}" && line == nil) {
        if result.last?.hasPrefix("-") == true {
          result.removeLast()
        }
        continue
      }
      if column == nil {
        argument = argument.replacingOccurrences(of: ":{column}", with: "")
      }
      if line == nil {
        guard argument.contains("{path}") || !argument.contains("{line}") else {
          continue
        }
        argument = argument.replacingOccurrences(of: ":{line}", with: "")
      }
      result.append(
        argument
          .replacingOccurrences(of: "{line}", with: line.map(String.init) ?? "")
          .replacingOccurrences(of: "{column}", with: column.map(String.init) ?? "")
          .replacingOccurrences(of: "{path}", with: path))
    }
    return result
  }
}
