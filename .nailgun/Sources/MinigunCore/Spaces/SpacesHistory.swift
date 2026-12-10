import Foundation

/// The local history of the spaces: one git repository for every space's own files (`space.yaml`, its notes), never
/// pushed. Its git folder is `<root>/.history.git`, the spaces root its work tree, and its ignores live in the git
/// folder's `info/exclude`: no `.git` nor `.gitignore` in the root, so tools looking for a repository (git itself in a
/// space root, `rg`, editors) never take the spaces root for one. `space sync` and `space rm` commit it.
public struct SpacesHistory {
  /// The git folder in the spaces root.
  public static let gitFolder = ".history.git"
  /// The author of its commits, not the user: they record the machine's upkeep.
  static let author = ["-c", "user.name=Spaces", "-c", "user.email=spaces@localhost", "-c", "commit.gpgsign=false"]
  /// What it tracks: each space's `space.yaml` and Markdown notes (its `notes/` folders too), the archived spaces'
  /// and the intake folders' alike, never the repos' worktrees, the `contexts/` links nor the generated `AGENTS.md`
  /// and `CLAUDE.md`.
  static let exclude = """
    # The spaces' own files only (see `SpacesHistory`): everything else is ignored.
    /*
    !/*/
    /*/*
    !/*/space.yaml
    !/*/*.md
    !/*/notes/
    !/.archive/*/
    !/intake/*/
    /*/AGENTS.md
    /*/CLAUDE.md
    /.archive/*/*
    !/.archive/*/space.yaml
    !/.archive/*/*.md
    !/.archive/*/notes/
    /.archive/*/AGENTS.md
    /.archive/*/CLAUDE.md
    /intake/*/*
    !/intake/*/*.md
    !/intake/*/notes/
    /\(gitFolder)/

    """

  public var root: String
  public var report: (String) -> Void

  /// Returns the history of the spaces under `root`.
  public init(root: String, report: @escaping (String) -> Void = { _ in }) {
    self.root = root
    self.report = report
  }

  var gitDirectory: String {
    return root + "/" + Self.gitFolder
  }

  /// Runs git on the history, its work tree the spaces root.
  @discardableResult
  public func git(_ arguments: [String]) throws -> Data {
    return try Shell.run("git", self.arguments(arguments))
  }

  /// Returns the arguments of git running `arguments` on the history.
  public func arguments(_ arguments: [String]) -> [String] {
    return ["--git-dir", gitDirectory, "--work-tree", root] + Self.author + arguments
  }

  /// Creates the repository when missing, and writes its ignores.
  public func ensure() throws {
    if !FileManager.default.fileExists(atPath: gitDirectory + "/HEAD") {
      try Shell.run("git", ["init", "--quiet", "--bare", gitDirectory])
      try git(["config", "core.bare", "false"])
      try git(["config", "core.worktree", root])
    }
    try FileManager.default.createDirectory(atPath: gitDirectory + "/info", withIntermediateDirectories: true)
    try Self.exclude.write(toFile: gitDirectory + "/info/exclude", atomically: true, encoding: .utf8)
  }

  /// Commits every change of the spaces' own files with `message`, creating the repository first when missing.
  /// Returns whether it committed; a failure is reported, never thrown, so the sync or removal goes on.
  @discardableResult
  public func commit(_ message: String) -> Bool {
    do {
      try ensure()
      try git(["add", "--all"])
      if (try? git(["diff", "--cached", "--quiet"])) != nil {
        return false
      }
      try git(["commit", "--quiet", "--message", message])
      return true
    } catch {
      report("Could not commit the spaces' history: \(error)")
      return false
    }
  }
}
