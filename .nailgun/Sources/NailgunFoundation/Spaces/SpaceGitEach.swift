import Foundation

/// A git command run in every repository of a space, what `space git` does at a space directory that is not itself a repository.
public struct SpaceGitEach {
  /// A repository the command runs in: its directory in the space and its path.
  public struct Target: Equatable {
    public var name: String
    public var path: String
  }

  public var space: Space

  /// Returns the command of `space`.
  public init(space: Space) {
    self.space = space
  }

  /// The repositories the command runs in, in `space.yaml`'s order: those whose directory exists.
  public var targets: [Target] {
    return space.config.repositories.compactMap { repository in
      let path = space.path + "/" + repository.path
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
        return nil
      }
      return Target(name: repository.path, path: path)
    }
  }

  /// The repository whose directory is `directory` or holds it, nil when `directory` is in none of them (e.g. the space root).
  public func target(holding directory: String) -> Target? {
    return targets.first { directory == $0.path || directory.hasPrefix($0.path + "/") }
  }

  /// The choices of where to run `arguments`, each the repositories it runs in and its label: every repository, then
  /// each one; the repository holding a path of `arguments` first when only one holds it, e.g. `git log tofu/keys.tf`.
  public func choices(_ arguments: [String]) -> [(label: String, targets: [Target])] {
    let all = (label: "All \(targets.count) repositories", targets: targets)
    let each = targets.map { (label: $0.name, targets: [$0]) }
    let holding = targets.filter { target in
      arguments.contains { argument in
        !argument.hasPrefix("-") && argument.contains("/")
          && FileManager.default.fileExists(atPath: target.path + "/" + argument)
      }
    }
    guard holding.count == 1, let index = each.firstIndex(where: { $0.targets == holding }) else {
      return [all] + each
    }
    return [each[index], all] + each.enumerated().filter { $0.offset != index }.map(\.element)
  }

  /// The warning printed before running `arguments` in `count` repositories.
  public func warning(_ arguments: [String], count: Int) -> String {
    let command = (["git"] + arguments).map(Self.shellWord).joined(separator: " ")
    return
      "warning: not in a repository, running `\(command)` in the \(count) repositories of the space \(space.displayName)"
  }

  private static func shellWord(_ text: String) -> String {
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:@%+,"))
    if !text.isEmpty, text.unicodeScalars.allSatisfy(plain.contains) {
      return text
    }
    return Shell.quote(text)
  }

  /// The environment of git run in each repository: its own pager off, and with `color`, the colors forced on in the external
  /// diff tools too (`difft`), which otherwise drop them when writing to the shared pager rather than a terminal.
  public static func environment(color: Bool) -> [String: String] {
    return color ? ["GIT_PAGER": "cat", "DFT_COLOR": "always"] : ["GIT_PAGER": "cat"]
  }

  /// The git commands whose output git pages: run in each repository, their outputs go through one pager.
  public static let pagedCommands: Set<String> = [
    "blame", "branch", "diff", "grep", "log", "reflog", "shortlog", "show", "tag", "whatchanged",
  ]

  /// Returns the git command of `arguments`: the first one not an option or the value of `-c` or `-C`.
  public static func command(_ arguments: [String]) -> String? {
    var skipValue = false
    for argument in arguments {
      if skipValue {
        skipValue = false
      } else if argument == "-c" || argument == "-C" {
        skipValue = true
      } else if !argument.hasPrefix("-") {
        return argument
      }
    }
    return nil
  }

  /// Returns the `LESS` of the one pager of every repository's output: `less` (git's own `FRX` when unset) with `-F`, `-R`
  /// and `-X`, so it quits when the output fits, shows the colors and leaves the output on screen.
  public static func pagerLess(_ less: String?) -> String {
    guard let less, !less.isEmpty else {
      return "FRX"
    }
    return less + " -F -R -X"
  }

  /// The line heading the output of the repository `target`.
  public static func header(_ target: Target, color: Bool) -> String {
    let text = "==> \(target.name)"
    return color ? "\u{1B}[1;34m\(text)\u{1B}[0m" : text
  }
}
