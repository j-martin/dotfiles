import Foundation

/// A space: a directory of `~/src/spaces` with its `space.yaml`.
public struct Space: Equatable, Sendable {
  /// The file holding the space's configuration.
  public static let configFile = "space.yaml"

  /// The space directory, e.g. `~/src/spaces/20261205-PLT-1234-fix-login`, expanded.
  public var path: String
  public var config: SpaceConfig

  /// Returns a space.
  public init(path: String, config: SpaceConfig = SpaceConfig()) {
    self.path = path
    self.config = config
  }

  /// The directory name, e.g. `20261205-PLT-1234-fix-login`.
  public var directory: String {
    return (path as NSString).lastPathComponent
  }

  /// The name shown in Herdr: `name`, else the directory name without its date.
  public var displayName: String {
    if let name = config.name, !name.isEmpty {
      return name
    }
    return SpaceName.undated(directory)
  }

  /// The kind of the space: its directory's, its `subtype` for `type: ephemeral` (`review` for the old `type: review`),
  /// and a task for `type: work` even in a directory named like a review space.
  public var kind: SpaceKind {
    let named = SpaceName.kind(of: directory)
    switch config.type {
    case .review: return .review
    case .ephemeral:
      switch config.subtype {
      case .review: return .review
      case .scratch: return .scratch
      case nil: return named
      }
    case .work: return named == .review ? .task : named
    case nil: return named
    }
  }

  /// Whether the space is short-lived: `type: ephemeral`, or a review or scratch space. It counts as stale sooner,
  /// after `spaces.ephemeralDays`, and the daily upkeep offers to close it first.
  public var isEphemeral: Bool {
    return config.type == .ephemeral || kind == .review || kind == .scratch
  }

  /// The `type` and `subtype` the space should have in its `space.yaml`: `ephemeral` with the subtype of a review or
  /// scratch space, nil for other spaces, left as they are.
  public var ephemeralType: (type: SpaceType, subtype: SpaceSubtype)? {
    switch kind {
    case .review: return (.ephemeral, .review)
    case .scratch: return (.ephemeral, .scratch)
    case .task, .undated: return nil
    }
  }

  /// The directory the space stands for: `root:` expanded, else the space directory.
  public var root: String {
    guard let root = config.root, !root.isEmpty else {
      return path
    }
    return Paths.resolve(root, base: path)
  }

  /// The directory its terminals start in: the home directory for `catchall`, whose terminals are anywhere; for a
  /// review space, the worktree of the PR it reviews (its first PR), else the directory of its only repository for a
  /// dated space with one repository, else its root.
  public var start: String {
    if directory == SpaceName.catchall {
      return Paths.expand("~")
    }
    guard kind == .review, let url = config.prs.first?.url, let reference = SpaceReview.reference(url),
      let repository = config.repositories.first(where: {
        ($0.repository as NSString).lastPathComponent.lowercased() == reference.repository.lowercased()
      })
    else {
      if kind != .undated, config.repositories.count == 1, let only = config.repositories.first {
        return path + "/" + only.path
      }
      return root
    }
    return path + "/" + repository.path
  }

  /// The space's first ticket: the one in its directory name, else its first task's.
  public var ticket: String? {
    return SpaceName.ticket(in: SpaceName.undated(directory)) ?? config.tasks.first?.key
  }

  /// The space's tickets: the one in its directory name, then its tasks', each once.
  public var tickets: [String] {
    var result: [String] = []
    for key in [SpaceName.ticket(in: SpaceName.undated(directory))].compactMap({ $0 }) + config.tasks.map(\.key)
    where !result.contains(key) {
      result.append(key)
    }
    return result
  }

  public var configPath: String {
    return path + "/" + Space.configFile
  }
}
