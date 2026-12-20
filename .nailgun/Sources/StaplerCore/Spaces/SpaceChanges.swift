import Foundation

/// The files changed in each repository of a space, what `space changes` lists: those its branch changed since it left
/// `origin/HEAD` (committed or not), and the untracked ones git does not ignore.
public enum SpaceChanges {
  /// A changed file.
  public struct Change: Equatable, Codable, Sendable {
    /// The repository's directory in the space.
    public var repository: String
    /// Its path in the repository.
    public var path: String
    /// Its absolute path.
    public var file: String
    /// git's status letter against the branch's base (`A`, `M`, `D`, ...), `?` when untracked.
    public var status: String
    /// Whether it changed since the last commit, untracked files included.
    public var uncommitted: Bool
  }

  /// Runs git with the arguments in the directory, returning its output, nil when it fails.
  public typealias Git = ([String], String) -> String?

  /// Returns the changes of every repository of `space` whose directory exists, in `space.yaml`'s order, each repository's by path.
  public static func of(_ space: Space, git: Git = SpaceCd.runGit) -> [Change] {
    return SpaceGitEach(space: space).targets.flatMap { target in
      changes(in: target.path, repository: target.name, git: git)
    }
  }

  /// Returns the changes of the repository at `path`, named `repository`: against the merge base of `HEAD` and `origin/HEAD`, else,
  /// without one, against `HEAD`.
  public static func changes(in path: String, repository: String, git: Git) -> [Change] {
    let base = git(["merge-base", "HEAD", "origin/HEAD"], path).flatMap { $0.isEmpty ? nil : $0 } ?? "HEAD"
    let options = ["-c", "core.quotePath=false"]
    let diffed = statuses(git(options + ["diff", "--name-status", "--no-renames", "-z", base], path) ?? "")
    let uncommitted = Set(names(git(options + ["diff", "--name-only", "--no-renames", "-z", "HEAD"], path) ?? ""))
    let untracked = names(git(options + ["ls-files", "--others", "--exclude-standard", "-z"], path) ?? "")
    let all = diffed + untracked.map { (status: "?", path: $0) }
    return all.sorted { $0.path < $1.path }.map { entry in
      Change(
        repository: repository, path: entry.path, file: path + "/" + entry.path, status: entry.status,
        uncommitted: entry.status == "?" || uncommitted.contains(entry.path))
    }
  }

  /// Returns the `(status, path)` pairs of `git diff --name-status -z` output.
  static func statuses(_ output: String) -> [(status: String, path: String)] {
    let fields = names(output)
    return stride(from: 0, to: fields.count - 1, by: 2).map { (status: fields[$0], path: fields[$0 + 1]) }
  }

  /// Returns the NUL separated names of `output`.
  static func names(_ output: String) -> [String] {
    return output.split(separator: "\0").map(String.init).filter { !$0.isEmpty }
  }

  /// Returns the line of `change`, e.g. `M* api-plt-1/Sources/a.swift`, `*` marking an uncommitted one.
  public static func label(_ change: Change) -> String {
    return change.status + (change.uncommitted ? "*" : " ") + " " + change.repository + "/" + change.path
  }
}
