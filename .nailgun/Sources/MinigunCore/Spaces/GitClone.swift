import Foundation

/// Clones into `~/src/<forge>/<org>/<repository>`, like the shell's `_git_clone` (what `gco` uses).
public enum GitClone {
  /// Where a reference is cloned from and to.
  public struct Target: Equatable, Sendable {
    /// `<forge>/<org>/<repository>`, e.g. `github.com/org/infra`.
    public var path: String
    /// The SSH URL, e.g. `git@github.com:org/infra`.
    public var url: String

    /// `<org>/<repository>`.
    public var name: String {
      return path.split(separator: "/").dropFirst().joined(separator: "/")
    }
  }

  /// Returns the target of `reference`: `<repository>` (in `defaultOrg`, `GITHUB_WORK_ORG` by default), `<org>/<repository>`,
  /// `github.com/<org>/<repository>` or an `https://` URL, nil when it names no repository, e.g. a local path.
  public static func target(
    _ reference: String, defaultOrg: String? = ProcessInfo.processInfo.environment["GITHUB_WORK_ORG"]
  ) -> Target? {
    var path = reference.trimmingCharacters(in: .whitespaces)
    if ["/", ".", "~", "file:"].contains(where: { path.hasPrefix($0) }) {
      return nil
    }
    if path.hasPrefix("https://") {
      path.removeFirst("https://".count)
    } else if path.hasPrefix("git@"), let colon = path.firstIndex(of: ":") {
      path = String(path[path.index(path.startIndex, offsetBy: 4)..<colon]) + "/" + path[path.index(after: colon)...]
    } else if !path.contains("/") {
      guard let defaultOrg, !defaultOrg.isEmpty else {
        return nil
      }
      path = "github.com/\(defaultOrg)/\(path)"
    } else if !path.hasPrefix("github.com") {
      path = "github.com/" + path
    }
    if path.hasSuffix(".git") {
      path.removeLast(4)
    }
    let parts = path.split(separator: "/").prefix(3).map(String.init)
    guard parts.count == 3 else {
      return nil
    }
    return Target(path: parts.joined(separator: "/"), url: "git@\(parts[0]):\(parts[1])/\(parts[2])")
  }

  /// Clones each target missing from `checkouts`, in parallel, and returns the clones' directories by target, with the
  /// failures.
  public static func clone(_ targets: [Target], checkouts: String) -> (
    directories: [String: String], failures: [String]
  ) {
    let root = Paths.expand(checkouts)
    let result = Concurrent.Locked((directories: [String: String](), failures: [String]()))
    Concurrent.perform(targets.count) { index in
      let target = targets[index]
      let directory = root + "/" + target.path
      do {
        if !FileManager.default.fileExists(atPath: directory + "/.git") {
          try FileManager.default.createDirectory(
            atPath: (directory as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
          try Shell.run("git", ["clone", "--quiet", target.url, directory])
        }
        result.withLock { $0.directories[target.path] = directory }
      } catch {
        result.withLock { $0.failures.append("\(target.name): \(error)") }
      }
    }
    return result.withLock { $0 }
  }
}
