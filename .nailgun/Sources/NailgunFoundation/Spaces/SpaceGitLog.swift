import Foundation

/// `git log` run at a space directory that is not itself a repository (`space git log`, `gll`): the commits of every repository of the
/// space interleaved, newest first, each under its repository's name, listed lazily as the pager reads them.
public enum SpaceGitLog {
  /// The log options that do not survive showing the commits one at a time, which keep the repository after repository output.
  static let sequential: Set<String> = ["--graph", "--reverse", "-g", "--walk-reflogs", "--no-walk", "--do-walk"]

  /// Returns `arguments` with their command replaced by what its git alias stands for (`dl` for
  /// `-c diff.external=difft log --ext-diff …`), `alias` giving an alias's value; unchanged without an alias or for a
  /// shell one (`!…`).
  public static func expandAlias(_ arguments: [String], alias: (String) -> String?) -> [String] {
    var expanded = arguments
    var seen: Set<String> = []
    while let index = commandIndex(expanded), seen.insert(expanded[index]).inserted,
      let value = alias(expanded[index]), !value.hasPrefix("!")
    {
      expanded = Array(expanded[..<index]) + words(value) + Array(expanded[(index + 1)...])
    }
    return expanded
  }

  /// Returns the index of the git command in `arguments`: the first one not an option or the value of `-c` or `-C`.
  static func commandIndex(_ arguments: [String]) -> Int? {
    var skipValue = false
    for (index, argument) in arguments.enumerated() {
      if skipValue {
        skipValue = false
      } else if argument == "-c" || argument == "-C" {
        skipValue = true
      } else if !argument.hasPrefix("-") {
        return index
      }
    }
    return nil
  }

  /// Splits a git alias's value into words as a shell would, single and double quotes kept together.
  static func words(_ value: String) -> [String] {
    var words: [String] = []
    var current = ""
    var quote: Character?
    var inWord = false
    for character in value {
      if let open = quote {
        if character == open {
          quote = nil
        } else {
          current.append(character)
        }
      } else if character == "'" || character == "\"" {
        quote = character
        inWord = true
      } else if character.isWhitespace {
        if inWord {
          words.append(current)
          current = ""
          inWord = false
        }
      } else {
        current.append(character)
        inWord = true
      }
    }
    if inWord {
      words.append(current)
    }
    return words
  }

  /// A `git log` split for interleaving: the global options before `log`, its options, the revisions (each one
  /// `isRev` says is a revision) and the paths after `--`.
  public struct Parts: Equatable {
    public var global: [String]
    public var options: [String]
    public var revisions: [String]
    public var paths: [String]

    /// The command listing the commits of a repository, one `<hash>\t<commit time>` line each, newest first.
    public var listing: [String] {
      return global + ["log"] + options + revisions + ["--no-patch", "--format=%H%x09%ct", "--"] + paths
    }

    /// The command showing the commit `hash` as the log asked does.
    public func showing(_ hash: String) -> [String] {
      return global + ["log"] + options + ["-1", hash, "--"] + paths
    }
  }

  /// Returns the parts of `arguments` (after `expandAlias`) when it is a `git log` that can be interleaved, nil for
  /// another command or one with an option of `sequential`. A word that is no option and that `isRev` says is a
  /// revision is one, e.g. `main` but not the `local` of `--date local`; one that `isPath` says is a path of the
  /// repository is a path, as git takes it without `--`, e.g. `git log tofu/keys.tf`.
  public static func parts(
    _ arguments: [String], isRev: (String) -> Bool, isPath: (String) -> Bool = { _ in false }
  ) -> Parts? {
    guard let index = commandIndex(arguments), arguments[index] == "log" else {
      return nil
    }
    var parts = Parts(global: Array(arguments[..<index]), options: [], revisions: [], paths: [])
    var afterDashes = false
    for argument in arguments[(index + 1)...] {
      if afterDashes {
        parts.paths.append(argument)
      } else if argument == "--" {
        afterDashes = true
      } else if sequential.contains(argument) {
        return nil
      } else if !argument.hasPrefix("-") && isRev(argument) {
        parts.revisions.append(argument)
      } else if !argument.hasPrefix("-") && isPath(argument) {
        parts.paths.append(argument)
      } else {
        parts.options.append(argument)
      }
    }
    return parts
  }

  /// A commit a repository listed: its hash and commit time.
  public struct Commit: Equatable {
    public var hash: String
    public var time: Int

    /// Returns the commit of a `<hash>\t<commit time>` line, nil for another line.
    public init?(line: String) {
      let fields = line.split(separator: "\t")
      guard fields.count == 2, let time = Int(fields[1]) else {
        return nil
      }
      hash = String(fields[0])
      self.time = time
    }
  }

  /// Returns the index of the repository whose next commit comes first, the newest, the first repository on a tie; nil once
  /// every repository is done (`nil` heads).
  public static func next(_ heads: [Commit?]) -> Int? {
    var best: Int?
    for (index, head) in heads.enumerated() {
      guard let head else {
        continue
      }
      if let best, let current = heads[best], current.time >= head.time {
        continue
      }
      best = index
    }
    return best
  }
}
