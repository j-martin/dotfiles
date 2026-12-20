import Foundation

/// The local history of the spaces: one git repository for every space's own files (`space.yaml`, its notes), never
/// pushed. It is a regular repository at the spaces root (`<root>/.git`), its ignores in the git directory's
/// `info/exclude` rather than a `.gitignore`. `space sync` and `space rm` commit it.
public struct SpacesHistory {
  /// The git directory in the spaces root.
  public static let gitDirectory = ".git"
  /// Where the history lived before it became a regular repository, moved to `gitDirectory` when found.
  static let formerGitDirectory = ".history.git"
  /// The author of its commits, not the user: they record the machine's upkeep.
  static let author = ["-c", "user.name=Spaces", "-c", "user.email=spaces@localhost", "-c", "commit.gpgsign=false"]
  /// What it tracks: each space's `space.yaml` and Markdown notes (its `notes/` directories too), the archived spaces'
  /// and the intake directories' alike, never the repositories' worktrees, the `contexts/` links nor the generated `AGENTS.md`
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

    """

  public var root: String
  public var report: (String) -> Void

  /// Returns the history of the spaces under `root`.
  public init(root: String, report: @escaping (String) -> Void = { _ in }) {
    self.root = root
    self.report = report
  }

  var gitDirectory: String {
    return root + "/" + Self.gitDirectory
  }

  /// Runs git on the history, its work tree the spaces root, from that root: the current directory may be gone, e.g. the
  /// space `space rm` runs in, just archived.
  @discardableResult
  public func git(_ arguments: [String]) throws -> Data {
    return try Shell.run("git", self.arguments(arguments), in: root)
  }

  /// Returns the arguments of git running `arguments` on the history.
  public func arguments(_ arguments: [String]) -> [String] {
    return ["--git-dir", gitDirectory, "--work-tree", root] + Self.author + arguments
  }

  /// Creates the repository when missing (moving the former `.history.git` one in place), and writes its ignores.
  public func ensure() throws {
    let files = FileManager.default
    let former = root + "/" + Self.formerGitDirectory
    if !files.fileExists(atPath: gitDirectory + "/HEAD") && files.fileExists(atPath: former + "/HEAD") {
      try files.moveItem(atPath: former, toPath: gitDirectory)
      try git(["config", "--unset", "core.worktree"])
    }
    if !files.fileExists(atPath: gitDirectory + "/HEAD") {
      try Shell.run("git", ["init", "--quiet", root], in: root)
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
