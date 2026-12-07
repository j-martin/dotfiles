import Foundation

/// A space: a folder of `~/src/spaces` with its `space.yaml`.
public struct Space: Equatable, Sendable {
  /// The file holding the space's configuration.
  public static let configFile = "space.yaml"

  /// The space folder, e.g. `~/src/spaces/20261205-PLT-1234-fix-login`, expanded.
  public var path: String
  public var config: SpaceConfig

  /// Returns a space.
  public init(path: String, config: SpaceConfig = SpaceConfig()) {
    self.path = path
    self.config = config
  }

  /// The folder name, e.g. `20261205-PLT-1234-fix-login`.
  public var folder: String {
    return (path as NSString).lastPathComponent
  }

  /// The name shown in Herdr: `name`, else the folder name without its date.
  public var displayName: String {
    if let name = config.name, !name.isEmpty {
      return name
    }
    return SpaceName.undated(folder)
  }

  /// The kind of the space: its folder's, `review` for `type: review`, and a task for `type: work` even in a folder
  /// named like a review space.
  public var kind: SpaceKind {
    let named = SpaceName.kind(of: folder)
    switch config.type {
    case .review: return .review
    case .work: return named == .review ? .task : named
    case nil: return named
    }
  }

  /// The folder the space stands for: `root:` expanded, else the space folder.
  public var root: String {
    guard let root = config.root, !root.isEmpty else {
      return path
    }
    return Paths.resolve(root, base: path)
  }

  /// The folder its terminals start in: for a review space, the worktree of the PR it reviews (its first PR), else
  /// its root.
  public var start: String {
    guard kind == .review, let url = config.prs.first?.url, let reference = SpaceReview.reference(url),
      let repo = config.repos.first(where: {
        $0.kind == .worktree && ($0.repo as NSString).lastPathComponent.lowercased() == reference.repo.lowercased()
      })
    else {
      return root
    }
    return path + "/" + repo.path
  }

  /// The space's first ticket: the one in its folder name, else its first task's.
  public var ticket: String? {
    return SpaceName.ticket(in: SpaceName.undated(folder)) ?? config.tasks.first?.key
  }

  /// The space's tickets: the one in its folder name, then its tasks', each once.
  public var tickets: [String] {
    var result: [String] = []
    for key in [SpaceName.ticket(in: SpaceName.undated(folder))].compactMap({ $0 }) + config.tasks.map(\.key)
    where !result.contains(key) {
      result.append(key)
    }
    return result
  }

  public var configPath: String {
    return path + "/" + Space.configFile
  }
}
